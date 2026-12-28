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
    static void Fetch(string endpoint, Stream target, long limit, bool download){
        var uri=new Uri("https://api.github.com/"+RepoApi+endpoint);
        for(int hop=0;hop<5;hop++){
            if(uri.Scheme!="https" || !uri.IsDefaultPort || uri.UserInfo.Length!=0 ||
               (uri.Host!="api.github.com" && (!download || (uri.Host!="release-assets.githubusercontent.com" && uri.Host!="objects.githubusercontent.com" && uri.Host!="github.com"))))
                throw new InvalidDataException("Unexpected release download location.");
            var request=(System.Net.HttpWebRequest)System.Net.WebRequest.Create(uri);
            request.UserAgent="EHKOAI-Update/"+Assembly.GetExecutingAssembly().GetName().Version;
            request.Accept=download?"application/octet-stream":"application/vnd.github+json";
            request.AllowAutoRedirect=false;
            request.UseDefaultCredentials=false;
            request.Timeout=30000;request.ReadWriteTimeout=60000;
            request.CachePolicy=new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
            try{
                using(var response=(System.Net.HttpWebResponse)request.GetResponse()){
                    int status=(int)response.StatusCode;
                    if(status>=300 && status<400 && response.Headers["Location"]!=null){
                        uri=new Uri(uri,response.Headers["Location"]);continue;
                    }
                    if(status!=200 || response.ContentLength>limit)throw new InvalidDataException("Unexpected release response.");
                    using(var input=response.GetResponseStream()){
                        byte[] b=new byte[81920];int n;
                        while((n=input.Read(b,0,b.Length))>0){
                            if(target.Length+n>limit)throw new InvalidDataException("Unexpected download size.");
                            target.Write(b,0,n);
                        }
                    }
                    return;
                }
            }catch(System.Net.WebException e){
                using(var response=e.Response as System.Net.HttpWebResponse){
                    if(response!=null && ((int)response.StatusCode==429 || response.Headers["X-RateLimit-Remaining"]=="0"))
                        throw new InvalidOperationException("GitHub has temporarily limited update checks. Try again later.");
                    throw new InvalidOperationException("Could not reach the public EHKOAI release. Check your connection and retry.");
                }
            }
        }
        throw new InvalidDataException("Too many download redirects.");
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
    static Version declinedUpdate;
    static bool ShouldOfferUpdate(bool automatic,Version next){
        return next!=null && (!automatic || !next.Equals(declinedUpdate));
    }
    static async void UpdateApp(object sender,RoutedEventArgs args){
        await CheckForUpdate(false);
    }
    static readonly string declinePath=Path.Combine(Path.GetDirectoryName(EhkoSettings.FileName),"update-declined.txt");
    static void ScheduleUpdates(bool workerCheck){
        // Dashboard refresh stops in the tray, so update checks need their own clock.
        if(workerCheck){
            try{Version.TryParse(File.ReadAllText(declinePath),out declinedUpdate);}catch(IOException){}catch(UnauthorizedAccessException){}
        }else{
            try{File.Delete(declinePath);}catch(IOException){}catch(UnauthorizedAccessException){}
        }
        var hourly=new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromHours(1)};
        hourly.Tick+=async (s,e)=>await CheckForUpdate(true);
        Application.Current.Exit+=(s,e)=>hourly.Stop();
        hourly.Start();
    }
    static async Task CheckForUpdate(bool automatic){
        var button=Find<Button>("Update");
        if(!button.IsEnabled || exiting)return;
        bool approved=false;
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
            if(exiting)return;
            if(asset==null){if(!automatic)MessageBox.Show(window,"EHKOAI "+current.ToString(3)+" is up to date.","Updates");return;}
            if(!ShouldOfferUpdate(automatic,next))return;
            string home=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Programs","EHKOAI");
            if(!String.Equals(root.TrimEnd('\\'),home,StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Run the installed copy to update. A source checkout stays unchanged.");
            string question="EHKOAI "+next.ToString(3)+" is available. You have "+current.ToString(3)+".\n\nDownload "+(asset.size/1000000.0).ToString("0.#")+" MB from GitHub, install and restart now? Your settings will be kept.\n\nChoose No to wait until a later launch or use Update.";
            var choice=window.IsVisible
                ? MessageBox.Show(window,question,"EHKOAI update",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)
                : MessageBox.Show(question,"EHKOAI update",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No);
            if(exiting)return;
            if(choice!=MessageBoxResult.Yes){
                declinedUpdate=next;
                try{File.WriteAllText(declinePath,next.ToString());}catch(IOException){}catch(UnauthorizedAccessException){}
                return;
            }
            approved=true;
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
            if(!exiting && (!automatic || approved)){
                if(window.IsVisible)MessageBox.Show(window,ex.GetBaseException().Message,"Update unavailable",MessageBoxButton.OK,MessageBoxImage.Warning);
                else MessageBox.Show(ex.GetBaseException().Message,"Update unavailable",MessageBoxButton.OK,MessageBoxImage.Warning);
            }
        }finally{button.Content="Update";button.IsEnabled=true;}
    }
}
