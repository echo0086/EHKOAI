using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Web.Script.Serialization;
using System.Diagnostics;

internal sealed class KickClient {
    internal const string Base="https://ehkoai-kick.cocoamonad64.chatgpt.site/";
    static readonly HttpClient http=new HttpClient(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false}){Timeout=TimeSpan.FromSeconds(22)};
    internal static string[] Channels(string names){
        var list=new List<string>();
        foreach(var raw in (names??"").Split(new[]{',',' ','\r','\n','\t'},StringSplitOptions.RemoveEmptyEntries)){
            var name=raw.Trim().ToLowerInvariant();
            if(!KickView.Valid(name))return new string[0];
            if(!list.Contains(name))list.Add(name);
        }
        return list.Count<=10?list.ToArray():new string[0];
    }
    internal sealed class Reply {
        public string session{get;set;}
        public Channel[] channels{get;set;}
    }
    internal sealed class Channel {
        public string name{get;set;}
        public string game{get;set;}
        public bool live{get;set;}
        public ChatSummary.Stats stats{get;set;}
        public Item[] items{get;set;}
    }
    internal sealed class Item {
        public long at{get;set;}
        public long seq{get;set;}
        public string body{get;set;}
    }
    internal static async Task<Reply> Post(string route,string session,object payload){
        var serializer=new JavaScriptSerializer();
        using(var req=new HttpRequestMessage(HttpMethod.Post,Base+route)){
            req.Headers.Authorization=new AuthenticationHeaderValue("Bearer",session);
            req.Content=new StringContent(serializer.Serialize(payload),Encoding.UTF8,"application/json");
            using(var response=await http.SendAsync(req).ConfigureAwait(false)){
                if((int)response.StatusCode==401)throw new UnauthorizedAccessException();
                response.EnsureSuccessStatusCode();
                return serializer.Deserialize<Reply>(await response.Content.ReadAsStringAsync().ConfigureAwait(false));
            }
        }
    }
    internal static string Load(string folder){
        try{
            string file=Path.Combine(folder,"kick-session.bin");
            if(!File.Exists(file))return "";
            var value=Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(file),null,DataProtectionScope.CurrentUser));
            return Regex.IsMatch(value,@"\A[\w-]{43}\z")?value:"";
        }catch{return "";}
    }
    internal static void Save(string folder,string token){
        string file=Path.Combine(folder,"kick-session.bin");
        if(token==""){File.Delete(file);return;}
        if(!Regex.IsMatch(token,@"\A[\w-]{43}\z"))throw new InvalidDataException();
        Directory.CreateDirectory(folder);
        File.WriteAllBytes(file,ProtectedData.Protect(Encoding.UTF8.GetBytes(token),null,DataProtectionScope.CurrentUser));
    }
}
partial class PanelApp {
    static string[] KickViewing(){
        return settings!=null&&settings.Titles&&!settings.Paused?KickView.Read(settings.Display):null;
    }
    static readonly Dictionary<string,string[]> kickBadges=new Dictionary<string,string[]>();
    static string lastKick="";
    static void UpdateBadges(){
        var view=KickViewing();
        var badge=Find<Border>("KickBadges");
        if(view==null){
            badge.Visibility=Visibility.Collapsed;
            Find<Canvas>("Wave").Visibility=Visibility.Visible;
            if(lastKick!=""){lastKick="";kickBadges.Clear();}
            return;
        }
        if(lastKick!=view[1]){kickBadges.Clear();lastKick=view[1];}
        if(!kickBadges.ContainsKey(lastKick))kickBadges[lastKick]=new[]{"—","—"};
        var stats=kickBadges[lastKick];
        if(view[3]!="-1"&&view[5]!="-1")stats[0]=view[5]+"% to Lv "+view[3];
        if(view[4]!="-1")stats[1]=view[4];
        Label("KickLevel",stats[0]=="—"?"Open Kick profile":stats[0]);Label("KickStreak","Reward streak  "+stats[1]+(stats[1]=="—"?"":stats[1]=="1"?" day":" days"));
        Find<Canvas>("Wave").Visibility=Visibility.Collapsed;
        badge.Visibility=Visibility.Visible;
    }
    sealed class KickTab {
        readonly DispatcherTimer tick=new DispatcherTimer{Interval=TimeSpan.FromSeconds(3)};
        readonly Dictionary<string,ChatSummary> chats=new Dictionary<string,ChatSummary>();
        readonly Dictionary<string,long> after=new Dictionary<string,long>();
        readonly Dictionary<string,string> games=new Dictionary<string,string>();
        readonly Dictionary<string,EhkoRecap> feeds=new Dictionary<string,EhkoRecap>();
        readonly Dictionary<string,int> turns=new Dictionary<string,int>();
        readonly HashSet<string> live=new HashSet<string>();
        readonly string folder;
        readonly RecapPreferences prefs;
        readonly StackPanel body=new StackPanel{Margin=new Thickness(22)};
        readonly TextBox channels,extra;
        readonly PasswordBox pin;
        readonly TextBlock state,summary,joke;
        readonly CheckBox share,auto;
        readonly Button connect,pair;
        readonly WrapPanel ratings;
        string session,voteChannel="",stamp="";
        int voteStyle,epoch;
        bool running,busy,ownsCard;
        DateTime due,good;
        public UIElement Content{get{return new ScrollViewer{Content=body,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};}}
        TextBlock Text(string s,int size=14,string color="#C1CFE2"){
            var t=new TextBlock{Text=s,TextWrapping=TextWrapping.Wrap,Foreground=Ink(color),FontSize=size,Margin=new Thickness(0,0,0,10)};body.Children.Add(t);return t;
        }
        TextBox Input(string hint){
            var t=new TextBox{ToolTip=hint,Padding=new Thickness(7),Margin=new Thickness(0,0,0,9)};
            System.Windows.Automation.AutomationProperties.SetName(t,hint);body.Children.Add(t);return t;
        }
        CheckBox Check(string caption,bool initial){
            var c=new CheckBox{Content=caption,Foreground=Ink("#EDF6FF"),IsChecked=initial,Margin=new Thickness(0,3,0,10)};body.Children.Add(c);return c;
        }
        WrapPanel Row(){var p=new WrapPanel();body.Children.Add(p);return p;}
        Button Btn(WrapPanel row,string title,RoutedEventHandler handler){
            var b=new Button{Content=title,Style=(Style)window.FindResource(typeof(Button)),Padding=new Thickness(11,7,11,7),Margin=new Thickness(0,0,7,7)};
            b.Click+=handler;row.Children.Add(b);return b;
        }
        public KickTab(string directory,RecapPreferences saved){
            folder=directory;prefs=saved;session=KickClient.Load(folder);
            Text("Kick chat recap",23,"#BCFF97").FontWeight=FontWeights.SemiBold;
            Text("Read-only  •  Rolling 10 minutes  •  Recent comments weigh more",13,"#94EBC1");
            Text("Open your Kick avatar menu while watching to refresh your reward streak and progress toward the next level. Only your dashboard shows these badges.",13);
            Text("Follow up to 10 public channels, even with their tabs closed. Separate names with commas. The EHKOAI relay processes public chat and briefly buffers filtered text for local recaps.");
            channels=Input("Kick channel names");channels.Text=prefs.Names;
            extra=Input("More Kick channels");
            var actions=Row();
            Btn(actions,"+ Add channels",(s,e)=>SaveList(true));
            Btn(actions,"Save channels",(s,e)=>SaveList(false));
            auto=Check("Auto-add Kick channels I view",prefs.AutoAdd);
            share=Check("Use Kick recaps for Discord status",prefs.Share);
            Text("Install or reload EHKOAI · YouTube and Kick in Chrome and enable public page titles. Only playing Kick channels on your selected monitor can be shared. At 10 channels, auto-add replaces the first saved channel.",13);
            var account=Row();
            connect=Btn(account,"Connect",Connect);
            Btn(account,"Forget session",Forget);
            pin=new PasswordBox{Visibility=Visibility.Collapsed,Padding=new Thickness(7),MaxLength=32,ToolTip="One-time Kick connection code"};
            body.Children.Add(pin);
            pair=Btn(Row(),"Finish connection",Pair);pair.Visibility=Visibility.Collapsed;
            state=Text(session==""?"Disconnected":"Saved sign-in · Connect to resume",14,"#A8FA91");
            joke=Text("",14,"#9AE7FF");
            ratings=Row();ratings.Visibility=Visibility.Collapsed;
            Btn(ratings,"More like this",(s,e)=>Vote(2));Btn(ratings,"Less like this",(s,e)=>Vote(-2));
            summary=Text("Connect to see what chat is reacting to.",16,"#F2F6FF");
            auto.Click+=(s,e)=>Persist();
            share.Click+=(s,e)=>{if(share.IsChecked!=true)ClearFeeds();Persist();Render();};
            tick.Tick+=async(s,e)=>await Poll();
            if(prefs.Resume&&session!="")Start();
        }
        bool Persist(){
            prefs.AutoAdd=auto.IsChecked==true;
            try{prefs.Save(prefs.Names,share.IsChecked==true,running&&(prefs.AutoAdd||prefs.Names.Length>0));return true;}
            catch{state.Text="Could not save Kick preferences.";return false;}
        }
        bool SaveList(bool add,string viewed=null){
            var raw=(add?prefs.Names+","+extra.Text:channels.Text).Trim();
            var list=viewed==null?KickClient.Channels(raw):RecapPreferences.WithViewed(KickClient.Channels(prefs.Names),viewed);
            if(list.Length==0&&raw.Length!=0){state.Text="Use 1–10 valid Kick channel names.";return false;}
            var previous=prefs.Names;
            prefs.Names=String.Join(", ",list);
            if(!Persist()){prefs.Names=previous;return false;}
            channels.Text=prefs.Names;extra.Clear();
            epoch++;
            foreach(var n in feeds.Keys.Except(list).ToArray()){feeds[n].Dispose();feeds.Remove(n);}
            foreach(var n in KickClient.Channels(previous).Except(list)){
                chats.Remove(n);after.Remove(n);games.Remove(n);turns.Remove(n);live.Remove(n);
            }
            due=DateTime.MinValue;state.Text="Kick channels saved.";Render();return true;
        }
        void Connect(object sender,RoutedEventArgs args){
            if(running){Stop();Persist();return;}
            if(!SaveList(false))return;
            if(session!=""){Start();return;}
            pin.Visibility=pair.Visibility=Visibility.Visible;
            state.Text="Sign in with Kick. Paste the one-time code above, then choose Finish connection.";
            try{Process.Start(new ProcessStartInfo(KickClient.Base+"connect"){UseShellExecute=true});}
            catch{state.Text="Open "+KickClient.Base+"connect to sign in.";}
        }
        async void Pair(object sender,RoutedEventArgs args){
            string code=pin.Password.Trim();pin.Clear();
            if(!Regex.IsMatch(code,@"\A[\w-]{18}\z")){state.Text="Use the one-time code from the Kick connection page.";return;}
            pair.IsEnabled=connect.IsEnabled=false;
            int gen=epoch;
            try{
                var result=await KickClient.Post("pair",code,new{});
                if(epoch!=gen)return;
                KickClient.Save(folder,result.session);session=result.session;
                pin.Visibility=pair.Visibility=Visibility.Collapsed;Start();
            }catch{state.Text="Pairing failed. Select Connect to get a fresh code.";}
            finally{pair.IsEnabled=connect.IsEnabled=true;}
        }
        async void Forget(object sender,RoutedEventArgs args){
            var old=session;Stop();session="";pin.Clear();pin.Visibility=pair.Visibility=Visibility.Collapsed;
            try{prefs.Delete();KickClient.Save(folder,"");channels.Clear();extra.Clear();share.IsChecked=auto.IsChecked=false;}
            catch{state.Text="Windows could not remove the saved Kick session.";return;}
            state.Text="Saved Kick session and channels removed.";
            if(old!="")try{await KickClient.Post("forget",old,new{});}catch{if(session=="")state.Text="Local session removed. Server revocation could not be confirmed.";}
        }
        void Start(){
            running=true;connect.Content="Disconnect";state.Text="Connected to Kick";due=DateTime.MinValue;
            Persist();tick.Start();
        }
        void ClearFeeds(){foreach(var f in feeds.Values)f.Dispose();feeds.Clear();}
        public void Stop(){
            running=false;epoch++;tick.Stop();ClearFeeds();live.Clear();chats.Clear();after.Clear();games.Clear();turns.Clear();
            if(ownsCard&&cardIsKick)ShowCurrentStream();ownsCard=false;
            connect.Content="Connect";state.Text="Disconnected";summary.Text="Recaps cleared.";joke.Text="";ratings.Visibility=Visibility.Collapsed;
        }
        void Vote(int delta){
            prefs.Rate(voteChannel,voteStyle,delta);Persist();ratings.Visibility=Visibility.Collapsed;joke.Text="Feedback saved for "+voteChannel;
        }
        async Task Poll(){
            if(!running)return;
            var view=KickViewing();
            var list=KickClient.Channels(prefs.Names);
            if(auto.IsChecked==true&&view!=null&&view[2]=="1"&&KickView.Valid(view[1])&&!list.Contains(view[1])&&channels.Text==prefs.Names&&extra.Text==""){
                if(SaveList(false,view[1]))list=KickClient.Channels(prefs.Names);
            }
            if(DateTime.UtcNow-good>TimeSpan.FromSeconds(45)){live.Clear();chats.Clear();ClearFeeds();}
            Render();
            if(busy||DateTime.UtcNow<due)return;
            if(list.Length==0){state.Text="Connected · Add channels or enable auto-add.";return;}
            busy=true;int gen=epoch;due=DateTime.UtcNow.AddSeconds(9);
            try{
                var result=await KickClient.Post("poll",session,new{channels=list,after=new Dictionary<string,long>(after)});
                if(gen!=epoch||!running)return;
                var active=new HashSet<string>();
                foreach(var c in result.channels){
                    if(!list.Contains(c.name)||!c.live||(!String.IsNullOrEmpty(c.game)&&EhkoRecap.SafeGame(c.game)==""))continue;
                    active.Add(c.name);games[c.name]=EhkoRecap.SafeGame(c.game);
                    if(!chats.ContainsKey(c.name))chats[c.name]=new ChatSummary();
                    if(c.stats!=null)chats[c.name].Meta=c.stats;
                    foreach(var item in c.items){
                        if(after.ContainsKey(c.name)&&after[c.name]>=item.seq)continue;
                        after[c.name]=item.seq;
                        if(item.at==0||item.at>=(DateTime.UtcNow.Ticks-621355968000000000L)/TimeSpan.TicksPerSecond-16)chats[c.name].Add(item.body);
                    }
                }
                foreach(var n in chats.Keys.Except(active).ToArray())chats.Remove(n);
                live.Clear();live.UnionWith(active);
                good=DateTime.UtcNow;
                state.Text="Connected · "+active.Count+" live · "+result.channels.Length+" of "+list.Length+" channels found";
                Render();
            }catch(UnauthorizedAccessException){
                if(gen==epoch){Stop();session="";state.Text="Kick session expired. Connect again.";}
            }catch{if(gen==epoch){state.Text="Kick relay unavailable. Retrying in 30 seconds.";due=DateTime.UtcNow.AddSeconds(30);}}
            finally{busy=false;}
        }
        void Render(){
            var view=KickViewing();
            string selected=view==null?"":view[1];
            var video=YouTubeInput.Read();
            string simulcast=video!=null&&video.Length>=6&&video[1]=="1"&&video[5]!=""&&
                settings.Titles&&!settings.Paused&&video[0]==settings.Display&&specificity.SelectedIndex>0
                ?video[4].ToLowerInvariant():"";
            bool sharing=running&&share.IsChecked==true;
            var info=EhkoBridge.Read();
            var lines=new List<string>();
            if(!sharing||voteChannel!=selected||!live.Contains(selected)||info==null){
                ratings.Visibility=Visibility.Collapsed;joke.Text="";
            }
            if(sharing&&info!=null&&info.Length>9&&stamp!=info[7]){
                var parts=info[8].Split(':');int style;
                if(parts.Length>=3&&parts[0].StartsWith("recap")&&parts[1]=="kick."+selected&&live.Contains(parts[1].Substring(5))&&int.TryParse(parts[2],out style)&&style>=0&&style<=2){
                    voteChannel=parts[1].Substring(5);voteStyle=style;stamp=info[7];
                    turns[voteChannel]=turns.ContainsKey(voteChannel)?turns[voteChannel]+1:1;
                    joke.Text=voteChannel+" · "+EhkoRecap.Style(style)+"\n"+info[9];ratings.Visibility=Visibility.Visible;
                }
            }
            foreach(var n in feeds.Keys.ToArray())if(!sharing||!live.Contains(n)||(n!=selected&&n!=simulcast)){feeds[n].Dispose();feeds.Remove(n);}
            if(!sharing){ratings.Visibility=Visibility.Collapsed;joke.Text="";}
            bool showing=false;
            foreach(var n in KickClient.Channels(prefs.Names)){
                if(!live.Contains(n)){lines.Add(n+" · Waiting for a public live stream");continue;}
                int theme,mood,detail,other;string hints;
                var chat=chats[n];
                string desc=chat.Describe(out theme,out mood,out detail,out other,out hints,EhkoRecap.Detail);
                if(other>0)desc+=" "+EhkoRecap.Detail(other);
                // Keep the ten-minute summary for reading. Only recent evidence can drive a status.
                chat.Describe(out theme,out mood,out detail,out other,out hints,EhkoRecap.Detail,true);
                string game=games[n];
                string topics=EhkoRecap.KickTopics(n,view,EhkoRecap.DetailedCode(theme,mood,0,detail),hints,
                    sharing,specificity.SelectedIndex,settings!=null&&settings.AI,info);
                var pulse=chat.Measure(game,DateTime.UtcNow);
                string caption=n==selected&&sharing&&settings.ChromeCC&&info!=null&&info.Length>21&&info[13]=="kick."+n?info[21]:"";
                string metrics=pulse.Display(hints,caption,EhkoRecap.Mood(mood));
                string line=n+(game==""?"":" · "+game)+"\n"+metrics+"\n"+topics+"\n"+desc;
                if(sharing&&(n==selected||n==simulcast)){
                    try{
                        int style=prefs.Choose(n,mood,turns.ContainsKey(n)?turns[n]:0,chat.LearnedStyle());
                        if(!feeds.ContainsKey(n))feeds[n]=new EhkoRecap("kick."+n);
                        feeds[n].Update(EhkoRecap.DetailedCode(theme,mood,style,detail),game,hints,true,pulse.Stamp,pulse.Kind,pulse.Topic,pulse.Score);
                    }catch{ClearFeeds();state.Text="Kick sharing unavailable. Recaps remain private.";}
                }
                if(n!=selected){lines.Add(line);continue;}
                lines.Insert(0,line);
                if(view[2]=="1"||info==null||info.Length<14||info[13]==""||info[13]=="kick."+n){
                    ShowCurrentStream(n,game,mood,desc,true,topics,metrics);showing=true;
                }
            }
            if(!showing&&ownsCard&&cardIsKick)ShowCurrentStream();
            ownsCard=showing;summary.Text=String.Join("\n\n",lines);
        }
    }
}
