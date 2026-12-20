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
