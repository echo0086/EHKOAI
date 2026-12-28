$ErrorActionPreference='Stop'
# Exercise the dashboard decision path without network access, windows or processes.
$source=Get-Content ./Updater.cs -Raw
$head=$source.Substring(0,$source.IndexOf('    static void Fetch'))
$head=$head.Replace('partial class PanelApp','public partial class PanelApp')
$select=$source.Substring($source.IndexOf('    internal static DownloadInfo SelectUpdate'),$source.IndexOf('    internal static void VerifySetup')-$source.IndexOf('    internal static DownloadInfo SelectUpdate'))
$logic=$source.Substring($source.IndexOf('    static async Task CheckForUpdate'))
$logic=$logic.Substring(0,$logic.IndexOf('            string folder='))+'            downloads++;'+$logic.Substring($logic.IndexOf('        }catch(Exception ex)'))
$logic=$logic.Replace('MessageBox.Show(','Ask(').Replace('Assembly.GetExecutingAssembly().GetName().Version','new Version(2,3,2,0)')
$select+=$source.Substring($source.IndexOf('    static Version declinedUpdate'),$source.IndexOf('    static async void UpdateApp')-$source.IndexOf('    static Version declinedUpdate'))
$harness=@"
    static string declinePath=Path.Combine(Path.GetTempPath(),Guid.NewGuid().ToString());
    static bool exiting=false, offline=false, allow=false;
    static int prompts,downloads;
    static string version="v2.3.3";
    static string root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Programs","EHKOAI");
    class Button {public bool IsEnabled=true; public string Content;}
    class View {public bool IsVisible;}
    static View window=new View();
    static Button button=new Button();
    static Button Find<T>(string name){return button;}
    static MessageBoxResult Ask(params object[] args){ prompts++;return allow?MessageBoxResult.Yes:MessageBoxResult.No; }
    static void Fetch(string endpoint,Stream stream,long limit,bool asset){
        if(offline)throw new IOException();
        var model=new ReleaseInfo{tag_name=version,assets=new[]{new DownloadInfo{id=1,size=100,name=SetupName,digest="sha256:"+new string('a',64)}}};
        var data=System.Text.Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(model));stream.Write(data,0,data.Length);
    }
    public static void Test(){
        CheckForUpdate(true).Wait();
        if(prompts!=1||downloads!=0||!button.IsEnabled)throw new Exception("hidden decline");
        CheckForUpdate(true).Wait();
        if(prompts!=1||downloads!=0)throw new Exception("repeated decline");
        File.Delete(declinePath);
        window.IsVisible=true;allow=true;CheckForUpdate(false).Wait();
        if(prompts!=2||downloads!=1)throw new Exception("approve");
        version="v2.3.2";CheckForUpdate(true).Wait();
        offline=true;CheckForUpdate(true).Wait();
        if(prompts!=2||downloads!=1)throw new Exception("quiet launch");
        CheckForUpdate(false).Wait();
        if(prompts!=3||downloads!=1)throw new Exception("manual check");
    }
"@
Add-Type -TypeDefinition ($head+$harness+$select+$logic) -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll,PresentationFramework,WindowsBase,PresentationCore
[PanelApp]::Test()
'Passed launch consent, decline, offline and up-to-date checks'
