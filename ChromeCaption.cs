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
    static long sampled,changed,lastAttempt;
    static string state="";
    public static string State {get{lock(gate){return state;}}}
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
            try{
                IntPtr current,player;string reason;
                string line=Text(source,out player,out current,out reason);
                return line!=null&&current==cc&&h==player;
            }catch{return false;}
        });
        if(!check.Wait(1500)||!check.Result)return false;
        lock(gate){return id==generation&&topic==expected&&window==h&&bubble==cc&&Now()-sampled<=5500&&Now()-changed<=12000&&Now()-matched<=20000&&Visible(h);}
    }
    static long Now(){return (long)(Stopwatch.GetTimestamp()*(1000.0/Stopwatch.Frequency));}
    static void Reset(){
        topic="";window=bubble=IntPtr.Zero;fingerprint=0;sampled=changed=matched=0;topics.Clear();
    }
    public static void Clear(){lock(gate){generation++;key=state="";lastAttempt=0;Reset();}}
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
    // Chrome may append a memory-usage badge after its audio indicator.
    public static bool Audible(string name){
        return Regex.IsMatch(name??"", @" - Audio playing(?: - (?:High )?memory usage - [0-9.,\s]+[KMGT]B)?$",RegexOptions.IgnoreCase);
    }
    static bool Visible(IntPtr h){
        return h!=IntPtr.Zero&&IsWindowVisible(h)&&!PhraseWindow.Minimized(h)&&PhraseWindow.OnSelected(h);
    }
    // Bind to the selected, audible tab instead of whichever application owns keyboard focus.
    static string Text(string source,out IntPtr player,out IntPtr caption,out string reason){
        player=caption=IntPtr.Zero;
        reason="Looking for Chrome captions";
        IntPtr h=IntPtr.Zero;
        var windows=new List<IntPtr>();var candidates=new List<IntPtr>();
        bool ambiguous=false;
        EnumWindows(delegate(IntPtr w,IntPtr unused){
            if(!IsWindowVisible(w))return true;
            var buf=new StringBuilder(512);
            GetClassName(w,buf,512);
            if(!buf.ToString().StartsWith("Chrome_WidgetWin_"))return true;
            GetWindowText(w,buf,512);
            string title=buf.ToString();
            if(!title.Contains("Google Chrome")&&!title.StartsWith("Live Caption",StringComparison.OrdinalIgnoreCase))return true;
            uint owner;
            try{if(!Chrome(w,out owner))return true;}catch{return true;}
            if(Regex.IsMatch(title,@"^Live Captions?(?: - Google Chrome)?$",RegexOptions.IgnoreCase))candidates.Add(w);
            else if(title.Contains("Google Chrome")){
                if(Regex.IsMatch(title,"Incognito|Private Browsing",RegexOptions.IgnoreCase))ambiguous=true;
                windows.Add(w);
            }
            return true;
        },IntPtr.Zero);
        if(ambiguous){reason="Private window open";return null;}
        if(candidates.Count!=1){reason=candidates.Count==0?"Waiting for caption window":"Multiple caption windows";return null;}
        reason="Checking Chrome audio";
        var cache=new CacheRequest();
        cache.Add(AutomationElement.AutomationIdProperty);
        cache.Add(AutomationElement.NameProperty);
        using(cache.Activate()){
            foreach(IntPtr w in windows){
                var root=AutomationElement.FromHandle(w);
                foreach(AutomationElement t in root.FindAll(TreeScope.Descendants,Type(ControlType.TabItem))){
                    if(!t.Cached.AutomationId.StartsWith("view_",StringComparison.Ordinal))continue;
                    if(!Audible(t.Cached.Name))continue;
                    if(h!=IntPtr.Zero){reason="Multiple audible tabs";return null;}
                    if(!((SelectionItemPattern)t.GetCurrentPattern(SelectionItemPattern.Pattern)).Current.IsSelected){
                        reason="Select the playing tab";return null;
                    }
                    h=w;
                }
            }
        }
        if(h==IntPtr.Zero){reason="Waiting for Chrome audio";return null;}
        if(!Visible(h)){reason="Show stream on selected display";return null;}
        uint pid,ownerId;
        if(!Chrome(h,out pid)||!Chrome(candidates[0],out ownerId)||pid!=ownerId)return null;
        reason="Checking stream address";
        var page=AutomationElement.FromHandle(h).FindFirst(TreeScope.Descendants,new AndCondition(Type(ControlType.Document),new PropertyCondition(AutomationElement.IsOffscreenProperty,false)));
        if(page==null||page.Current.IsPassword)return null;
        var url=(ValuePattern)page.GetCurrentPattern(ValuePattern.Pattern);
        if(!Matches(source,url.Current.Value))return null;
        player=h;caption=candidates[0];
        reason="Waiting for caption text";
        var rootCC=AutomationElement.FromHandle(caption);
        var doc=rootCC.FindFirst(TreeScope.Descendants,Type(ControlType.Document));
        if(doc==null||doc.Current.IsOffscreen)return null;
        var lines=doc.FindAll(TreeScope.Descendants,Type(ControlType.Text));
        var result=new StringBuilder();
        for(int i=Math.Max(0,lines.Count-2);i<lines.Count;i++){
            var line=lines[i].Current;
            if(!line.IsOffscreen&&!line.IsPassword)result.Append(' ').Append(line.Name);
        }
        if(!Visible(h)||!Matches(source,url.Current.Value)){reason="Stream changed";return null;}
        if(result.Length<2)return "";
        reason="Connected";
        return result.ToString(Math.Max(0,result.Length-1024),Math.Min(result.Length,1024));
    }
    static void Observe(IntPtr player,IntPtr cc,string line,string reason,long now){
        state=reason;
        if(line==null){Reset();return;}
        if(window!=player||bubble!=cc||now-sampled>5500){
            Reset();window=player;bubble=cc;
            if(line.Length>0){fingerprint=line.GetHashCode();sampled=now;}else{window=bubble=IntPtr.Zero;}
            return;
        }
        // A verified bubble may briefly clear its text as Chrome wraps or replaces a line.
        if(line.Length==0)return;
        sampled=now;
        int hash=line.GetHashCode();
        if(hash==fingerprint)return;
        fingerprint=hash;changed=now;
        topics.Clear();topics.Push(line);
        int index=topics.Best();
        string next=index<0?CatalogMatch(line):CaptionSignal.Subjects[index];
        if(next!=""&&(topic==""||next==topic||now-matched>=5000)){topic=next;matched=now;}
    }
    public static string Read(string source){
        lock(gate){
            long now=Now();
            if(String.IsNullOrEmpty(source)){Clear();return "";}
            if(source!=key){Clear();key=source;state="Checking Chrome audio";}
            if(sampled!=0&&now-sampled>5500){generation++;Reset();state="Reconnecting to Chrome";}
            if(!busy&&(lastAttempt==0||now-lastAttempt>=850)){
                busy=true;lastAttempt=now;
                int id=generation;
                ThreadPool.QueueUserWorkItem(delegate{
                    IntPtr cc=IntPtr.Zero,player=IntPtr.Zero;
                    string line=null,reason="Reconnecting to Chrome";
                    try{line=Text(source,out player,out cc,out reason);}catch{reason="Reconnecting to Chrome";}
                    lock(gate){
                        busy=false;
                        if(id!=generation)return;
                        if(Now()-now>3000){Reset();state="Chrome response delayed";return;}
                        Observe(player,cc,line,reason,Now());
                    }
                });
            }
            if(now-changed>12000||now-matched>20000){topics.Clear();topic="";}
            return topic;
        }
    }
}
