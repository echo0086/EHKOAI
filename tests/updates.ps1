$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework
$code=Get-Content ./Updater.cs -Raw
$code=$code.Substring(0,$code.IndexOf('    static async void UpdateApp'))+@"
    public static void RunTests(){
        var asset=new DownloadInfo{name=SetupName,id=1,size=20,digest="sha256:"+new String('a',64)};
        var release=new ReleaseInfo{tag_name="v2.3.0",assets=new[]{asset}};
        Version next;
        if(SelectUpdate(release,new Version(2,2,0,0),out next)!=asset)throw new Exception("upgrade");
        if(SelectUpdate(release,new Version(2,3,0,0),out next)!=null)throw new Exception("same version");
        if(SelectUpdate(release,new Version(3,0),out next)!=null)throw new Exception("downgrade");
        var newer=new Version(2,4,0,0);
        if(!ShouldOfferUpdate(true,newer))throw new Exception("First prompt");
        declinedUpdate=newer;
        if(ShouldOfferUpdate(true,newer)||!ShouldOfferUpdate(false,newer)||!ShouldOfferUpdate(true,new Version(2,4,1,0)))throw new Exception("Repeated update popup");
        bool rejected=false;
        try{VerifySetup(Assembly.GetExecutingAssembly().Location,asset,next);}catch(InvalidDataException){rejected=true;}
        if(!rejected)throw new Exception("tamper check");
        asset.digest=null;rejected=false;
        try{SelectUpdate(release,new Version(2,2),out next);}catch(InvalidDataException){rejected=true;}
        if(!rejected)throw new Exception("missing digest");
    }
}
"@
$code=$code.Replace('partial class PanelApp','public partial class PanelApp').Replace('Assembly.GetExecutingAssembly().Location','typeof(String).Assembly.Location')
Add-Type -TypeDefinition $code -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll,PresentationFramework
[PanelApp]::RunTests()
'Update version, downgrade and digest checks passed'
# Exercise the actual dashboard timer with a short interval and an isolated fake update callback.
$source=Get-Content ./Updater.cs -Raw
$begin=$source.IndexOf('    static void ScheduleUpdates')
$end=$source.IndexOf('    static async Task CheckForUpdate')
$method=$source.Substring($begin,$end-$begin)
if(!$method.Contains('Interval=TimeSpan.FromHours(1)')){throw 'Hourly schedule changed'}
$method=$method.Replace('TimeSpan.FromHours(1)','TimeSpan.FromMilliseconds(40)')
$probe=@"
using System;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
public static class UpdateTimerProbe {
    static int calls;
    static string declinePath=Path.Combine(Path.GetTempPath(),Guid.NewGuid().ToString());
    static Version declinedUpdate;
    static Task CheckForUpdate(bool automatic){
        if(automatic && ++calls==2)Application.Current.Shutdown();
        return Task.FromResult(0);
    }
    $method
    public static void Run(){
        var app=new Application{ShutdownMode=ShutdownMode.OnExplicitShutdown};
        ScheduleUpdates(true);
        var timeout=new DispatcherTimer{Interval=TimeSpan.FromSeconds(3)};
        timeout.Tick+=(s,e)=>app.Shutdown();
        timeout.Start();
        app.Run();
        if(calls!=2)throw new Exception("Expected two update ticks without a visible dashboard");
    }
}
"@
Add-Type -TypeDefinition $probe -ReferencedAssemblies System.dll,System.Core.dll,PresentationFramework,PresentationCore,WindowsBase,System.Xaml
[UpdateTimerProbe]::Run()
'Passed recurring background update timer'
