using System;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using System.Runtime.InteropServices;
using System.Reflection;
using System.Threading;
using Forms=System.Windows.Forms;

internal sealed class DesktopOptions {
    readonly string startup,preferences,exe,specificityPath;
    internal DesktopOptions(string folder,string local,string executable){
        startup=Path.Combine(folder,"EHKOAI.lnk");
        preferences=Path.Combine(local,"close-to-tray.txt");
        specificityPath=Path.Combine(local,"specificity.txt");
        exe=Path.GetFullPath(executable);
    }
    internal int Specificity {
        get {
            if(!File.Exists(specificityPath))return 1;
            string value=File.ReadAllText(specificityPath).Trim();
            return value=="0"?0:value=="2"?2:1;
        }
        set {
            if(value<0 || value>2)throw new ArgumentOutOfRangeException("value");
            Directory.CreateDirectory(Path.GetDirectoryName(specificityPath));
            string tmp=specificityPath+".tmp";
            File.WriteAllText(tmp,value.ToString(System.Globalization.CultureInfo.InvariantCulture));
            if(File.Exists(specificityPath)) File.Replace(tmp,specificityPath,null);else File.Move(tmp,specificityPath);
        }
    }
    internal bool Tray {
        get {return !File.Exists(preferences)||File.ReadAllText(preferences).Trim()!="0";}
        set {
            Directory.CreateDirectory(Path.GetDirectoryName(preferences));
            string tmp=preferences+".tmp";
            File.WriteAllText(tmp,value?"1":"0");
            if(File.Exists(preferences)) File.Replace(tmp,preferences,null);else File.Move(tmp,preferences);
        }
    }
    static void Link(string path,Action<dynamic> action) {
        object shell=Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
        object link=null;
        try {
            link=((dynamic)shell).CreateShortcut(path);
            action(link);
        }finally{
            if(link!=null)Marshal.FinalReleaseComObject(link);
            Marshal.FinalReleaseComObject(shell);
        }
    }
    bool Matches(string path) {
        bool ours=false;
        Link(path,delegate(dynamic link){
            string target=link.TargetPath, args=link.Arguments;
            if(String.IsNullOrEmpty(target))return;
            target=Path.GetFullPath(target);
            if(String.Equals(target,exe,StringComparison.OrdinalIgnoreCase) && args.Trim()=="--background"){ours=true;return;}
            string ps=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
            string script=Path.Combine(Path.GetDirectoryName(exe),"DiscordPhrases.ps1");
            string legacy="-NoProfile -NonInteractive -WindowStyle Hidden -File \""+script+"\" -AppId 1583305852129906790";
            ours=String.Equals(target,ps,StringComparison.OrdinalIgnoreCase)&&String.Equals(args,legacy,StringComparison.OrdinalIgnoreCase);
        });
        return ours;
    }
    internal bool Enabled {
        get {
            if(!File.Exists(startup))return false;
            if(!Matches(startup))throw new IOException("Another shortcut already uses this name.");
            return true;
        }
        set {
            if(Enabled==value)return;
            if(!value){File.Delete(startup);return;}
            string temp=Path.Combine(Path.GetDirectoryName(preferences),"sign-in-"+Guid.NewGuid().ToString("N")+".lnk");
            Directory.CreateDirectory(Path.GetDirectoryName(temp));
            try {
                Link(temp,delegate(dynamic link){
                    link.TargetPath=exe;link.WorkingDirectory=Path.GetDirectoryName(exe);
                    link.Arguments="--background";link.Description="Start EHKOAI at Windows sign-in";link.Save();
                });
                if(!Matches(temp))throw new IOException("Could not verify the new shortcut.");
                File.Move(temp,startup);
            }finally{if(File.Exists(temp))File.Delete(temp);}
        }
    }
}

partial class PanelApp {
    static DesktopOptions desktop;
    static bool closeToTray,exiting;
    static CheckBox traySwitch,startSwitch;
    static Forms.NotifyIcon trayIcon;
    static Forms.ContextMenuStrip trayMenu;
    static System.Drawing.Icon appIcon;
    static DispatcherTimer timer;
    static EventWaitHandle restore;
    static RegisteredWaitHandle restoreWait;
    static readonly string restoreName=@"Local\EHKOAI_Show_"+System.Security.Principal.WindowsIdentity.GetCurrent().User.Value;
    static void RefreshStartup(){
        try {
            startSwitch.IsChecked=desktop.Enabled;
            startSwitch.IsEnabled=true;
            startSwitch.ToolTip="Runs in the background when you sign in to this Windows account.";
            Label("StartupHint","Start in the background at sign-in.");
        }catch{
            startSwitch.IsChecked=false;
            startSwitch.IsEnabled=false;
            startSwitch.ToolTip="Check EHKOAI.lnk in the Windows Startup folder. No changes were made.";
            Label("StartupHint","Check the existing startup shortcut.");
        }
    }
    static void ShowDashboard(){
        if(exiting)return;
        window.Show();
        if(window.WindowState==WindowState.Minimized)window.WindowState=WindowState.Normal;
        window.Activate();RefreshStartup();Refresh();timer.Start();
    }
    static void ToggleTray(bool enabled){
        if(enabled&&trayIcon==null){
            appIcon=System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
            trayMenu=new Forms.ContextMenuStrip();
            trayMenu.Items.Add("Open dashboard",null,(s,e)=>ShowDashboard());
            var freeze=trayMenu.Items.Add("Pause updates",null,(s,e)=>{settings.Paused=!settings.Paused;Save();});
            var useAI=(Forms.ToolStripMenuItem)trayMenu.Items.Add("Status updates",null,(s,e)=>{ai.IsChecked=!settings.AI;Save();});
            trayMenu.Opening+=(s,e)=>{freeze.Text=settings.Paused?"Resume updates":"Pause updates";useAI.Checked=settings.AI;};
            trayMenu.Items.Add(new Forms.ToolStripSeparator());
            trayMenu.Items.Add("Quit EHKOAI",null,(s,e)=>{
                if(!EhkoBridge.RequestStop()){ShowDashboard();problem="Could not reach the rotator. Try again.";return;}
                exiting=true;window.Close();Application.Current.Shutdown();
            });
            trayIcon=new Forms.NotifyIcon{Icon=appIcon,Text="EHKOAI · Discord activity",ContextMenuStrip=trayMenu};
            trayIcon.MouseClick+=(s,e)=>{if(e.Button==Forms.MouseButtons.Left)ShowDashboard();};
        }
        if(trayIcon!=null)trayIcon.Visible=enabled;
    }
    static void SetupDesktop(){
        traySwitch=Find<CheckBox>("CloseTray");startSwitch=Find<CheckBox>("Startup");
        traySwitch.IsChecked=closeToTray;
        RefreshStartup();
        traySwitch.Click+=(s,e)=>{
            try{
                bool next=traySwitch.IsChecked==true;
                ToggleTray(next);desktop.Tray=next;closeToTray=next;
                problem="";saved=DateTime.Now;
            }catch{traySwitch.IsChecked=closeToTray;ToggleTray(closeToTray);problem="Could not save the tray setting.";}
            Refresh();
        };
        startSwitch.Click+=(s,e)=>{
            try{desktop.Enabled=startSwitch.IsChecked==true;problem="";saved=DateTime.Now;}
            catch{problem="Could not update Windows startup. Check folder access.";}
            RefreshStartup();Refresh();
        };
        window.Activated+=(s,e)=>RefreshStartup();
        window.Closing+=(s,e)=>{
            if(!exiting&&closeToTray&&trayIcon!=null&&trayIcon.Visible){
                e.Cancel=true;timer.Stop();window.Hide();
            }
        };
        Application.Current.SessionEnding+=(s,e)=>exiting=true;
        Application.Current.Exit+=(s,e)=>{
            if(restoreWait!=null)restoreWait.Unregister(null);
            if(restore!=null)restore.Dispose();
            if(trayIcon!=null){trayIcon.Visible=false;trayIcon.Dispose();}
            if(trayMenu!=null)trayMenu.Dispose();
            if(appIcon!=null)appIcon.Dispose();
        };
        ToggleTray(closeToTray);
        restore=new EventWaitHandle(false,EventResetMode.AutoReset,restoreName);
        restoreWait=ThreadPool.RegisterWaitForSingleObject(restore,(s,timedOut)=>{
            if(!exiting)window.Dispatcher.BeginInvoke(new Action(ShowDashboard));
        },null,Timeout.Infinite,false);
    }
    static void RequestDashboard(){
        for(int i=0;i<30;i++){
            EventWaitHandle ev;
            if(EventWaitHandle.TryOpenExisting(restoreName,out ev)){using(ev)ev.Set();return;}
            Thread.Sleep(100);
        }
        IntPtr h=FindWindow(null,"EHKOAI  •  Activity control");
        if(h!=IntPtr.Zero){ShowWindow(h,9);SetForegroundWindow(h);}
    }
}
