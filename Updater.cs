using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;

partial class PanelApp {
    const string RepoApi="repos/echo0086/EHKOAI/releases/";
    const string SetupName="EHKOAI-Setup.exe";
    internal sealed class ReleaseInfo {
        public string tag_name {get;set;}
        public bool draft {get;set;}
        public bool prerelease {get;set;}
        public DownloadInfo[] assets {get;set;}
    }
    internal sealed class DownloadInfo {
        public long id {get;set;}
        public long size {get;set;}
        public string name {get;set;}
        public string digest {get;set;}
    }
    static string GitHubCLI(){
        foreach(string path in new[]{
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"GitHub CLI","gh.exe"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Programs","GitHub CLI","gh.exe"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"EHKOAI","tools","gh.exe")})
            if(File.Exists(path))return path;
        throw new InvalidOperationException("Install GitHub CLI from https://cli.github.com and run gh auth login with an account that can read echo0086/EHKOAI.");
    }
    static void Fetch(string endpoint, Stream target, long limit, bool download){
        var start=new ProcessStartInfo(GitHubCLI(),"api --hostname github.com "+(download?"-H \"Accept: application/octet-stream\" ":"")+RepoApi+endpoint);
        start.UseShellExecute=false;start.CreateNoWindow=true;
        start.RedirectStandardOutput=true;start.RedirectStandardError=true;
        start.EnvironmentVariables["GH_PROMPT_DISABLED"]="1";
        start.EnvironmentVariables["GH_NO_UPDATE_NOTIFIER"]="1";
        using(var p=Process.Start(start)){
            try{
                p.BeginErrorReadLine();
                var read=Task.Run(delegate{
                    byte[] b=new byte[81920];int n;
                    while((n=p.StandardOutput.BaseStream.Read(b,0,b.Length))>0){
                        if(target.Length+n>limit)throw new InvalidDataException("Unexpected download size.");
                        target.Write(b,0,n);
                    }
                });
                if(!read.Wait(download?300000:25000)||!p.WaitForExit(5000))throw new TimeoutException("GitHub timed out. Please retry.");
                if(p.ExitCode!=0)throw new InvalidOperationException("GitHub is unavailable or access was denied. Check your connection and run gh auth login for the private repository.");
            }finally{if(!p.HasExited)p.Kill();}
        }
    }
    internal static DownloadInfo SelectUpdate(ReleaseInfo release,Version current,out Version version){
        version=null;
        if(release==null || release.draft || release.prerelease || release.tag_name==null || !release.tag_name.StartsWith("v") ||
           !Version.TryParse(release.tag_name.Substring(1),out version) || version.Build<0)throw new InvalidDataException("Invalid GitHub release.");
        if(version.Revision<0)version=new Version(version.Major,version.Minor,version.Build,0);
        if(version<=current)return null;
        foreach(var file in release.assets??new DownloadInfo[0])
            if(file.name==SetupName && file.id>0 && file.size>0 && file.size<2147483648L && file.digest!=null &&
               System.Text.RegularExpressions.Regex.IsMatch(file.digest,@"\Asha256:[a-fA-F0-9]{64}\z"))return file;
        throw new InvalidDataException("The release is missing a verifiable Windows installer.");
    }
    internal static void VerifySetup(string path,DownloadInfo file,Version version){
        using(var input=File.OpenRead(path))
        using(var sha=SHA256.Create()){
            string digest="sha256:"+BitConverter.ToString(sha.ComputeHash(input)).Replace("-","");
            if(input.Length!=file.size || !String.Equals(digest,file.digest,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Installer verification failed. No changes were made.");
        }
        var data=FileVersionInfo.GetVersionInfo(path);
        if(data.ProductName!="EHKOAI" || data.FileVersion!=version.ToString())throw new InvalidDataException("Unexpected installer identity or version.");
    }
    static async void UpdateApp(object sender,RoutedEventArgs args){
        var button=(Button)sender;
        button.IsEnabled=false;button.Content="Checking…";
        try{
            var release=await Task.Run(delegate{
                using(var data=new MemoryStream()){
                    Fetch("latest",data,2097152,false);
                    return new JavaScriptSerializer().Deserialize<ReleaseInfo>(System.Text.Encoding.UTF8.GetString(data.ToArray()));
                }
            });
            var current=Assembly.GetExecutingAssembly().GetName().Version;
            Version next;
            var asset=SelectUpdate(release,current,out next);
            if(asset==null){MessageBox.Show(window,"EHKOAI "+current.ToString(3)+" is up to date.","Updates");return;}
            string home=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Programs","EHKOAI");
            if(!String.Equals(root.TrimEnd('\\'),home,StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Run the installed copy to update. A source checkout stays unchanged.");
            button.Content="Downloading…";
            string folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"EHKOAI","updates",Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(folder);
            string path=Path.Combine(folder,SetupName);
            await Task.Run(delegate{
                using(var output=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                    Fetch("assets/"+asset.id,output,asset.size,true);
            });
            if(exiting)return;
            using(var guard=File.Open(path,FileMode.Open,FileAccess.Read,FileShare.Read)){
                await Task.Run(delegate{VerifySetup(path,asset,next);});
                if(exiting)return;
                using(var stub=Process.Start(new ProcessStartInfo(path,"--update "+Process.GetCurrentProcess().Id){UseShellExecute=false,WorkingDirectory=folder})){}
            }
            EhkoBridge.RequestStop();
            exiting=true;window.Close();Application.Current.Shutdown();
        }catch(Exception ex){
            if(!exiting)MessageBox.Show(window,ex.GetBaseException().Message,"Update unavailable",MessageBoxButton.OK,MessageBoxImage.Warning);
        }finally{button.Content="Update";button.IsEnabled=true;}
    }
}
