$ErrorActionPreference='Stop'
# Run the production parsers, preference store and EventSub code against an in-memory HTTP handler.
$recap=Get-Content -Raw ./Recap.cs
$kick=Get-Content -Raw ./KickTab.cs
$twitch=Get-Content -Raw ./TwitchClient.cs
$mock=@"
    sealed class Fake : HttpMessageHandler {
        internal static string deleted="";
        internal static bool fail;
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken ct){
            if(request.Method==HttpMethod.Delete){
                deleted=request.RequestUri.Query;
                return Task.FromResult(new HttpResponseMessage(fail&&deleted=="?id=old"?HttpStatusCode.BadRequest:HttpStatusCode.NoContent));
            }
            var json=request.Method==HttpMethod.Get?"{'data':[{'login':'newstream','id':'99'}]}":"{'data':[{'status':'enabled','id':'fresh'}]}";
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK){Content=new StringContent(json.Replace((char)39,(char)34))});
        }
    }
    public static void TestSwap(int mode){
        using(var client=new TwitchClient("testclient")){
            client.liveSocket="socket";client.bearer="fake";client.user="100";
            client.liveChannels=new Dictionary<string,string>();
            for(int i=0;i<10;i++)client.liveChannels.Add(i.ToString(),"stream"+i);
            client.subscriptions.Add("0","old");
            Fake.deleted="";Fake.fail=mode==2;
            bool ok=false;
            try{ok=client.AddChannelAsync("newstream",CancellationToken.None,mode==3?null:"stream0",()=>mode!=1).GetAwaiter().GetResult();}
            catch(InvalidOperationException){if(mode==0)throw;}
            if(ok!=(mode==0)||client.liveChannels.Count!=10||client.liveChannels.ContainsKey("0")==ok||
                client.liveChannels.ContainsKey("99")!=ok||Fake.deleted!=(mode==3?"":ok?"?id=old":"?id=fresh"))
                throw new Exception("Wrong Twitch replacement mode "+mode);
        }
    }
"@
$twitch=$twitch.Replace('new HttpClientHandler { AllowAutoRedirect=false, UseCookies=false }','new Fake()')
if(!$twitch.Contains('new HttpClient(new Fake())')){throw 'Missing mock transport'}
$twitch=$twitch.Insert($twitch.LastIndexOf('}'),$mock).Replace('internal sealed class TwitchClient','public sealed class TwitchClient')
$recap=$recap.Substring(0,$recap.IndexOf('partial class PanelApp')).Replace('internal sealed class RecapPreferences','public sealed class RecapPreferences').Replace('internal ','public ')
$kick=$kick.Substring(0,$kick.IndexOf('    internal sealed class Reply'))+'}'
$folder=New-Item -ItemType Directory -Path ("work/limit-"+[guid]::NewGuid().ToString('N'))
$twitch|Set-Content "$folder/twitch.cs" -Encoding utf8
$recap|Set-Content "$folder/recap.cs" -Encoding utf8
$kick|Set-Content "$folder/kick.cs" -Encoding utf8
$wpf="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\WPF"
Add-Type -Path "$folder/twitch.cs","$folder/recap.cs","$folder/kick.cs",./Bridge.cs,./ChatSummary.cs -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll,System.Net.Http.dll,System.Security.dll,"$wpf\PresentationFramework.dll","$wpf\WindowsBase.dll"
foreach($platform in $true,$false){
    $prefs=[RecapPreferences]::new($folder.FullName,$false,$platform)
    $prefs.AutoAdd=$true
    $list=[string[]]@()
    foreach($i in 0..11){$list=[RecapPreferences]::WithViewed($list,"stream$i")}
    if($list.Count -ne 10 -or $list[0] -ne 'stream2' -or $list[9] -ne 'stream11'){throw 'oldest first'}
    $same=[RecapPreferences]::WithViewed($list,'stream2')
    if(($same -join ',') -ne ($list -join ',')){throw 'revisit'}
    $prefs.Save(($list -join ', '),$true,$true)
    $copy=[RecapPreferences]::new($folder.FullName,$true,$platform)
    if(!$copy.AutoAdd -or !$copy.Share -or !$copy.Resume -or $copy.Names -ne ($list -join ', ')){throw 'saved list'}
}
foreach($i in 0..3){[TwitchClient]::TestSwap($i)}
'Passed FIFO rollover, repeat visits, Kick and Twitch persistence, EventSub replacement, changed view, rollback and manual limit'
