using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Automation;

// Chrome's desktop Live Caption bubble, never web page text or system-wide captions.
public static class ChromeCaption {
    delegate bool Enumerate(IntPtr h,IntPtr parameter);
    [DllImport("user32.dll")] static extern bool EnumWindows(Enumerate callback,IntPtr param);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int size);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int size);
    static readonly object gate=new object();
    static bool busy;
    static int generation;
    static IntPtr window,bubble;
    static string key="",topic="";
    static long sampled,changed;
    // Only a change fingerprint and catalog scores survive each observation.
    static int fingerprint;
    static readonly CaptionTopics topics=new CaptionTopics(Now);
    static readonly HashSet<string> catalog=new HashSet<string>();
    static long matched;
    public static void LoadCatalog(string file){
        foreach(Match m in Regex.Matches(System.IO.File.ReadAllText(file),"\"([a-z ]{3,40})\""))catalog.Add(m.Groups[1].Value);
    }
    public static string CatalogMatch(string line){
        string[] words=Regex.Split(line.ToLowerInvariant().Trim(),"[^a-z]+");
        for(int size=Math.Min(5,words.Length);size>0;size--)
            for(int i=words.Length-size;i>=0;i--){
                string term=String.Join(" ",words,i,size);
                if(catalog.Contains(term))return term;
            }
        return "";
    }
    public static bool Verify(string source,string expected){
        IntPtr h,cc;int id;
        lock(gate){
            if(key!=source||topic!=expected||topic==""||Now()-changed>12000||Now()-matched>20000)return false;
            h=window;cc=bubble;id=generation;
        }
        var check=System.Threading.Tasks.Task.Factory.StartNew(delegate{
            try{IntPtr current;return Text(h,source,out current)!=null&&current==cc;}catch{return false;}
        });
        if(!check.Wait(750)||!check.Result)return false;
        lock(gate){return id==generation&&topic==expected&&PhraseWindow.ActiveOnSelected(h);}
    }
    static long Now(){return (long)(Stopwatch.GetTimestamp()*(1000.0/Stopwatch.Frequency));}
    static void Reset(){
        topic="";bubble=IntPtr.Zero;fingerprint=0;sampled=changed=matched=0;topics.Clear();
    }
    public static void Clear(){lock(gate){generation++;window=IntPtr.Zero;key="";Reset();}}
    public static bool Matches(string source,string address){
        Uri u;
        if(!Uri.TryCreate(address,UriKind.Absolute,out u)||u.Scheme!="https"||u.UserInfo!=""||!u.IsDefaultPort)return false;
        string host=Regex.Replace(u.Host,"^www\\.","");
        if(source.StartsWith("yt:")){
            string id=source.Substring(3);
            return host=="youtube.com"&&Regex.IsMatch(id,@"\A[a-zA-Z0-9_-]{11}\z")&&
                ((u.AbsolutePath=="/watch"&&Regex.IsMatch(u.Query,@"^\?(?:[^&]*&)*v="+id+@"(?:&|$)")&&Regex.Matches(u.Query,@"[?&]v=").Count==1)
                ||u.AbsolutePath=="/shorts/"+id||u.AbsolutePath=="/live/"+id);
        }
        bool kick=source.StartsWith("kick.");
        return host==(kick?"kick.com":"twitch.tv")&&String.Equals(u.AbsolutePath.TrimEnd('/'),"/"+(kick?source.Substring(5):source),StringComparison.OrdinalIgnoreCase);
    }
    static PropertyCondition Type(ControlType type){return new PropertyCondition(AutomationElement.ControlTypeProperty,type);}
    static bool Chrome(IntPtr h,out uint pid){
        PhraseWindow.GetWindowThreadProcessId(h,out pid);
        using(var p=Process.GetProcessById((int)pid))return p.ProcessName.Equals("chrome",StringComparison.OrdinalIgnoreCase);
    }
    static string Text(IntPtr h,string source,out IntPtr caption){
        caption=IntPtr.Zero;
        uint pid;
        if(!PhraseWindow.ActiveOnSelected(h)||!Chrome(h,out pid))return null;
        var windows=new List<IntPtr>();var candidates=new List<IntPtr>();
        bool ambiguous=false;
        EnumWindows(delegate(IntPtr w,IntPtr unused){
            if(!IsWindowVisible(w))return true;
            var buf=new StringBuilder(512);
            GetClassName(w,buf,512);
            if(!buf.ToString().StartsWith("Chrome_WidgetWin_"))return true;
            GetWindowText(w,buf,512);
            string title=buf.ToString();
            uint owner;PhraseWindow.GetWindowThreadProcessId(w,out owner);
            if(owner!=pid)return true;
            if(Regex.IsMatch(title,@"^Live Captions?(?: - Google Chrome)?$",RegexOptions.IgnoreCase))candidates.Add(w);
            else if(w==h||title.Contains("Google Chrome")){
                if(Regex.IsMatch(title,"Incognito|Private Browsing",RegexOptions.IgnoreCase))ambiguous=true;
                windows.Add(w);
            }
            return true;
        },IntPtr.Zero);
        if(ambiguous||candidates.Count!=1||!windows.Contains(h))return null;
        int audible=0;
        foreach(IntPtr w in windows){
            var root=AutomationElement.FromHandle(w);
            // Browser tabs may follow a page's own tab groups in the accessibility tree.
            foreach(AutomationElement t in root.FindAll(TreeScope.Descendants,Type(ControlType.TabItem))){
                if(!t.Current.AutomationId.StartsWith("view_",StringComparison.Ordinal))continue;
                if(!Regex.IsMatch(t.Current.Name,@" - Audio playing$",RegexOptions.IgnoreCase))continue;
                if(w!=h||!((SelectionItemPattern)t.GetCurrentPattern(SelectionItemPattern.Pattern)).Current.IsSelected)return null;
                audible++;
            }
        }
        if(audible!=1)return null;
        var page=AutomationElement.FromHandle(h).FindFirst(TreeScope.Descendants,new AndCondition(Type(ControlType.Document),new PropertyCondition(AutomationElement.IsOffscreenProperty,false)));
        if(page==null||page.Current.IsPassword)return null;
        var url=(ValuePattern)page.GetCurrentPattern(ValuePattern.Pattern);
        if(!Matches(source,url.Current.Value))return null;
        caption=candidates[0];
        var rootCC=AutomationElement.FromHandle(caption);
        var doc=rootCC.FindFirst(TreeScope.Descendants,Type(ControlType.Document));
        if(doc==null||doc.Current.IsOffscreen)return null;
        var lines=doc.FindAll(TreeScope.Descendants,Type(ControlType.Text));
        var result=new StringBuilder();
        for(int i=Math.Max(0,lines.Count-2);i<lines.Count;i++){
            var line=lines[i].Current;
            if(!line.IsOffscreen&&!line.IsPassword)result.Append(' ').Append(line.Name);
        }
        if(result.Length<2||result.Length>1024||!PhraseWindow.ActiveOnSelected(h)||!Matches(source,url.Current.Value))return null;
        return result.ToString();
    }
    public static string Read(string source){
        IntPtr h=PhraseWindow.GetForegroundWindow();
        lock(gate){
            long now=Now();
            if(String.IsNullOrEmpty(source)||!PhraseWindow.ActiveOnSelected(h)){Clear();return "";}
            if(source!=key||window!=h||now-sampled>5500){generation++;Reset();key=source;window=h;sampled=now;}
            if(!busy){
                busy=true;
                int id=generation;
                ThreadPool.QueueUserWorkItem(delegate{
                    IntPtr cc=IntPtr.Zero;string line=null;
                    try{line=Text(h,source,out cc);}catch{}
                    lock(gate){
                        busy=false;
                        if(id!=generation)return;
                        if(line==null||!PhraseWindow.ActiveOnSelected(h)||Now()-now>3000){Reset();return;}
                        sampled=Now();
                        int hash=line.GetHashCode();
                        if(bubble!=cc){Reset();bubble=cc;fingerprint=hash;sampled=Now();return;}
                        if(hash!=fingerprint){
                            fingerprint=hash;changed=sampled;
                            topics.Clear();topics.Push(line);
                            int index=topics.Best();
                            string next=index<0?CatalogMatch(line):CaptionSignal.Subjects[index];
                            if(next!=""&&(topic==""||next==topic||sampled-matched>=5000)){
                                topic=next;matched=sampled;
                            }
                        }
                    }
                });
            }
            if(now-changed>12000||now-matched>20000){topics.Clear();topic="";}
            return topic;
        }
    }
}
