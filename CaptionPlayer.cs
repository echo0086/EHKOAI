using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

partial class PanelApp {
    static Window ccWindow;
    static string ccLogin="";
    static CaptionSignal signal;
    static void ClosePlayer(){if(ccWindow!=null)ccWindow.Close();}
    static void OpenPlayer(string login,Func<bool> canShare){
        if(ccWindow!=null && ccLogin==login){ccWindow.WindowState=WindowState.Normal;ccWindow.Activate();return;}
        ClosePlayer();
        var w=ccWindow=new Window{Title="EHKOAI  •  "+login+"  •  Twitch player",Width=960,Height=650,MinWidth=520,MinHeight=430,
            WindowStartupLocation=WindowStartupLocation.CenterScreen,Background=window.Background,Foreground=window.Foreground};
        ccLogin=login;
        var root=new DockPanel();w.Content=root;
        var bar=new StackPanel{Margin=new Thickness(16,10,16,10)};
        DockPanel.SetDock(bar,Dock.Bottom);root.Children.Add(bar);
        var note=new TextBlock{Text="Loading Twitch…",Foreground=Ink("#99E8D8"),TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,6,0,0)};
        bar.Children.Add(note);
        var browser=new WebView2();root.Children.Add(browser);
        var clock=Stopwatch.StartNew();
        long heartbeat=-10000;
        bool playing=false;
        var pulse=new DispatcherTimer{Interval=TimeSpan.FromSeconds(1)};
        Action clear=()=>{if(signal!=null)signal.Clear();};
        Action refresh=()=>{
            if(ccWindow!=w)return;
            if(w.WindowState==WindowState.Minimized){clear();return;}
            if(!playing||clock.ElapsedMilliseconds-heartbeat>5000){
                if(playing){playing=false;clear();note.Text="Player inactive · using normal detection.";}
                return;
            }
            if(!canShare()||!settings.Titles||settings.Paused){
                clear();note.Text="Status input off · enable recap sharing, public page titles and updates.";return;
            }
            if(signal==null){
                try{signal=new CaptionSignal();}
                catch{note.Text="Playback link unavailable · chat remains active.";return;}
            }
            signal.Set(login,new WindowInteropHelper(w).Handle,-1);
            note.Text="Chat and game only. For Live Caption, watch in Chrome.";
        };
        pulse.Tick+=(s,e)=>refresh();
        w.Closed+=(s,e)=>{
            pulse.Stop();clear();if(signal!=null)signal.Dispose();signal=null;ccWindow=null;ccLogin="";
            browser.Dispose();
        };
        w.Loaded+=async (s,e)=>{
            const string origin="https://ehkoai.example/player.html";
            try{
                var env=await CoreWebView2Environment.CreateAsync(null,Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"EHKOAI","PlayerProfile"));
                if(ccWindow!=w)return;
                await browser.EnsureCoreWebView2Async(env);
                if(ccWindow!=w)return;
                var web=browser.CoreWebView2;
                web.Settings.AreHostObjectsAllowed=false;web.Settings.AreDevToolsEnabled=false;
                string html;
                using(var reader=new StreamReader(typeof(PanelApp).Assembly.GetManifestResourceStream("Player.html")))html=reader.ReadToEnd().Replace("CHANNEL_ID",login);
                web.AddWebResourceRequestedFilter(origin,CoreWebView2WebResourceContext.Document);
                web.WebResourceRequested+=(a,b)=>{
                    if(b.Request.Uri==origin)b.Response=env.CreateWebResourceResponse(new MemoryStream(Encoding.UTF8.GetBytes(html)),200,"OK","Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store");
                };
                web.NavigationStarting+=(a,b)=>{if(b.Uri!=origin)b.Cancel=true;};
                web.NewWindowRequested+=(a,b)=>b.Handled=true;
                web.PermissionRequested+=(a,b)=>b.State=CoreWebView2PermissionState.Deny;
                web.DownloadStarting+=(a,b)=>b.Cancel=true;
                web.WebMessageReceived+=(a,b)=>{
                    if(ccWindow!=w||b.Source!=origin)return;
                    string msg;try{msg=b.TryGetWebMessageAsString();}catch{return;}
                    if(msg=="ready")note.Text="Press Play. For Live Caption, watch in Chrome.";
                    if(msg=="failed"){playing=false;clear();note.Text="Twitch could not load. Chat remains available.";}
                    if(msg=="stopped" && playing){playing=false;clear();note.Text="Playback stopped · using normal detection.";}
                    if(msg=="playing"||msg=="tick"){
                        heartbeat=clock.ElapsedMilliseconds;
                        if(!playing){playing=true;refresh();}
                    }
                };
                web.ProcessFailed+=(a,b)=>{if(ccWindow==w){playing=false;clear();note.Text="Player stopped. Close and reopen to try again.";}};
                pulse.Start();web.Navigate(origin);
            }catch{if(ccWindow==w)note.Text="Player unavailable. Check Microsoft Edge WebView2 Runtime. Chat still works.";}
        };
        w.Show();
    }
}
