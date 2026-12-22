using System;
using System.IO;
using System.Drawing;
using System.Windows.Forms;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.ComponentModel;
using System.Collections.Generic;
using System.Threading;
[assembly: AssemblyTitle("EHKOAI Setup")]
[assembly: AssemblyDescription("Per-user setup for EHKOAI")]
[assembly: AssemblyProduct("EHKOAI")]
[assembly: AssemblyVersion("2.5.2.0")]
[assembly: AssemblyFileVersion("2.5.2.0")]
internal sealed class Entry {
    internal string Name, Hash;
    internal long Size;
    internal Entry(string name, long size, string hash) {Name=name; Size=size; Hash=hash;}
}
internal static partial class Setup {
    internal static readonly string Home=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Programs","EHKOAI");
    internal static long Size { get { long total=0; foreach(Entry e in Files) total+=e.Size; return total; } }
    [STAThread] static int Main(string[] args) {
        // Test the actual embedded payload in a new, empty folder without touching any user settings.
        if(args.Length==2 && args[0]=="--extract-only"){
            try {
                string path=Path.GetFullPath(args[1]);
                if(Directory.Exists(path)||File.Exists(path))return 3;
                Extract(path,null);
                return 0;
            } catch(Exception e) {Console.Error.WriteLine(e.ToString()); return 4; }
        }
        int pid;
        if(args.Length==2 && args[0]=="--update" && int.TryParse(args[1],out pid) && pid>0)return Update(pid);
        if(args.Length!=0)return 2;
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using(Form f=new InstallerForm())Application.Run(f);
        return 0;
    }
    static void SafeDirectory(string path) {
        if(Directory.Exists(path) && (File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)
            throw new IOException("This folder is redirected. Check the installation path.\r\n"+path);
    }
    // Authenticode appends a WIN_CERTIFICATE table after the aligned payload.
    // This checks framing only. Windows verifies trust, and each payload hash is checked below.
    internal static bool ValidLayout(Stream source,long end) {
        if(source.Length==end)return true;
        long aligned=(end+7)&~7L;
        if(source.Length<aligned+8)return false;
        var reader=new BinaryReader(source);
        source.Position=60;
        long pe=reader.ReadUInt32();
        if(pe+168>end)return false;
        source.Position=pe;
        if(reader.ReadUInt32()!=0x4550)return false;
        source.Position=pe+24;
        if(reader.ReadUInt16()!=0x20b)return false;
        source.Position=pe+24+112+4*8;
        long offset=reader.ReadUInt32(),size=reader.ReadUInt32();
        if(offset!=aligned||offset+size!=source.Length||size<8)return false;
        source.Position=end;
        while(source.Position<aligned)if(reader.ReadByte()!=0)return false;
        while(source.Position<source.Length){
            long start=source.Position;
            if(source.Length-start<8)return false;
            long length=reader.ReadUInt32();
            if(length<=8||reader.ReadUInt16()!=0x200||reader.ReadUInt16()!=2)return false;
            source.Position=start+((length+7)&~7L);
        }
        return source.Position==source.Length;
    }
    internal static void Extract(string path,BackgroundWorker worker) {
        Directory.CreateDirectory(path);
        SafeDirectory(path);
        long total=Size, done=0; int last=-1;
        if(new DriveInfo(Path.GetPathRoot(path)).AvailableFreeSpace < total+32L*1024*1024)
            throw new IOException("Please free at least 2.7 GB of disk space, then try again.");
        byte[] buf=new byte[1024*1024];
        using(FileStream source=new FileStream(Assembly.GetExecutingAssembly().Location,FileMode.Open,FileAccess.Read,FileShare.Read,1024*1024,FileOptions.SequentialScan)){
            if(!ValidLayout(source,StubSize+total))throw new InvalidDataException("Invalid setup file. Please obtain a fresh copy.");
            source.Position=StubSize;
            foreach(Entry e in Files){
                string file=Path.GetFullPath(Path.Combine(path,e.Name));
                if(!file.StartsWith(path.TrimEnd('\\')+"\\",StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException();
                Directory.CreateDirectory(Path.GetDirectoryName(file));
                using(SHA256 sha=SHA256.Create())
                using(FileStream dst=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None,1024*1024,FileOptions.SequentialScan)){
                    long left=e.Size;
                    while(left>0){
                        if(worker!=null && worker.CancellationPending)throw new OperationCanceledException();
                        int n=source.Read(buf,0,(int)Math.Min(left,buf.Length));
                        if(n==0)throw new EndOfStreamException();
                        sha.TransformBlock(buf,0,n,buf,0);
                        dst.Write(buf,0,n);
                        done+=n; left-=n;
                        int p=(int)(done*99/total);
                        if(worker!=null && p!=last){ worker.ReportProgress(p,e.Name); last=p; }
                    }
                    sha.TransformFinalBlock(new byte[0],0,0);
                    if(BitConverter.ToString(sha.Hash).Replace("-","")!=e.Hash)
                        throw new InvalidDataException("Verification failed for "+e.Name+". Please obtain a fresh copy of the installer.");
                }
            }
        }
    }
    static void EnsurePath(string root,string relative){
        SafeDirectory(root);
        string path=root;
        foreach(string part in Path.GetDirectoryName(relative).Split('\\')){
            if(part.Length==0)continue;
            path=Path.Combine(path,part);
            SafeDirectory(path);
            Directory.CreateDirectory(path);
        }
    }
    const string Model="Qwen3-4B-Instruct-2507-Q4_K_M.gguf";
    const long ModelBytes=2497281120L;
    const string ModelHash="3605803B982CB64AEAD44F6C1B2AE36E3ACDB41D8E46C8A94C6533BC4C67E597";
    static bool PrepareModel(string fresh,BackgroundWorker worker){
        if(File.Exists(Path.Combine(fresh,Model)))return false;
        string installed=Path.Combine(Home,Model);
        if(File.Exists(installed) && new FileInfo(installed).Length==ModelBytes){
            using(var sha=SHA256.Create())using(var src=File.OpenRead(installed))
                if(BitConverter.ToString(sha.ComputeHash(src)).Replace("-","")==ModelHash)return false;
        }
        if(new DriveInfo(Path.GetPathRoot(fresh)).AvailableFreeSpace<ModelBytes+33554432)throw new IOException("Please free 2.7 GB for the local model.");
        var req=(System.Net.HttpWebRequest)System.Net.WebRequest.Create("https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/a06e946bb6b655725eafa393f4a9745d460374c9/"+Model);
        req.Timeout=60000;req.ReadWriteTimeout=60000;
        using(var response=req.GetResponse())
        using(var src=response.GetResponseStream())
        using(var dst=new FileStream(Path.Combine(fresh,Model),FileMode.CreateNew,FileAccess.Write))
        using(var sha=SHA256.Create()){
            if(response.ResponseUri.Scheme!="https")throw new InvalidDataException("Insecure model download.");
            var buffer=new byte[1048576];int count,prev=-1;long total=0;
            while((count=src.Read(buffer,0,buffer.Length))>0){
                if(worker!=null && worker.CancellationPending)throw new OperationCanceledException();
                total+=count;
                if(total>ModelBytes)throw new InvalidDataException("Unexpected model size.");
                sha.TransformBlock(buffer,0,count,buffer,0);
                dst.Write(buffer,0,count);
                int pct=(int)(total*99/ModelBytes);
                if(worker!=null && prev!=pct){worker.ReportProgress(pct,"Downloading Qwen from Hugging Face");prev=pct;}
            }
            sha.TransformFinalBlock(new byte[0],0,0);
            if(total!=ModelBytes || BitConverter.ToString(sha.Hash).Replace("-","")!=ModelHash)
                throw new InvalidDataException("Qwen download failed verification. Please retry.");
        }
        return true;
    }
    static int Update(int pid){
        string app=Path.Combine(Home,"EHKOAI.exe");
        if(!File.Exists(app))return 3;
        try{
            try{
                using(var previous=System.Diagnostics.Process.GetProcessById(pid)){
                    if(!String.Equals(previous.MainModule.FileName,app,StringComparison.OrdinalIgnoreCase))return 5;
                    if(!previous.WaitForExit(20000))throw new IOException("Please close EHKOAI before retrying.");
                }
            }catch(ArgumentException){}catch(InvalidOperationException){}
            for(int i=0;i<80;i++){
                try{using(var f=File.Open(app,FileMode.Open,FileAccess.ReadWrite,FileShare.None)){}break;}
                catch(IOException){Thread.Sleep(200);}
            }
            Install(null);
        }catch(Exception error){
            MessageBox.Show("The update could not finish.\r\n"+error.Message,"EHKOAI update");
            return 4;
        }finally{
            try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(app){WorkingDirectory=Home,UseShellExecute=false});}
            catch{MessageBox.Show("Please reopen EHKOAI from the Start menu.","EHKOAI");}
        }
        return 0;
    }
    internal static void Install(BackgroundWorker worker) {
        string parent=Path.GetDirectoryName(Home);
        string work=Path.Combine(parent,".EHKOAI-stage-"+Guid.NewGuid().ToString("N"));
        string fresh=Path.Combine(work,"files"),backup=Path.Combine(work,"backup");
        bool keep=false;
        List<string> updated=new List<string>();
        try {
            Extract(fresh,worker);
            var payload=new List<Entry>(Files);
            if(PrepareModel(fresh,worker))payload.Add(new Entry(Model,ModelBytes,ModelHash));
            if(worker!=null && worker.CancellationPending)throw new OperationCanceledException();
            if(worker!=null)worker.ReportProgress(100,"Finishing installation");
            if(!Directory.Exists(Home)){ Directory.Move(fresh,Home); return; }
            SafeDirectory(Home);
            try {
                foreach(Entry e in payload){
                    EnsurePath(Home,e.Name);
                    string target=Path.Combine(Home,e.Name),temp=Path.Combine(fresh,e.Name),old=Path.Combine(backup,e.Name);
                    if(File.Exists(target)){
                        if((File.GetAttributes(target)&FileAttributes.ReparsePoint)!=0)throw new IOException("The target file is redirected. "+e.Name);
                        if(new FileInfo(target).Length==e.Size){
                            using(var sha=SHA256.Create())using(var existing=File.OpenRead(target))
                                if(BitConverter.ToString(sha.ComputeHash(existing)).Replace("-","")==e.Hash)continue;
                        }
                        Directory.CreateDirectory(Path.GetDirectoryName(old));
                        File.Replace(temp,target,old);
                    } else File.Move(temp,target);
                    updated.Add(e.Name);
                }
            } catch(Exception error) {
                for(int i=updated.Count-1;i>=0;i--){
                    string target=Path.Combine(Home,updated[i]),old=Path.Combine(backup,updated[i]);
                    try { if(File.Exists(old))File.Replace(old,target,null); else File.Delete(target); } catch {keep=true;}
                }
                if(keep)throw new IOException("Could not finish updating. Previous files retained in "+backup+"\r\n"+error.Message);
                throw new IOException("Close any running copy of EHKOAI and try again.\r\n"+error.Message);
            }
        } finally {
            if(!keep && Directory.Exists(work))try{Directory.Delete(work,true);}catch{}
        }
    }
    internal static string ShortcutPath(Environment.SpecialFolder folder) {
        return Path.Combine(Environment.GetFolderPath(folder),"EHKOAI.lnk");
    }
    internal static bool HasCppRuntime() {
        foreach (string dll in new[]{"MSVCP140.dll","VCRUNTIME140.dll","VCRUNTIME140_1.dll"}) {
            string path=Path.Combine(Environment.SystemDirectory,dll);
            if(!File.Exists(path)) return false;
            var version=System.Diagnostics.FileVersionInfo.GetVersionInfo(path);
            if(version.FileMajorPart < 14 || (version.FileMajorPart==14 && version.FileMinorPart < 44))return false;
        }
        return true;
    }
    internal static string Shortcut(Environment.SpecialFolder folder, bool startup) {
        string link=ShortcutPath(folder);
        if(File.Exists(link))return "Existing shortcut kept at "+link;
        object shell=null,shortcut=null;
        try{
            if(!Directory.Exists(Path.GetDirectoryName(link)))throw new IOException();
            Type t=Type.GetTypeFromProgID("WScript.Shell",true);
            shell=Activator.CreateInstance(t);
            shortcut=t.InvokeMember("CreateShortcut",BindingFlags.InvokeMethod,null,shell,new object[]{link});
            Type s=shortcut.GetType();
            s.InvokeMember("TargetPath",BindingFlags.SetProperty,null,shortcut,new object[]{Path.Combine(Home,"EHKOAI.exe")});
            s.InvokeMember("WorkingDirectory",BindingFlags.SetProperty,null,shortcut,new object[]{Home});
            if(startup)s.InvokeMember("Arguments",BindingFlags.SetProperty,null,shortcut,new object[]{"--background"});
            s.InvokeMember("Save",BindingFlags.InvokeMethod,null,shortcut,null);
            if(!File.Exists(link))throw new IOException();
            return "";
        } catch {return "Could not create "+link;}
        finally{if(shortcut!=null)Marshal.FinalReleaseComObject(shortcut);if(shell!=null)Marshal.FinalReleaseComObject(shell);}
    }
}
internal sealed class InstallerForm:Form {
    BackgroundWorker job=new BackgroundWorker();
    CheckBox desktop=new CheckBox(),menu=new CheckBox(),startup=new CheckBox(),launch=new CheckBox();
    Label status=new Label();
    ProgressBar progress=new ProgressBar();
    Button install=new Button(),cancel=new Button();
    bool finished=false;
    void OfferRuntime() {
        const string url="https://aka.ms/vs/17/release/vc_redist.x64.exe";
        // Pinned to the verified Microsoft Corporation Authenticode-signed 14.44.35211.0 package.
        const string expected="CC0FF0EB1DC3F5188AE6300FAEF32BF5BEEBA4BDD6E8E445A9184072096B713B";
        if(Setup.HasCppRuntime())return;
        if(MessageBox.Show(this,"Local AI needs Microsoft Visual C++ x64. Download and open Microsoft's installer? It may ask for administrator approval. Choose No to use the built-in phrases offline.","Optional local AI prerequisite",MessageBoxButtons.YesNo,MessageBoxIcon.Information,MessageBoxDefaultButton.Button2)!=DialogResult.Yes)return;
        string temp=Path.Combine(Path.GetTempPath(),"EHKOAI-"+Guid.NewGuid().ToString("N"));
        string file=Path.Combine(temp,"vc_redist.x64.exe");
        try {
            Cursor=Cursors.WaitCursor;
            status.Text="Downloading and verifying Microsoft Visual C++ x64...";
            status.Refresh();
            Directory.CreateDirectory(temp);
            System.Net.ServicePointManager.SecurityProtocol=System.Net.SecurityProtocolType.Tls12;
            var request=(System.Net.HttpWebRequest)System.Net.WebRequest.Create(url);
            request.Timeout=25000;request.ReadWriteTimeout=25000;
            using(var response=request.GetResponse())
            using(var input=response.GetResponseStream())
            using(var output=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                if(response.ResponseUri.Scheme!="https")throw new InvalidDataException();
                byte[] buffer=new byte[65536];
                int n;
                while((n=input.Read(buffer,0,buffer.Length))>0){
                    if(output.Length+n>64L*1024*1024)throw new InvalidDataException();
                    output.Write(buffer,0,n);
                }
            }
            using(var hash=SHA256.Create())
            using(var data=File.OpenRead(file)){
                if(BitConverter.ToString(hash.ComputeHash(data)).Replace("-","")!=expected)throw new InvalidDataException();
                status.Text="Follow the instructions in Microsoft's installer to enable local AI.";
                status.Refresh();
                var info=new System.Diagnostics.ProcessStartInfo(file,"/install /norestart");
                info.WorkingDirectory=temp;info.UseShellExecute=true;
                using(var p=System.Diagnostics.Process.Start(info)){p.WaitForExit();}
            }
            if(!Setup.HasCppRuntime())MessageBox.Show(this,"Built-in phrases remain available. To enable local AI later, install the Visual C++ x64 runtime from Microsoft.","EHKOAI");
        } catch {
            if(MessageBox.Show(this,"Setup could not download, verify or open the expected Microsoft package. Open Microsoft's official download page in your browser instead? You can still use the built-in library offline.","Optional local AI prerequisite",MessageBoxButtons.YesNo)==DialogResult.Yes){
                try{System.Diagnostics.Process.Start("https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist");}catch{MessageBox.Show(this,url,"Microsoft Visual C++ x64 download");}
            }
        } finally {
            Cursor=Cursors.Default;
            try{File.Delete(file);Directory.Delete(temp);}catch{}
        }
    }
    void TextLine(string text,int y,int height,float size,FontStyle style,Color color){
        Label l=new Label(){Text=text,ForeColor=color,Font=new Font("Segoe UI",size,style)};
        l.SetBounds(28,y,540,height);Controls.Add(l);
    }
    void Option(CheckBox box,string text,int y,bool on){
        box.Text=text; box.Checked=on; box.SetBounds(32,y,540,29);Controls.Add(box);
    }
    internal InstallerForm(){
        Text="EHKOAI Setup"; StartPosition=FormStartPosition.CenterScreen;
        Font=new Font("Segoe UI",10); FormBorderStyle=FormBorderStyle.FixedDialog; MaximizeBox=false;
        AutoScaleDimensions=new SizeF(96,96); AutoScaleMode=AutoScaleMode.Dpi;
        ClientSize=new Size(600,620); BackColor=Color.White;
        Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        TextLine("EHKOAI",22,48,23,FontStyle.Bold,Color.FromArgb(73,58,174));
        TextLine("Install the Discord activity app and local AI model for your Windows account. Allow 2.7 GB. Missing model files download from Hugging Face.",82,60,10.5f,FontStyle.Regular,Color.FromArgb(45,49,63));
        TextLine("To share activity, keep Discord desktop running and signed in. You can install it later. No developer app or ID is needed.",138,50,10,FontStyle.Regular,Color.FromArgb(40,44,56));
        const string discordUrl="https://discord.com/download";
        var discord=new LinkLabel(){Text="Get Discord",AutoSize=true,LinkColor=Color.FromArgb(73,58,174)};
        discord.Location=new Point(28,189);
        discord.LinkClicked+=delegate{
            try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(discordUrl){UseShellExecute=true});}
            catch{MessageBox.Show(this,"Open this page in your browser to download Discord desktop.\r\n"+discordUrl,"Get Discord");}
        };
        Controls.Add(discord);
        TextLine("Install location",224,23,10,FontStyle.Bold,Color.FromArgb(40,44,56));
        TextBox path=new TextBox(){Text=Setup.Home,ReadOnly=true,TabStop=false};path.SetBounds(32,250,536,28);Controls.Add(path);
        Option(menu,"Add a Start menu shortcut",289,true);
        Option(desktop,"Add a desktop shortcut",320,true);
        Option(startup,"Start EHKOAI in the background when I sign in",351,false);
        Option(launch,"Open EHKOAI and start sharing Discord activity when I click Finish",382,true);
        if(File.Exists(Setup.ShortcutPath(Environment.SpecialFolder.Startup))){
            startup.Text="An existing EHKOAI sign-in shortcut will be kept.";startup.Enabled=false;
        }
        status.SetBounds(29,435,540,68);
        status.Text="Quit EHKOAI before updating. While running, it automatically sends a random session ID over HTTPS to manicformania.com every 90 seconds for the public count.";
        progress.SetBounds(32,504,536,12);
        install.Text=Directory.Exists(Setup.Home)?"Update":"Install";install.SetBounds(346,547,106,39);
        install.BackColor=Color.FromArgb(73,58,174);install.ForeColor=Color.White;install.FlatStyle=FlatStyle.Flat;
        cancel.Text="Cancel";cancel.SetBounds(463,547,105,39);
        Controls.AddRange(new Control[]{status,progress,install,cancel});
        CancelButton=cancel;ActiveControl=install;
        job.WorkerReportsProgress=true;job.WorkerSupportsCancellation=true;
        job.DoWork+=delegate(object s,DoWorkEventArgs e){try{Setup.Install(job);}catch(OperationCanceledException){e.Cancel=true;}};
        job.ProgressChanged+=delegate(object s,ProgressChangedEventArgs e){
            progress.Value=e.ProgressPercentage;
            status.Text=e.ProgressPercentage==100?"Finishing installation":"Verifying and installing files  "+e.ProgressPercentage+"%\r\n"+e.UserState;
            if(e.ProgressPercentage==100)cancel.Enabled=false;
        };
        install.Click+=delegate{
            if(finished){
                if(launch.Checked){
                    try{
                        var info=new System.Diagnostics.ProcessStartInfo(Path.Combine(Setup.Home,"EHKOAI.exe"));
                        info.WorkingDirectory=Setup.Home;
                        info.UseShellExecute=false;
                        using(var p=System.Diagnostics.Process.Start(info)){}
                    }catch(Exception ex){
                        MessageBox.Show(this,"EHKOAI is installed. Open EHKOAI.exe from the install folder.\r\n"+ex.Message,"Could not open EHKOAI");
                    }
                }
                Close();return;
            }
            menu.Enabled=desktop.Enabled=startup.Enabled=install.Enabled=false;
            progress.Value=0;status.Text="Preparing files...";job.RunWorkerAsync();
        };
        FormClosing+=delegate(object s,FormClosingEventArgs e){if(job.IsBusy){e.Cancel=true;if(cancel.Enabled)job.CancelAsync();}};
        cancel.Click+=delegate{if(job.IsBusy){job.CancelAsync();cancel.Enabled=false;status.Text="Canceling...";}else Close();};
        job.RunWorkerCompleted+=delegate(object s,RunWorkerCompletedEventArgs e){
            if(e.Cancelled){Close();return;}
            if(e.Error!=null){
                status.Text="Installation did not finish.";progress.Value=0;
                MessageBox.Show(this,e.Error.Message,"EHKOAI Setup",MessageBoxButtons.OK,MessageBoxIcon.Warning);
                menu.Enabled=desktop.Enabled=install.Enabled=cancel.Enabled=true;
                startup.Enabled=!File.Exists(Setup.ShortcutPath(Environment.SpecialFolder.Startup));return;
            }
            List<string> notes=new List<string>();
            if(menu.Checked)notes.Add(Setup.Shortcut(Environment.SpecialFolder.Programs,false));
            if(desktop.Checked)notes.Add(Setup.Shortcut(Environment.SpecialFolder.DesktopDirectory,false));
            if(startup.Checked)notes.Add(Setup.Shortcut(Environment.SpecialFolder.Startup,true));
            notes.RemoveAll(String.IsNullOrEmpty);
            if(notes.Count>0)MessageBox.Show(this,String.Join("\r\n",notes.ToArray()),"Shortcut details");
            OfferRuntime();
            status.Text="EHKOAI is installed. Choose whether to open the dashboard above, then click Finish. Open Discord desktop to share activity.";
            progress.Value=100;install.Text="Finish";finished=true;install.Enabled=true;cancel.Visible=false;ActiveControl=install;
        };
    }
}




