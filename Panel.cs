using System;
using System.IO;
using System.Globalization;
using System.Threading;
using System.Diagnostics;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using System.Runtime.InteropServices;
using Screen=System.Windows.Forms.Screen;

[assembly:AssemblyTitle("EHKOAI")]
[assembly:System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]
[assembly:AssemblyVersion("2.6.0.0")]
[assembly:AssemblyProduct("EHKOAI")]
[assembly:AssemblyDescription("Local Discord activity controls")]

partial class PanelApp {
    static readonly string root=AppDomain.CurrentDomain.BaseDirectory;
    static readonly int[] seconds={15,30,60,120,300};
    static Mutex panelLock;
    static Window window;
    static EhkoSettings settings;
    static ComboBox displays,frequency,specificity,holiday,personality;
    static readonly string[] examples={"One more video. Allegedly.","One video away from buying an anvil.","\"Rusty power hammer\" - My neighbors vetoed it."};
    static void SetupSpecificity(){
        specificity=Find<ComboBox>("Specificity");
        foreach(string label in new[]{"Vague","Balanced","Spot on"})specificity.Items.Add(label);
        int current=1;
        try{if(desktop!=null)current=desktop.Specificity;}
        catch{problem="Could not read the phrase specificity setting.";}
        specificity.SelectedIndex=current;
        Label("Example","e.g. "+examples[current]);
        specificity.SelectionChanged+=(s,e)=>{
            int next=specificity.SelectedIndex;
            if(next<0||next==current)return;
            try{
                if(desktop!=null)desktop.Specificity=next;
                current=next;
                Label("Example","e.g. "+examples[current]);
                problem="";saved=DateTime.Now;
            }catch{
                specificity.SelectedIndex=current;
                problem="Could not save the phrase specificity setting.";
            }
            Refresh();
        };
    }
    static CheckBox ai,groq,games,titles,chromeCC,rolling,randomJokes;
    static Process groqSetup;
    static bool HasGroqKey(){return File.Exists(Path.Combine(Path.GetDirectoryName(EhkoSettings.FileName),"groq-free.dpapi"));}
    static void ChangeGroq(){
        if(editing)return;
        if(groq.IsChecked==true && !HasGroqKey()){
            groq.IsChecked=false;
            try{
                var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"));
                start.WorkingDirectory=root;
                start.Arguments="-NoProfile -NonInteractive -STA -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File \""+Path.Combine(root,"Groq-Setup.ps1")+"\"";
                start.UseShellExecute=false; start.CreateNoWindow=true;
                groqSetup=Process.Start(start);
            }catch{problem="Could not open Groq setup.";}
            Hints();return;
        }
        settings.Groq=groq.IsChecked==true;
        Save();
    }
    static Button pause,reset;
    static bool editing;
    static DateTime saved,opened;
    static string problem="",signature="";
    static string[] names;
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindow(string cls,string title);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr handle);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr handle,int mode);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h,int attr,ref int val,int size);
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    static T Find<T>(string id) where T:class {return (T)window.FindName(id);}
    static void Label(string id,string value){Find<TextBlock>(id).Text=value;}
    static Brush Ink(string code){return (Brush)new BrushConverter().ConvertFromString(code);}
    static void LaunchWorker(){
        if(EhkoBridge.Running())return;
        string script=Path.Combine(root,"DiscordPhrases.ps1");
        if(!File.Exists(script))throw new FileNotFoundException("Keep EHKOAI.exe next to DiscordPhrases.ps1.");
        var ps=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"));
        ps.WorkingDirectory=root;
        ps.Arguments="-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File \""+script+"\" -AppId 1583305852129906790";
        ps.UseShellExecute=false;ps.CreateNoWindow=true;
        using(var p=Process.Start(ps)){}
        opened=DateTime.Now;
    }
    static void UpdateDisplays(){
        Screen[] all=Screen.AllScreens;
        Array.Sort(all,(a,b)=>String.Compare(a.DeviceName,b.DeviceName,StringComparison.OrdinalIgnoreCase));
        string next=settings.Display;
        foreach(var s in all)next+=s.DeviceName+s.Bounds+s.Primary;
        if(next==signature||displays.IsDropDownOpen)return;
        bool was=editing;editing=true;
        signature=next;
        var items=new System.Collections.Generic.List<string>{"primary","all"};
        displays.Items.Clear();
        displays.Items.Add("Windows primary display");
        displays.Items.Add("All displays · focused window");
        foreach(var s in all){
            string num=s.DeviceName.Replace(@"\\.\DISPLAY","");
            displays.Items.Add("Display "+num+"   ·   "+s.Bounds.Width+" × "+s.Bounds.Height+(s.Primary?"   ·   Primary":""));
            items.Add(s.DeviceName);
        }
        if(!items.Contains(settings.Display)){
            displays.Items.Add("Selected display · disconnected");
            items.Add(settings.Display);
        }
        names=items.ToArray();
        displays.SelectedIndex=items.IndexOf(settings.Display);
        editing=was;
    }
    static StackPanel priorityList;
    static readonly TextBlock[] sourceLabels=new TextBlock[EhkoSettings.DefaultPriority.Length];
    static int dragging=-1, target=-1;
    static string MoveSource(string order,int from,int to){
        return order.Remove(from,1).Insert(to,order[from].ToString());
    }
    static void DrawPriority(){
        var order=dragging<0?settings.Priority:MoveSource(settings.Priority,dragging,target);
        for(int i=0;i<sourceLabels.Length;i++){
            string label=order[i]=='G'?"Games":order[i]=='K'?"Kick":order[i]=='T'?"Twitch":order[i]=='Y'?"YouTube":"Random jokes";
            if(order[i]=='R'){
                var line=(DockPanel)sourceLabels[i].Parent;
                if(randomJokes.Parent!=line){
                    if(randomJokes.Parent!=null)((DockPanel)randomJokes.Parent).Children.Remove(randomJokes);
                    line.Children.Insert(1,randomJokes);
                }
            }
            sourceLabels[i].Text=label;
            var row=(Border)priorityList.Children[i];
            System.Windows.Automation.AutomationProperties.SetName(row,label+", priority "+(i+1));
            row.Background=Ink(i==target?"#205059":"#1B2A3E");
            row.BorderBrush=Ink(i==target||row.IsKeyboardFocused?"#52E2CF":"#2A3B51");
        }
    }
    static void FinishDrag(bool commit){
        if(dragging<0)return;
        int from=dragging,to=target;
        dragging=target=-1;
        priorityList.ReleaseMouseCapture();
        if(commit && from!=to){
            settings.Priority=MoveSource(settings.Priority,from,to);
            Save();
            priorityList.Children[to].Focus();
        }
        DrawPriority();
    }
    static void SetupPriority(){
        priorityList=Find<StackPanel>("PriorityList");
        randomJokes=new CheckBox{Margin=new Thickness(0,0,15,0),ToolTip="When enabled, jokes take priority over all rows below this one."};
        DockPanel.SetDock(randomJokes,Dock.Right);
        System.Windows.Automation.AutomationProperties.SetName(randomJokes,"Enable random jokes");
        for(int i=0;i<sourceLabels.Length;i++){
            int index=i;
            var row=new Border{Height=41,Margin=new Thickness(0,2,0,2),CornerRadius=new CornerRadius(7),BorderThickness=new Thickness(1),
                Focusable=true,Cursor=System.Windows.Input.Cursors.SizeNS,ToolTip="Drag up or down, or focus and use the arrow keys."};
            var line=new DockPanel{Margin=new Thickness(13,0,13,0)};
            var handle=new TextBlock{Text="⠿",FontFamily=new FontFamily("Segoe UI Symbol"),FontSize=20,Foreground=Ink("#9AB4CC")};
            DockPanel.SetDock(handle,Dock.Right);
            line.Children.Add(handle);
            line.Children.Add(new TextBlock{Text=(i+1).ToString("00"),Foreground=Ink("#72EFDD"),Width=38,FontSize=13});
            sourceLabels[i]=new TextBlock{FontSize=15,FontWeight=FontWeights.SemiBold};
            line.Children.Add(sourceLabels[i]);row.Child=line;
            priorityList.Children.Add(row);
            row.MouseLeftButtonDown+=(s,e)=>{
                if(randomJokes.IsMouseOver)return;
                row.Focus();
                if(priorityList.CaptureMouse()){dragging=target=index;DrawPriority();e.Handled=true;}
            };
            row.IsKeyboardFocusedChanged+=(s,e)=>DrawPriority();
            row.KeyDown+=(s,e)=>{
                if(e.Key==System.Windows.Input.Key.Escape){FinishDrag(false);return;}
                if(dragging>=0)return;
                int delta=e.Key==System.Windows.Input.Key.Up?-1:e.Key==System.Windows.Input.Key.Down?1:0;
                if(delta==0)return;
                e.Handled=true;
                if(index+delta<0||index+delta>=sourceLabels.Length)return;
                dragging=index;target=index+delta;FinishDrag(true);
            };
        }
        priorityList.MouseMove+=(s,e)=>{
            if(dragging<0)return;
            int next=Math.Max(0,Math.Min(sourceLabels.Length-1,(int)(sourceLabels.Length*e.GetPosition(priorityList).Y/priorityList.ActualHeight)));
            if(next!=target){target=next;DrawPriority();}
        };
        priorityList.MouseLeftButtonUp+=(s,e)=>FinishDrag(true);
        priorityList.LostMouseCapture+=(s,e)=>FinishDrag(false);
        var button=Find<Button>("SettingsButton");
        button.Click+=(s,e)=>{
            var home=Find<StackPanel>("HomeView");
            bool open=home.Visibility==Visibility.Visible;
            home.Visibility=open?Visibility.Collapsed:Visibility.Visible;
            Find<StackPanel>("SettingsView").Visibility=open?Visibility.Visible:Visibility.Collapsed;
            button.Content=open?"Back to dashboard":"Settings";
        };
    }
    static void SyncControls(){
        DrawPriority();
        editing=true;
        UpdateDisplays();
        personality.SelectedItem=EhkoStyle.Find(settings.Personality);
        holiday.SelectedItem=Array.Find(EhkoHoliday.Choices,h=>h.Id==settings.Holiday);
        frequency.SelectedIndex=Array.IndexOf(seconds,settings.Interval);
        ai.IsChecked=settings.AI; games.IsChecked=settings.GamePause; titles.IsChecked=settings.Titles;chromeCC.IsChecked=settings.ChromeCC;rolling.IsChecked=settings.Rolling;randomJokes.IsChecked=settings.RandomJokes;
        editing=false;
        Hints();
    }
    static void Hints(){
        pause.Content=settings.Paused?"Resume updates":"Pause updates";
        pause.ToolTip=settings.Paused?"Continue posting on the selected display.":"Freeze the current activity until you resume.";
        games.IsEnabled=settings.AI;
        var style=EhkoStyle.Find(settings.Personality);
        personality.ToolTip=style.Instruction==""?"Let the AI vary its style.":style.Instruction;
        bool keyed=HasGroqKey();
        groq.IsEnabled=settings.AI && groqSetup==null;
        groq.IsChecked=settings.Groq && keyed;
        Label("GroqHint",!settings.AI?"Enable AI generation to use Groq.":groqSetup!=null?"Waiting for Groq setup…":!keyed?"Turn on to connect a Groq Free key.":settings.Groq?"Use Groq first and local Qwen at the free limit.":"Local Qwen only. Your Groq key stays saved.");
        Label("DisplayHint",settings.Display=="all"?"Fullscreen games and streams on any display.":"Fullscreen games and streams on this display.");
    }
    static void Save(){
        if(editing||displays.SelectedIndex<0||frequency.SelectedIndex<0||holiday.SelectedIndex<0||personality.SelectedIndex<0)return;
        settings.Personality=((EhkoStyle)personality.SelectedItem).Id;
        settings.Holiday=((EhkoHoliday)holiday.SelectedItem).Id;
        settings.Display=names[displays.SelectedIndex];settings.Interval=seconds[frequency.SelectedIndex];
        settings.AI=ai.IsChecked==true;settings.GamePause=games.IsChecked==true;settings.Titles=titles.IsChecked==true;settings.ChromeCC=chromeCC.IsChecked==true;settings.Rolling=rolling.IsChecked==true;settings.RandomJokes=randomJokes.IsChecked==true;
        try{settings.Save();saved=DateTime.Now;problem="";}
        catch{problem="Could not save. Check folder access.";try{settings=EhkoSettings.Load();SyncControls();}catch{}}
        Hints();Refresh();
    }
    static void BootPanel(){
        using(Stream resource=Assembly.GetExecutingAssembly().GetManifestResourceStream("Panel.xaml")){
            window=(Window)XamlReader.Load(resource);
        }
        var icon=new BitmapImage();
        icon.BeginInit();icon.CacheOption=BitmapCacheOption.OnLoad;icon.DecodePixelWidth=128;
        icon.UriSource=new Uri(Path.Combine(root,"EHKOAI.png"));icon.EndInit();icon.Freeze();
        Find<Image>("Logo").Source=icon;window.Icon=icon;
        var canvas=Find<Canvas>("Wave");
        int[] heights={7,16,28,15,35,55,25,12,38,73,92,58,33,66,40,21,44,62,33,19,37,14,7};
        for(int i=0;i<heights.Length;i++){
            var bar=new System.Windows.Shapes.Rectangle{Width=4,Height=heights[i],RadiusX=2,RadiusY=2,Fill=new SolidColorBrush(Color.FromRgb((byte)(74+i*4),(byte)(234-i*5),246))};
            bar.Opacity=0.92;
            Canvas.SetLeft(bar,6+i*7.3);Canvas.SetTop(bar,47-heights[i]/2.0);canvas.Children.Add(bar);
        }
        personality=Find<ComboBox>("Personality");personality.ItemsSource=EhkoStyle.Choices;
        holiday=Find<ComboBox>("Holiday");holiday.ItemsSource=EhkoHoliday.Choices;
        displays=Find<ComboBox>("Display");frequency=Find<ComboBox>("Frequency");
        groq=Find<CheckBox>("Groq");ai=Find<CheckBox>("AI");games=Find<CheckBox>("Games");titles=Find<CheckBox>("Titles");chromeCC=Find<CheckBox>("ChromeCC");rolling=Find<CheckBox>("Rolling");
        pause=Find<Button>("Pause");reset=Find<Button>("Reset");
        foreach(var sec in seconds)frequency.Items.Add(sec<60?sec+" seconds":sec==60?"1 minute":sec/60+" minutes");
        try{settings=EhkoSettings.Load();}catch{settings=new EhkoSettings{Paused=true};problem="Invalid settings. Restore defaults to repair.";}
        SetupPriority();
        SyncControls();
        SetupSpecificity();
        Find<Button>("Update").Click+=UpdateApp;
        Find<Button>("ChatRecap").Click+=(s,e)=>OpenRecap();
        window.IsVisibleChanged+=(s,e)=>{if(!window.IsVisible && recap!=null)recap.Hide();};
        var website=(System.Windows.Documents.Hyperlink)window.FindName("Website");
        website.Click+=(s,e)=>{
            try{Process.Start(new ProcessStartInfo("https://manicformania.com/"){UseShellExecute=true});}
            catch{MessageBox.Show(window,"Visit https://manicformania.com/ in your browser.","EHKOAI website");}
        };
        Find<Button>("GetDiscord").Click+=(s,e)=>{
            try{Process.Start(new ProcessStartInfo("https://discord.com/download"){UseShellExecute=true});}
            catch{MessageBox.Show(window,"Open https://discord.com/download in your browser to get Discord desktop.","Get Discord");}
        };
        displays.SelectionChanged+=(a,b)=>Save();
        personality.SelectionChanged+=(a,b)=>Save();
        holiday.SelectionChanged+=(a,b)=>Save();
        frequency.SelectionChanged+=(a,b)=>Save();
        groq.Click+=(a,b)=>ChangeGroq();
        foreach(var cb in new[]{ai,games,titles,chromeCC,rolling,randomJokes})cb.Click+=(a,b)=>Save();
        pause.Click+=(a,b)=>{
            if(!EhkoBridge.Running()&&(DateTime.Now-opened).TotalSeconds>9){try{LaunchWorker();problem="";}catch{problem="Could not start the rotator.";}Refresh();return;}
            settings.Paused=!settings.Paused;Save();
        };
        reset.Click+=(a,b)=>{settings=new EhkoSettings{Groq=settings.Groq,Paused=settings.Paused && problem==""};SyncControls();Save();specificity.SelectedIndex=1;};
        var viewport=Find<Grid>("DashboardViewport");
        var body=Find<StackPanel>("DashboardBody");
        viewport.SizeChanged+=(s,e)=>{
            if(e.WidthChanged && e.NewSize.Width>0)
                body.Width=Math.Max(864,Math.Floor(e.NewSize.Width))-body.Margin.Left-body.Margin.Right;
        };
        window.SourceInitialized+=(a,b)=>{
            int dark=1;
            var handle=new System.Windows.Interop.WindowInteropHelper(window).Handle;
            DwmSetWindowAttribute(handle,20,ref dark,4);
            System.Windows.Interop.HwndSource.FromHwnd(handle).AddHook(WatchMonitor);
        };
        window.Loaded+=(s,e)=>QueueFit();
        window.IsVisibleChanged+=(s,e)=>QueueFit();
        window.StateChanged+=(s,e)=>QueueFit();
        window.SizeChanged+=(s,e)=>QueueFit();
        body.SizeChanged+=(s,e)=>QueueFit();
        window.MaxHeight=SystemParameters.WorkArea.Height;
        window.Width=Math.Min(window.Width,SystemParameters.WorkArea.Width);
    }
    [StructLayout(LayoutKind.Sequential)]
    struct FrameBounds {public int Left,Top,Right,Bottom;}
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hwnd,out FrameBounds frame);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hwnd,IntPtr after,int x,int y,int width,int height,uint flags);
    static bool sizing,fitPending;
    static IntPtr WatchMonitor(IntPtr hwnd,int message,IntPtr w,IntPtr l,ref bool handled){
        if(message==0x231)sizing=true; // WM_ENTERSIZEMOVE
        if(message==0x232)sizing=false;
        if(message==0x232 || message==0x02E0 || message==0x007E || message==0x001A)QueueFit();
        return IntPtr.Zero;
    }
    static void QueueFit(){
        if(fitPending || sizing || !window.IsVisible)return;
        fitPending=true;
        window.Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(delegate{
            fitPending=false;
            if(sizing || !window.IsVisible || window.WindowState!=WindowState.Normal)return;
            var source=PresentationSource.FromVisual(window);
            if(source==null || source.CompositionTarget==null)return;
            var handle=new System.Windows.Interop.WindowInteropHelper(window).Handle;
            var work=Screen.FromHandle(handle).WorkingArea;
            var dpi=source.CompositionTarget.TransformToDevice;
            double width=Math.Floor(work.Width/dpi.M11),height=Math.Floor(work.Height/dpi.M22);
            window.MinWidth=Math.Min(720,width);
            window.MinHeight=Math.Min(530,height);
            window.MaxHeight=height;
            if(window.Width>width)window.Width=width;
            // WPF switches to manual sizing after an edge drag or Windows snap.
            if(window.SizeToContent!=SizeToContent.Height)window.SizeToContent=SizeToContent.Height;
            FrameBounds frame;
            if(!GetWindowRect(handle,out frame))return;
            int x=Math.Max(work.Left,Math.Min(frame.Left,work.Right-(frame.Right-frame.Left)));
            int y=Math.Max(work.Top,Math.Min(frame.Top,work.Bottom-(frame.Bottom-frame.Top)));
            if(x!=frame.Left || y!=frame.Top)SetWindowPos(handle,IntPtr.Zero,x,y,0,0,0x0015);
        }));
    }
    static void Refresh(){
        UpdateBadges();
        UpdateDisplays();
        Draw(EhkoBridge.Read());
    }
    static void Draw(string[] info){
        bool online=info!=null;
        var theme=EhkoHoliday.Resolve(settings.Holiday,DateTime.Today);
        Label("HolidayHint",theme==null?"No holiday theme.":settings.Holiday=="auto"?"Current theme · "+theme.Label:"Keep this theme until changed.");
        Label("ChromeHint",!settings.ChromeCC?"Only caption source for Kick, Twitch and YouTube.":!settings.Titles||!settings.AI?"Requires public page titles and AI generation.":specificity.SelectedIndex==0?"Choose Balanced or Spot on to use captions.":settings.Paused?"Paused":online&&info.Length>21&&info[21]!=""?"Chrome topic · "+info[21]:online&&info.Length>25&&info[25]!=""?(info[25]=="Connected"?"Connected · Listening for topics":info[25]):"Waiting for Chrome Live Caption.");
        string note="Settings save automatically.";
        if(!online){
            bool waiting=(DateTime.Now-opened).TotalSeconds<9 || EhkoBridge.Running();
            Label("Status",waiting?"Connecting":"Stopped");
            Label("Phrase",waiting?"Waiting for the rotator…":"The rotator is offline.");
            Label("Origin","Activity will appear after Discord confirms an update.");
            Label("AIState","");foreach(var n in new[]{"Local","Cached"})Label(n,"—");
            Find<System.Windows.Shapes.Ellipse>("Dot").Fill=Ink("#E6BB73");
            if(!waiting)pause.Content="Start rotator";
        } else {
            Hints();
            var elapsed=DateTime.UtcNow-new DateTime(long.Parse(info[1]),DateTimeKind.Utc);
            string state=info[2];
            Label("Status",state);
            Find<System.Windows.Shapes.Ellipse>("Dot").Fill=Ink(state=="Connected"?"#56E5C5":state=="Panel in focus"?"#8FD6FF":"#E6BB73");
            Label("Local",info[4]);Label("Cached",info[6]);
            Label("AIState",state=="Waiting for online joke"?"Looking up a joke…":state=="Connected"&&(info[8]=="dadOnline"||info[8]=="jokeOnline")?"Online joke · "+(info.Length>26?info[26]:"Random"):"AI · "+info[3]);
            string uptime=(int)elapsed.TotalHours+"h "+elapsed.Minutes+"m";
            if(info[9].Length==0) {
                Label("Phrase",settings.Paused?"Updates are paused.":"Waiting for eligible activity…");
                Label("Origin","Focus an eligible app on the selected display.");
            }else{
                Label("Phrase",info[9]);
                Label("Origin",(info[8]=="dadOnline"?"Online joke · icanhazdadjoke.com":info[8]=="jokeOnline"?"Online joke · EHKOAI collection":info[8].StartsWith("recapAICC:kick.")?"Kick chat + captions + AI":info[8]=="kickCC"?"Kick captions + AI":info[8]=="kickAI"?"Kick + AI":info[8]=="youtubeCC"?"YouTube captions + AI":info[8]=="youtubeAI"?"YouTube + AI":info[8].StartsWith("recapAI:kick.")?"Kick recap + AI":info[8].StartsWith("recapAI:")?"Twitch recap + AI":"AI")+"   ·   "+new DateTime(long.Parse(info[7]),DateTimeKind.Utc).ToLocalTime().ToString("T")+"   ·   Session "+uptime+(info.Length>24&&info[23]!=""?"   ·   Sent part "+(int.Parse(info[23])+1)+"/"+info[24]:""));
            }
            if(state=="Panel in focus")note="Switch back to an app to continue updating.";
            if(state=="Waiting for display")note="Focus a window on the selected monitor to resume.";
            if(state=="Privacy hold")note="This window is excluded. Activity clears after 5 minutes without an eligible app.";
            if(state=="Waiting for Discord")note="Open Discord desktop and sign in. EHKOAI connects automatically.";
            if(state=="Paused")note="Updates are paused. Resume to detect activity.";
            if(info[10]!=settings.Code)note="Applying settings…";
            else if((DateTime.Now-saved).TotalSeconds<3)note="Settings saved and applied.";
        }
        Label("Footer",problem.Length>0?problem:note);
    }
#if PREVIEW
    static double CheckNativeFit(){
        window.UpdateLayout();
        window.Dispatcher.Invoke(DispatcherPriority.ApplicationIdle,new Action(delegate{}));
        var handle=new System.Windows.Interop.WindowInteropHelper(window).Handle;
        var work=Screen.FromHandle(handle).WorkingArea;
        FrameBounds f;
        if(!GetWindowRect(handle,out f) || f.Left<work.Left-1 || f.Top<work.Top-1 || f.Bottom>work.Bottom+1 || f.Right>work.Right+1)
            throw new InvalidOperationException("Outside working area");
        var body=Find<StackPanel>("DashboardBody");
        var viewport=Find<Grid>("DashboardViewport");
        var bounds=body.TransformToAncestor(viewport).TransformBounds(new Rect(body.RenderSize));
        if(bounds.Bottom>viewport.ActualHeight+1 || bounds.Right>viewport.ActualWidth+1)throw new InvalidOperationException("Dashboard clipped");
        Console.WriteLine("Window height "+window.ActualHeight+" content "+bounds.Height);
        return window.ActualHeight;
    }
    static bool CheckFit(FrameworkElement ui,int width,int height){
        var body=Find<StackPanel>("DashboardBody");
        ui.Measure(new Size(width,height));ui.Arrange(new Rect(0,0,width,height));ui.UpdateLayout();
        var box=body.TransformToAncestor(ui).TransformBounds(new Rect(body.RenderSize));
        Console.WriteLine("Dashboard "+width+" x "+height+" bounds "+box);
        return box.Width>0 && box.Height>0 && box.Left>=-1 && box.Top>=-1 && box.Right<=width+1 && box.Bottom<=height+1;
    }
#endif
    [STAThread] public static int Main(string[] args){
        try{
            try{SetProcessDpiAwarenessContext(new IntPtr(-4));}catch{}
#if PREVIEW
            EhkoSettings.FileName=Path.Combine(Environment.CurrentDirectory,"work","preview-settings.ini");
            BootPanel();
            OpenRecap();
            Draw(new[]{"",DateTime.UtcNow.AddMinutes(-92).Ticks.ToString(),"Connected","Ready","184","112","6",DateTime.UtcNow.Ticks.ToString(),"local","One forge video away from pricing anvils.",settings.Code,"0","30"});
            ShowCurrentStream("sample_forge","Makers & Crafting",11,"86 messages · rolling 10 min. Chat is comparing steel grades. Chat is checking forge heat. Top mentions: steel (18, now), hammer (11, 12s ago).",false,"","12,482 viewers   ·   Live 3h 42m   ·   laughing   ·   84 msgs/min\nHype 82/100   ·   AI confidence Medium   ·   Title topic crafting\nRecent   10:32 Reaction wave  ·  10:24 Category change");
            var ui=(FrameworkElement)window.Content;
            Find<CheckBox>("Startup").IsChecked=true;Find<CheckBox>("CloseTray").IsChecked=true;
            Label("Footer","Settings save automatically.");
            foreach(int width in new[]{864,964,1084}){
                ui.Measure(new Size(width,Double.PositiveInfinity));
                Console.WriteLine("Natural height at "+width+": "+ui.DesiredSize.Height);
            }
            ui.Measure(new Size(964,Double.PositiveInfinity));
            int height=(int)Math.Ceiling(ui.DesiredSize.Height);
            ui.Arrange(new Rect(0,0,964,height));ui.UpdateLayout();
            var image=new RenderTargetBitmap(964,height,96,96,PixelFormats.Pbgra32);
            var dv=new DrawingVisual();using(var dc=dv.RenderOpen()){dc.DrawRectangle(window.Background,null,new Rect(0,0,964,height));}
            image.Render(dv);image.Render(ui);
            var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(image));
            using(var f=File.Create("work/preview.png"))png.Save(f);
            Label("Phrase",new string('W',128));
            ShowCurrentStream("sample_forge","Makers & Crafting",11,"12345 messages · rolling 10 min. Chat is checking the crafting recipe. Chat is comparing platform support. Top mentions: temperature (1500, 2m ago), automation (1200, 3m ago), strategy (1100, 5m ago), inventory (1000, 7m ago).",true,"Live captions · heat treatment\nLive chat · hammer · Forge talk.\nLast confirmed AI status · Captions: heat treatment  /  Chat: Forge talk.");
            ui.Measure(new Size(964,985));ui.Arrange(new Rect(0,0,964,ui.DesiredSize.Height));ui.UpdateLayout();
            if(!CheckFit(ui,964,985)||!CheckFit(ui,800,600)||!CheckFit(ui,720,480))return 2;
            ShowCurrentStream();
            ui.Measure(new Size(964,Double.PositiveInfinity));
            Console.WriteLine("No recap height "+ui.DesiredSize.Height);
            var nav=Find<Button>("SettingsButton");
            nav.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if(Find<StackPanel>("SettingsView").Visibility!=Visibility.Visible)return 3;
            ui.Measure(new Size(964,985));ui.Arrange(new Rect(0,0,964,ui.DesiredSize.Height));ui.UpdateLayout();
            if(!CheckFit(ui,964,985)||!CheckFit(ui,800,560))return 4;
            nav.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if(Find<StackPanel>("HomeView").Visibility!=Visibility.Visible)return 5;
            if(MoveSource("GKTYR",4,0)!="RGKTY"||MoveSource("RGKTY",0,4)!="GKTYR")return 6;
            dragging=4;target=0;DrawPriority();
            if(randomJokes.Parent!=sourceLabels[0].Parent)return 7;
            FinishDrag(false);
            window.ShowActivated=false;window.ShowInTaskbar=false;window.Opacity=0;
            Label("Phrase","Short activity");
            window.Show();
            double compact=CheckNativeFit();
            window.Top=SystemParameters.WorkArea.Bottom-compact;
            ShowCurrentStream("test","Example",0,new string('W',280));
            double expanded=CheckNativeFit();
            if(expanded<=compact && compact<window.MaxHeight-1)return 8;
            window.SizeToContent=SizeToContent.Manual;
            window.Height=530;
            if(CheckNativeFit()<expanded-1)return 9;
            ShowCurrentStream();
            CheckNativeFit();
            window.Hide();
            return 0;
#else
            try{
                string installed=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Programs","EHKOAI");
                string manifest=Path.Combine(installed,"ehkoai.youtube.json");
                if(String.Equals(Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location),installed,StringComparison.OrdinalIgnoreCase)
                    && File.Exists(manifest)&&File.Exists(Path.Combine(installed,"EHKOAI.YouTubeCC.exe"))){
                    using(var key=Microsoft.Win32.Registry.CurrentUser.CreateSubKey(@"Software\Google\Chrome\NativeMessagingHosts\com.ehkoai.youtube")){
                        if(!String.Equals(key.GetValue(null) as string,manifest,StringComparison.OrdinalIgnoreCase))key.SetValue("",manifest);
                    }
                }
            }catch{problem="YouTube extension connection unavailable.";}
            bool workerCheck=Array.IndexOf(args,"--hourly")>=0;
            if(workerCheck&&!EhkoBridge.Running())return 0;
            bool background=workerCheck||Array.IndexOf(args,"--background")>=0;
            desktop=new DesktopOptions(Environment.GetFolderPath(Environment.SpecialFolder.Startup),Path.GetDirectoryName(EhkoSettings.FileName),Assembly.GetExecutingAssembly().Location);
            closeToTray=desktop.Tray;
            bool first;panelLock=new Mutex(false,@"Local\EHKOAI_Control_Center",out first);
            if(!first){if(!background)RequestDashboard();return 0;}
            var app=new Application();BootPanel();
            if(!workerCheck)LaunchWorker();
            ScheduleUpdates(workerCheck);
            timer=new DispatcherTimer{Interval=TimeSpan.FromSeconds(1)};
            timer.Tick+=(a,b)=>{
                if(groqSetup!=null && groqSetup.HasExited){
                    groqSetup.Dispose();groqSetup=null;
                    if(HasGroqKey()){settings.Groq=true;Save();}
                    Hints();
                }
                Refresh();
            };
            SetupDesktop();
            if(!background)ShowDashboard();
            if(!workerCheck && (!background || closeToTray))OpenRecap(true);
            app.Dispatcher.BeginInvoke(new Action(async delegate {
                await CheckForUpdate(true);
                // Leave only the status worker running when the user opted out of the tray.
                if((workerCheck || (background && !closeToTray)) && !window.IsVisible && !exiting)app.Shutdown();
            }),DispatcherPriority.Background);
            app.Run();GC.KeepAlive(panelLock);return 0;
#endif
        }catch(Exception e){
#if PREVIEW
            Console.Error.WriteLine(e.ToString());
#else
            MessageBox.Show(e.GetBaseException().Message,"EHKOAI",MessageBoxButton.OK,MessageBoxImage.Warning);
#endif
            return 1;
        }
    }
}

