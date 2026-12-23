using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.WebSockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

// One active user per Windows profile. Dispose stops listening, Forget removes the grant.
internal sealed class TwitchClient : IDisposable
{
    const string Scope = "user:read:chat";
    const string TypeName = "channel.chat.message";
    const string OAuth = "https://id.twitch.tv/oauth2/";
    const string Helix = "https://api.twitch.tv/helix/";
    const string SocketUrl = "wss://eventsub.wss.twitch.tv/ws?keepalive_timeout_seconds=30";
    readonly string id;
    readonly HttpClient http;
    readonly CancellationTokenSource lifetime = new CancellationTokenSource();
    readonly CancellationToken stop;
    readonly object gate = new object();
    readonly SemaphoreSlim additions=new SemaphoreSlim(1,1);
    string liveSocket;
    Dictionary<string,string> liveChannels;
    readonly Dictionary<string,string> subscriptions=new Dictionary<string,string>();
    volatile string bearer, user;
    static readonly object storage = new object();
    static readonly SemaphoreSlim exchanges = new SemaphoreSlim(1,1);
    static readonly string grantPath=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"EHKOAI","twitch-session.dpapi");
    static long generation;
    readonly long created;
    int connecting, listening, disposed;
    volatile bool expired;

    public TwitchClient(string publicClientId)
    {
        id = (publicClientId ?? "").Trim();
        lock(storage) created=generation;
        if (!Regex.IsMatch(id, @"\A[A-Za-z0-9]{8,128}\z"))
            throw new ArgumentException("Enter a valid public Twitch client ID.");
        stop = lifetime.Token;
        http = new HttpClient(new HttpClientHandler { AllowAutoRedirect=false, UseCookies=false });
        http.Timeout = TimeSpan.FromSeconds(12);
        http.MaxResponseContentBufferSize = 262144;
    }

    class SafeError : InvalidOperationException
    {
        internal SafeError(string text) : base(text) {}
    }
    sealed class GrantRejected : SafeError
    {
        internal GrantRejected() : base("Twitch authorization expired. Reconnect Twitch.") {}
    }
    internal static bool HasSession { get { lock(storage) return File.Exists(grantPath); } }
    internal static void Forget()
    {
        lock(storage)
        {
            generation++;
            try { if(Directory.Exists(Path.GetDirectoryName(grantPath))) File.Delete(grantPath); }
            catch { throw new SafeError("Could not remove the saved Twitch sign-in."); }
        }
    }
    void CheckGeneration()
    {
        if(created!=generation) throw new SafeError("Twitch sign-in was removed.");
    }
    object LoadGrant()
    {
        lock(storage)
        {
            CheckGeneration();
            if(!File.Exists(grantPath))return null;
            byte[] clear=null;
            try
            {
                if(new FileInfo(grantPath).Length>65536)return null;
                clear=ProtectedData.Unprotect(File.ReadAllBytes(grantPath),null,DataProtectionScope.CurrentUser);
                var saved=Decode(Encoding.UTF8.GetString(clear));
                if(Text(saved,"client")!=id || Text(saved,"access")=="" || Text(saved,"refresh")=="")return null;
                return saved;
            }
            catch(CryptographicException){return null;}
            catch(ArgumentException){return null;}
            catch { throw new SafeError("Could not read the saved Twitch sign-in."); }
            finally { if(clear!=null) Array.Clear(clear,0,clear.Length); }
        }
    }
    void SaveGrant(string access,string refresh,string owner)
    {
        if(String.IsNullOrEmpty(access)||String.IsNullOrEmpty(refresh)) throw new GrantRejected();
        lock(storage)
        {
            CheckGeneration();
            string temp=grantPath+"."+Guid.NewGuid().ToString("N")+".tmp";
            byte[] clear=null;
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(grantPath));
                clear=Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(new {client=id,access=access,refresh=refresh,owner=owner}));
                byte[] encrypted=ProtectedData.Protect(clear,null,DataProtectionScope.CurrentUser);
                using(var file=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                {
                    file.Write(encrypted,0,encrypted.Length);
                    file.Flush(true);
                }
                if(File.Exists(grantPath))File.Replace(temp,grantPath,null);
                else File.Move(temp,grantPath);
            }
            catch {throw new SafeError("Could not protect and save Twitch sign-in on this PC.");}
            finally
            {
                if(clear!=null)Array.Clear(clear,0,clear.Length);
                try {File.Delete(temp);} catch {}
            }
        }
    }

    static object Field(object value, string name)
    {
        var row=value as Dictionary<string,object>;
        object result;
        return row!=null && row.TryGetValue(name,out result) ? result : null;
    }
    static string Text(object row,string key) { return Field(row,key) as string ?? ""; }
    // Native emotes can be named after ordinary words. Do not flatten them into chat text.
    internal static string ChatText(object message)
    {
        var parts=Field(message,"fragments") as object[];
        if(parts==null||parts.Length==0)return Text(message,"text");
        var result=new StringBuilder();
        foreach(var part in parts){
            string value=Text(part,"text");
            if(Text(part,"type")=="emote"||Field(part,"emote")!=null){
                if(Regex.IsMatch(value,@"(?i)\A(?:kekw|lul+|omegalul|pepelaugh|lmao+|lol+|rofl|icant)\z"))result.Append(" | KEKW | ");
                else if(Regex.IsMatch(value,@"(?i)\A(?:pog+|pogchamp|poggers|hype|gg+)\z"))result.Append(" | PogChamp | ");
                else result.Append(" | ");
            }else result.Append(value);
        }
        return result.ToString();
    }
    static int Number(object row,string key,int fallback)
    {
        int n;
        return int.TryParse(Convert.ToString(Field(row,key)),out n) ? n : fallback;
    }
    static object Decode(string json)
    {
        return new JavaScriptSerializer { MaxJsonLength=262144, RecursionLimit=32 }.DeserializeObject(json);
    }

    async Task<object> Request(string url, HttpContent data, string access, CancellationToken ct,bool delete=false)
    {
        using(var req=new HttpRequestMessage(delete?HttpMethod.Delete:data==null ? HttpMethod.Get : HttpMethod.Post,url))
        {
            req.Content=data;
            if(access!=null)
            {
                req.Headers.Authorization=new AuthenticationHeaderValue("Bearer",access);
                if(url.StartsWith(Helix,StringComparison.Ordinal)) req.Headers.Add("Client-Id",id);
            }
            using(var response=await http.SendAsync(req,ct).ConfigureAwait(false))
            {
                if(delete && (response.StatusCode==HttpStatusCode.NoContent||response.StatusCode==HttpStatusCode.NotFound))return null;
                if(response.IsSuccessStatusCode)
                    return Decode(await response.Content.ReadAsStringAsync().ConfigureAwait(false));
                if(url==OAuth+"token" && response.StatusCode==HttpStatusCode.BadRequest)
                {
                    object error=Decode(await response.Content.ReadAsStringAsync().ConfigureAwait(false));
                    var reason=Text(error,"message");
                    if(reason=="authorization_pending" || reason=="slow_down") return reason;
                    if(reason=="access_denied") throw new SafeError("Twitch sign-in was declined.");
                    if(reason.IndexOf("refresh",StringComparison.OrdinalIgnoreCase)>=0 || reason=="invalid_grant" || Text(error,"error")=="invalid_grant") throw new GrantRejected();
                    throw new SafeError("Twitch activation expired or failed. Start sign-in again.");
                }
                switch((int)response.StatusCode)
                {
                    case 401: throw new GrantRejected();
                    case 403: throw new SafeError("Twitch denied access to this chat.");
                    case 429: throw new SafeError("Twitch rate limit reached. Try again later.");
                }
                if(url==OAuth+"device") throw new SafeError("Check the Twitch client ID and public app type.");
                throw new SafeError("Twitch could not complete the request. Please retry.");
            }
        }
    }

    async Task<object> Validate(string access,CancellationToken ct)
    {
        object info=await Request(OAuth+"validate",null,access,ct).ConfigureAwait(false);
        object[] scopes=Field(info,"scopes") as object[];
        if(Text(info,"client_id")!=id || !Regex.IsMatch(Text(info,"user_id"),@"\A[0-9]+\z")
            || scopes==null || scopes.Length!=1 || !Scope.Equals(scopes[0])
            || Number(info,"expires_in",0)<1)
            throw new GrantRejected();
        return info;
    }

    async Task<object> HelixRequest(string url,string json,CancellationToken ct,bool delete=false)
    {
        for(int attempt=0;;attempt++)
        {
            var access=bearer;
            if(access==null)throw new GrantRejected();
            try
            {
                return await Request(url,json==null ? null : new StringContent(json,Encoding.UTF8,"application/json"),access,ct,delete).ConfigureAwait(false);
            }
            catch(GrantRejected){ if(attempt!=0)throw; }
            if(await RestoreAsync(ct).ConfigureAwait(false)<=0)throw new GrantRejected();
        }
    }

    // Serialize grant rotation across dashboard instances. Reload inside the lock so a
    // second consumer cannot redeem a refresh token the first has already exchanged.
    async Task<int> RestoreAsync(CancellationToken ct)
    {
        await exchanges.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            var saved=LoadGrant();
            if(saved==null)return 0;
            var access=Text(saved,"access");
            var owner=Text(saved,"owner");
            if(user!=null && user!=owner)throw new GrantRejected();
            object info;
            try { info=await Validate(access,ct).ConfigureAwait(false); }
            catch(GrantRejected){ info=null; }
            if(info==null || Number(info,"expires_in",0)<=120)
            {
                var form=new Dictionary<string,string>{{"client_id",id},{"grant_type","refresh_token"},{"refresh_token",Text(saved,"refresh")}};
                ct.ThrowIfCancellationRequested();
                // Finish this single bounded exchange even if the listener is stopped.
                // Save both replacements before the next network call. No access is
                // granted until the new token passes scope, app and user validation.
                var result=await Request(OAuth+"token",new FormUrlEncodedContent(form),null,CancellationToken.None).ConfigureAwait(false);
                access=Text(result,"access_token");
                SaveGrant(access,Text(result,"refresh_token"),owner);
                info=await Validate(access,ct).ConfigureAwait(false);
            }
            if(Text(info,"user_id")!=owner)throw new GrantRejected();
            lock(storage)
            {
                CheckGeneration();
                lock(gate)
                {
                    ct.ThrowIfCancellationRequested();
                    user=owner;
                    bearer=access;
                }
            }
            return Number(info,"expires_in",0);
        }
        finally { exchanges.Release(); }
    }

    public async Task ConnectAsync(Action<string,string> devicePrompt,CancellationToken token)
    {
        if(Interlocked.Exchange(ref connecting,1)!=0)
            throw new SafeError("Twitch sign-in already started. Start a new session to reconnect.");
        using(var linked=CancellationTokenSource.CreateLinkedTokenSource(token,stop))
        {
            try
            {
                var ct=linked.Token;
                int remaining;
                try {remaining=await RestoreAsync(ct).ConfigureAwait(false);}
                catch(GrantRejected){remaining=0;}
                if(remaining>0){ScheduleValidation(remaining);return;}
                var form=new Dictionary<string,string>{{"client_id",id},{"scopes",Scope}};
                var grant=await Request(OAuth+"device",new FormUrlEncodedContent(form),null,ct).ConfigureAwait(false);
                Uri uri;
                var code=Text(grant,"user_code");
                var device=Text(grant,"device_code");
                if(!Uri.TryCreate(Text(grant,"verification_uri"),UriKind.Absolute,out uri)
                   || uri.Scheme!="https" || !uri.IsDefaultPort || uri.UserInfo!=""
                   || (uri.Host!="www.twitch.tv" && uri.Host!="twitch.tv")
                   || uri.AbsolutePath.TrimEnd('/')!="/activate"
                   || !Regex.IsMatch(code,@"\A[A-Za-z0-9-]{4,32}\z") || device.Length==0)
                    throw new SafeError("Invalid Twitch activation response. Please retry.");
                linked.CancelAfter(TimeSpan.FromSeconds(Math.Max(1,Math.Min(1800,Number(grant,"expires_in",600)))));
                int interval=Math.Max(1,Math.Min(600,Number(grant,"interval",5)));
                ct.ThrowIfCancellationRequested();
                devicePrompt(uri.AbsoluteUri,code);
                form["device_code"]=device;
                form["grant_type"]="urn:ietf:params:oauth:grant-type:device_code";
                while(true)
                {
                    await Task.Delay(TimeSpan.FromSeconds(interval),ct).ConfigureAwait(false);
                    var result=await Request(OAuth+"token",new FormUrlEncodedContent(form),null,ct).ConfigureAwait(false);
                    if(result as string=="authorization_pending") continue;
                    if(result as string=="slow_down"){ interval+=5; continue; }
                    string access=Text(result,"access_token");
                    if(access.Length==0) throw new SafeError("Twitch sign-in failed. Please retry.");
                    var info=await Validate(access,ct).ConfigureAwait(false);
                    ct.ThrowIfCancellationRequested();
                    SaveGrant(access,Text(result,"refresh_token"),Text(info,"user_id"));
                    lock(gate)
                    {
                        ct.ThrowIfCancellationRequested();
                        user=Text(info,"user_id");
                        bearer=access;
                    }
                    ScheduleValidation(Number(info,"expires_in",0));
                    return;
                }
            }
            catch(SafeError){throw;}
            catch
            {
                token.ThrowIfCancellationRequested();
                stop.ThrowIfCancellationRequested();
                throw new SafeError("Twitch sign-in timed out or failed. Please retry.");
            }
        }
    }

    // Twitch requires periodic validation even between channel subscriptions.
    async void ScheduleValidation(int seconds)
    {
        try
        {
            while(true)
            {
                await Task.Delay(TimeSpan.FromSeconds(Math.Max(1,Math.Min(3300,seconds-100))),stop).ConfigureAwait(false);
                stop.ThrowIfCancellationRequested();
                seconds=await RestoreAsync(stop).ConfigureAwait(false);
                if(seconds<=0)break;
            }
        }
        catch { if(stop.IsCancellationRequested) return; }
        expired=true;
        Dispose();
    }

    static async Task<object> Receive(ClientWebSocket ws,int seconds,CancellationToken ct)
    {
        using(var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct))
        using(var buffer=new MemoryStream())
        {
            timeout.CancelAfter(TimeSpan.FromSeconds(seconds));
            var block=new ArraySegment<byte>(new byte[8192]);
            while(true)
            {
                var read=await ws.ReceiveAsync(block,timeout.Token).ConfigureAwait(false);
                if(read.MessageType!=WebSocketMessageType.Text || buffer.Length+read.Count>262144)
                    throw new SafeError("Twitch chat closed. Reconnect chat.");
                buffer.Write(block.Array,0,read.Count);
                if(read.EndOfMessage) return Decode(Encoding.UTF8.GetString(buffer.GetBuffer(),0,(int)buffer.Length));
            }
        }
    }

    async Task<string> Subscribe(string channelId,string sessionId,CancellationToken ct)
    {
        var payload=new {
            type=TypeName, version="1",
            condition=new { broadcaster_user_id=channelId, user_id=user },
            transport=new { method="websocket", session_id=sessionId }
        };
        object reply=await HelixRequest(Helix+"eventsub/subscriptions",
            new JavaScriptSerializer().Serialize(payload),ct).ConfigureAwait(false);
        object[] rows=Field(reply,"data") as object[];
        if(rows==null || rows.Length!=1 || Text(rows[0],"status")!="enabled")
            throw new SafeError("Twitch chat subscription was not enabled.");
        string subscription=Text(rows[0],"id");
        if(String.IsNullOrEmpty(subscription))throw new SafeError("Twitch did not return a chat subscription ID.");
        return subscription;
    }

    Task Unsubscribe(string subscription,CancellationToken ct){
        return HelixRequest(Helix+"eventsub/subscriptions?id="+Uri.EscapeDataString(subscription),null,ct,true);
    }

    internal async Task<Dictionary<string,ChatSummary.Stats>> GamesAsync(string[] names,CancellationToken ct){
        var games=new Dictionary<string,ChatSummary.Stats>(StringComparer.OrdinalIgnoreCase);
        if(names.Length==0)return games;
        string query=String.Join("&user_login=",Array.ConvertAll(names,Uri.EscapeDataString));
        var response=await HelixRequest(Helix+"streams?user_login="+query,null,ct).ConfigureAwait(false);
        var rows=Field(response,"data") as object[];
        if(rows!=null)foreach(var row in rows){
            string login=Text(row,"user_login").ToLowerInvariant();
            if(Array.IndexOf(names,login)>=0)games[login]=new ChatSummary.Stats{
                game=Text(row,"game_name").Trim(),viewers=Number(row,"viewer_count",-1),
                started=Text(row,"started_at"),topic=ChatSummary.Stats.Topic(Text(row,"title")),
                sampled=(DateTime.UtcNow.Ticks-621355968000000000L)/TimeSpan.TicksPerSecond};
        }
        return games;
    }

    static void CloseSocket(ClientWebSocket ws)
    {
        if(ws==null)return;
        try { ws.Abort(); } catch {}
        ws.Dispose();
    }

    internal static string[] Channels(string names){
        var channels=new List<string>();
        foreach(string item in Regex.Split((names??"").ToLowerInvariant(),@"[\s,;]+")){
            if(item.Length==0)continue;
            var login=item.TrimStart('#');
            if(!Regex.IsMatch(login,@"\A[a-z0-9_]{1,25}\z"))return new string[0];
            if(!channels.Contains(login))channels.Add(login);
        }
        return channels.Count>10 ? new string[0] : channels.ToArray();
    }
    static string Origin(object ev,Dictionary<string,string> channels){
        string target=Text(ev,"broadcaster_user_id"), source=Text(ev,"source_broadcaster_user_id"), login;
        if(source!="" && source!=target)return null;
        return channels.TryGetValue(target,out login)?login:null;
    }
    // Keep the receive loop running during HTTP lookups and subscription creation.
    public async Task<bool> AddChannelAsync(string name,CancellationToken token,string oldest=null,Func<bool> stillViewed=null){
        if(!Regex.IsMatch(name??"",@"\A[a-z0-9_]{1,25}\z"))throw new SafeError("Enter a Twitch channel name.");
        using(var linked=CancellationTokenSource.CreateLinkedTokenSource(token,stop)){
            var ct=linked.Token;
            await additions.WaitAsync(ct).ConfigureAwait(false);
            try{
                string sid,oldId=null,oldSubscription=null;
                Dictionary<string,string> routes;
                lock(gate){
                    sid=liveSocket;routes=liveChannels;
                    if(sid==null || routes==null)throw new SafeError("Wait for Twitch to finish connecting.");
                    if(routes.ContainsValue(name))return false;
                    if(routes.Count>=10){
                        foreach(var pair in routes)if(pair.Value==oldest)oldId=pair.Key;
                        if(oldId==null||!subscriptions.TryGetValue(oldId,out oldSubscription))
                            throw new SafeError("This session already has 10 channels.");
                    }
                }
                var reply=await HelixRequest(Helix+"users?login="+Uri.EscapeDataString(name),null,ct).ConfigureAwait(false);
                var rows=Field(reply,"data") as object[];
                if(rows==null||rows.Length!=1||!name.Equals(Text(rows[0],"login"),StringComparison.OrdinalIgnoreCase))
                    throw new SafeError("Channel not found: "+name+". Check the spelling.");
                var channelId=Text(rows[0],"id");
                if(!Regex.IsMatch(channelId,@"\A[0-9]+\z"))throw new SafeError("Twitch channel unavailable.");
                lock(gate){
                    if(routes!=liveChannels||sid!=liveSocket)throw new SafeError("Twitch is reconnecting. Try adding again.");
                    if(routes.ContainsKey(channelId))return false;
                }
                string fresh=await Subscribe(channelId,sid,ct).ConfigureAwait(false);
                if(oldId!=null){
                    // Subscribe first so a failed lookup or denied chat leaves the old list intact.
                    Exception failure=null;
                    try{
                        if(stillViewed==null||!stillViewed())throw new SafeError("Stream changed. Keeping the saved channels.");
                        await Unsubscribe(oldSubscription,ct).ConfigureAwait(false);
                    }catch(Exception error){failure=error;}
                    if(failure!=null){
                        try{await Unsubscribe(fresh,ct).ConfigureAwait(false);}
                        catch{expired=true;Dispose();}
                        throw failure;
                    }
                }
                lock(gate){
                    ct.ThrowIfCancellationRequested();
                    if(routes!=liveChannels)throw new SafeError("Session ended. Reconnect first.");
                    if(oldId!=null){routes.Remove(oldId);subscriptions.Remove(oldId);}
                    subscriptions[channelId]=fresh;
                    routes.Add(channelId,name);
                }
                return true;
            }catch(SafeError){throw;}
            catch{token.ThrowIfCancellationRequested();throw new SafeError("Could not add "+name+". Try again.");}
            finally{additions.Release();}
        }
    }
    public async Task ListenAsync(string[] names,Action<string,string> receiveText,Action<string> status,CancellationToken token)
    {
        if(expired || bearer==null)throw new SafeError("Reconnect Twitch to read chat.");
        if(names==null || names.Length==0 || Channels(String.Join(",",names)).Length!=names.Length)
            throw new SafeError("Choose up to ten public Twitch channels.");
        if(Interlocked.Exchange(ref listening,1)!=0)throw new SafeError("A chat is already active.");
        ClientWebSocket current=null, pending=null;
        try
        {
            using(var linked=CancellationTokenSource.CreateLinkedTokenSource(token,stop))
            {
                var ct=linked.Token;
                var channels=new Dictionary<string,string>();
                var lookup=await HelixRequest(Helix+"users?login="+String.Join("&login=",Array.ConvertAll(names,Uri.EscapeDataString)),null,ct).ConfigureAwait(false);
                var data=Field(lookup,"data") as object[];
                foreach(var name in names){
                    var row=Array.Find(data??new object[0],r=>name.Equals(Text(r,"login"),StringComparison.OrdinalIgnoreCase));
                    var id=Text(row,"id");
                    if(!Regex.IsMatch(id,@"\A[0-9]+\z"))throw new SafeError("Channel not found: "+name+". Check the spelling and reconnect.");
                    channels.Add(id,name);
                }
                var endpoint=new Uri(SocketUrl);
                var ids=new HashSet<string>();
                var order=new Queue<string>();
                while(true)
                {
                    ct.ThrowIfCancellationRequested();
                    pending=new ClientWebSocket();
                    pending.Options.KeepAliveInterval=TimeSpan.Zero;
                    using(var limit=CancellationTokenSource.CreateLinkedTokenSource(ct))
                    {
                        limit.CancelAfter(12000);
                        await pending.ConnectAsync(endpoint,limit.Token).ConfigureAwait(false);
                    }
                    var welcome=await Receive(pending,12,ct).ConfigureAwait(false);
                    var session=Field(Field(welcome,"payload"),"session");
                    var sid=Text(session,"id");
                    if(Text(Field(welcome,"metadata"),"message_type")!="session_welcome" || sid=="")
                        throw new SafeError("Twitch chat did not start.");
                    var seconds=Math.Max(10,Math.Min(600,Number(session,"keepalive_timeout_seconds",30)));
                    if(current==null){
                        foreach(var channelId in channels.Keys)subscriptions[channelId]=await Subscribe(channelId,sid,ct).ConfigureAwait(false);
                    }
                    else CloseSocket(current);
                    current=pending;
                    pending=null;
                    ct.ThrowIfCancellationRequested();
                    int count;
                    lock(gate){liveChannels=channels;liveSocket=sid;count=channels.Count;}
                    status("Listening to "+count+" Twitch "+(count==1?"channel":"channels"));
                    while(true)
                    {
                        var packet=await Receive(current,seconds+3,ct).ConfigureAwait(false);
                        object meta=Field(packet,"metadata"), payload=Field(packet,"payload");
                        var kind=Text(meta,"message_type");
                        if(kind=="session_keepalive")continue;
                        if(kind=="revocation")throw new SafeError("Twitch revoked chat access. Reconnect Twitch.");
                        if(kind=="session_reconnect")
                        {
                            lock(gate)liveSocket=null;
                            if(!Uri.TryCreate(Text(Field(payload,"session"),"reconnect_url"),UriKind.Absolute,out endpoint)
                               || endpoint.Scheme!="wss" || endpoint.Host!="eventsub.wss.twitch.tv"
                               || !endpoint.IsDefaultPort || endpoint.UserInfo!="")
                                throw new SafeError("Twitch chat reconnect unavailable.");
                            break;
                        }
                        if(kind!="notification" || Text(meta,"subscription_type")!=TypeName)continue;
                        var ev=Field(payload,"event");
                        string channel;
                        lock(gate)channel=Origin(ev,channels);
                        if(channel==null)continue;
                        var messageId=Text(meta,"message_id");
                        if(messageId=="" || !ids.Add(messageId))continue;
                        order.Enqueue(messageId);
                        if(order.Count>512)ids.Remove(order.Dequeue());
                        string message=ChatText(Field(ev,"message"));
                        ct.ThrowIfCancellationRequested();
                        if(message.Length>0 && message.Length<=2000)receiveText(channel,message);
                    }
                }
            }
        }
        catch(SafeError){throw;}
        catch
        {
            token.ThrowIfCancellationRequested();
            if(expired)throw new SafeError("Twitch authorization ended. Reconnect Twitch.");
            stop.ThrowIfCancellationRequested();
            throw new SafeError("Twitch chat disconnected. Please retry.");
        }
        finally
        {
            lock(gate){liveChannels=null;liveSocket=null;}
            CloseSocket(pending);
            CloseSocket(current);
            Interlocked.Exchange(ref listening,0);
        }
    }

    public void Dispose()
    {
        if(Interlocked.Exchange(ref disposed,1)!=0)return;
        lifetime.Cancel();
        lock(gate){bearer=null;user=null;}
        // Do not abort an in-flight one-use token exchange during an ordinary disconnect.
        exchanges.WaitAsync().ContinueWith(t => {
            try { http.Dispose(); } finally { exchanges.Release(); }
        },CancellationToken.None,TaskContinuationOptions.ExecuteSynchronously,TaskScheduler.Default);
        lifetime.Dispose();
    }
}
