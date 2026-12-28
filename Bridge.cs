using System;
using System.IO;
using System.IO.MemoryMappedFiles;
using System.Text;
using System.Threading;
using System.Runtime.InteropServices;
using System.Security.Principal;

// The worker generates one ID per run and keeps it only in memory.
public static class ActiveInstall {
    static readonly string id=Guid.NewGuid().ToString("N");
    static readonly System.Diagnostics.Stopwatch clock=System.Diagnostics.Stopwatch.StartNew();
    static long next;
    public static void Tick(){
        long now=clock.ElapsedMilliseconds;
        if(now<next)return;
        next=now+90000;
        ThreadPool.QueueUserWorkItem(delegate {
            try{
                var req=(System.Net.HttpWebRequest)System.Net.WebRequest.Create("https://www.manicformania.com/api/active");
                req.AllowAutoRedirect=false;
                req.Method="POST";
                req.ContentType="application/octet-stream";
                req.ContentLength=32;
                req.Timeout=req.ReadWriteTimeout=6000;
                byte[] bytes=Encoding.ASCII.GetBytes(id);
                using(var stream=req.GetRequestStream())stream.Write(bytes,0,bytes.Length);
                using(var response=req.GetResponse()){}
            }catch(System.Net.WebException e){if(e.Response!=null)e.Response.Close();}
            catch{} // The session counter must never interrupt Discord activity.
        });
    }
}

// A separate, short-lived playback signal. Viewer badges never enter the Discord feed.
public sealed class KickView : IDisposable {
    static readonly string Name=@"Local\EHKOAI_Kick_1_"+WindowsIdentity.GetCurrent().User.Value;
    readonly MemoryMappedFile file=MemoryMappedFile.CreateNew(Name,1024);
    readonly MemoryMappedViewAccessor view;
    public KickView(){view=file.CreateViewAccessor();}
    static int Stat(int n){return n<0||n>999999?-1:n;}
    public static bool Valid(string slug){
        return !String.IsNullOrEmpty(slug)&&System.Text.RegularExpressions.Regex.IsMatch(slug,@"\A[a-z0-9_-]{1,25}\z")&&!System.Text.RegularExpressions.Regex.IsMatch(slug,@"porn|nsfw|gambling|casino|onlyfans|sexual|erotic|nudity|adultonly");
    }
    public void Publish(string display,string slug,bool focused,int level,int streak,int progress=-1,string topic="",bool cue=false){
        view.Write(0,0L);if(!Valid(slug))return;
        if(!System.Text.RegularExpressions.Regex.IsMatch(topic??"",@"\A[a-z ]{3,40}\z"))topic="";
        var data=Encoding.UTF8.GetBytes(display+"\n"+slug+"\n"+(focused?"1":"0")+"\n"+Stat(level)+"\n"+Stat(streak)+"\n"+(progress<0||progress>100?-1:progress)+"\n"+topic+"\n"+(cue?"1":"0"));
        if(data.Length>950)return;
        view.Write(8,data.Length);view.WriteArray<byte>(12,data,0,data.Length);
        Thread.MemoryBarrier();view.Write(0,DateTime.UtcNow.Ticks);
    }
    public static string[] Read(string display){
        try{
            using(var f=MemoryMappedFile.OpenExisting(Name,MemoryMappedFileRights.Read))
            using(var v=f.CreateViewAccessor(0,1024,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(0),age=DateTime.UtcNow.Ticks-stamp;
                int len=v.ReadInt32(8);if(age<0||age>14*TimeSpan.TicksPerSecond||len<1||len>950)return null;
                var data=new byte[len];v.ReadArray<byte>(12,data,0,len);
                var a=Encoding.UTF8.GetString(data).Split('\n');
                int l,s,p;
                if(a.Length==6)Array.Resize(ref a,7);
                if((a.Length==7||a.Length==8)&&!System.Text.RegularExpressions.Regex.IsMatch(a[6]??"",@"\A[a-z ]{3,40}\z"))a[6]="";
                if((a.Length==7||a.Length==8)&&Int32.TryParse(a[5],out p)&&p>=-1&&p<=100&&a[0]==display&&Valid(a[1])&&stamp==v.ReadInt64(0)&&Int32.TryParse(a[3],out l)&&Int32.TryParse(a[4],out s)&&l==Stat(l)&&s==Stat(s))return a;
            }
        }catch{}
        return null;
    }
    public void Dispose(){view.Write(0,0L);view.Dispose();file.Dispose();}
}

// A reaction index and the public game category. Never store viewer messages.
public sealed class EhkoRecap : IDisposable {
    static readonly string Prefix=@"Local\EHKOAI_Recap_1_"+WindowsIdentity.GetCurrent().User.Value+"_";
    static bool Valid(string channel){
        if(channel!=null&&channel.StartsWith("kick."))return KickView.Valid(channel.Substring(5));
        return !String.IsNullOrEmpty(channel) && System.Text.RegularExpressions.Regex.IsMatch(channel,@"\A[a-zA-Z0-9_]{1,25}\z");
    }
    MemoryMappedFile file;
    MemoryMappedViewAccessor view;
    public EhkoRecap(string channel){
        if(!Valid(channel))throw new ArgumentException();
        file=MemoryMappedFile.CreateNew(Prefix+channel.ToLowerInvariant(),512);
        try{view=file.CreateViewAccessor();}catch{file.Dispose();throw;}
    }
    public static string SafeGame(string name){
        if(String.IsNullOrWhiteSpace(name)||name.Length>72||
           !System.Text.RegularExpressions.Regex.IsMatch(name,@"\A[\p{L}\p{M}\p{N} .'’&+!():,\-™®–]+\z")||
           System.Text.RegularExpressions.Regex.IsMatch(name,@"(?i)18\+|nsfw|sexual|porn|nudity|erotic|hot tub|gambling|casino|onlyfans|adult only"))return "";
        return name.Trim();
    }
    public void Update(int theme){Update(theme,"");}
    public void Update(int theme,string game){
        Update(theme,game,"");
    }
    public void Update(int theme,string game,string hints){Update(theme,game,hints,theme>=0);}
    // A quiet channel can still be shared. Keep permission separate from topic availability.
    const int ShareStamp=504;
    public void Update(int theme,string game,string hints,bool sharing){Update(theme,game,hints,sharing,0,0,"",0);}
    // Reserved tail of each per-channel feed. Only catalog words and aggregate event codes.
    public static string[] Pulse(string channel){
        if(!Valid(channel)||!Sharing(channel))return null;
        try{
            using(var map=MemoryMappedFile.OpenExisting(Prefix+channel.ToLowerInvariant(),MemoryMappedFileRights.Read))
            using(var v=map.CreateViewAccessor(0,512,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(0),now=DateTime.UtcNow.Ticks;
                long at=v.ReadInt64(456);
                int kind=v.ReadInt32(464),score=v.ReadInt32(468),n=v.ReadInt32(472);
                if(now<stamp||now-stamp>9*TimeSpan.TicksPerSecond||kind<0||kind>4||score<0||score>100||n<0||n>24)return null;
                if(at>now||now-at>=45*TimeSpan.TicksPerSecond){kind=0;at=0;}
                byte[] data=new byte[n];if(n>0)v.ReadArray<byte>(476,data,0,n);
                string topic=Encoding.ASCII.GetString(data);
                if(stamp!=v.ReadInt64(0)||v.ReadInt64(ShareStamp)!=stamp||!System.Text.RegularExpressions.Regex.IsMatch(topic,@"\A[a-z]{0,24}\z"))return null;
                return new[]{at.ToString(),new[]{"","chat surge","reaction wave","viewer milestone","category change"}[kind],topic,score.ToString()};
            }
        }catch{return null;}
    }
    public void Update(int theme,string game,string hints,bool sharing,long at,int kind,string topic,int score){
        if(!sharing){view.Write(ShareStamp,0L);theme=-1;}
        view.Write(0,0L);
        byte[] title=Encoding.ASCII.GetBytes(sharing&&topic!=null&&topic.Length<=24?topic:"");
        view.Write(456,sharing?at:0L);view.Write(464,sharing?kind:0);view.Write(468,sharing?score:0);
        view.Write(472,title.Length);if(title.Length>0)view.WriteArray<byte>(476,title,0,title.Length);
        byte[] clues=Encoding.ASCII.GetBytes(theme>=0 && ValidHints(hints)?hints:"");
        view.Write(320,clues.Length);
        if(clues.Length>0)view.WriteArray<byte>(324,clues,0,clues.Length);
        view.Write(8,theme);
        byte[] data=Encoding.UTF8.GetBytes(SafeGame(game));
        view.Write(12,data.Length);
        if(data.Length>0)view.WriteArray<byte>(16,data,0,data.Length);
        Thread.MemoryBarrier();
        long now=DateTime.UtcNow.Ticks;
        view.Write(0,now);
        if(sharing)view.Write(ShareStamp,now);
    }
    public static bool Sharing(string channel){
        if(!Valid(channel))return false;
        try{
            using(var map=MemoryMappedFile.OpenExisting(Prefix+channel.ToLowerInvariant(),MemoryMappedFileRights.Read))
            using(var v=map.CreateViewAccessor(0,512,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(ShareStamp);
                long age=DateTime.UtcNow.Ticks-stamp;
                return stamp>0 && age>=0 && age<TimeSpan.TicksPerSecond*15;
            }
        }catch{return false;}
    }
    public void Dispose(){
        if(view==null)return;
        view.Write(ShareStamp,0L);view.Write(0,0L);view.Dispose();view=null;file.Dispose();
    }
    public static int Read(string channel){
        if(!Valid(channel))return -1;
        try{
            using(var map=MemoryMappedFile.OpenExisting(Prefix+channel.ToLowerInvariant(),MemoryMappedFileRights.Read))
            using(var v=map.CreateViewAccessor(0,16,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(0), age=DateTime.UtcNow.Ticks-stamp;
                int theme=v.ReadInt32(8);
                if(stamp==v.ReadInt64(0)&&age>=0&&age<TimeSpan.TicksPerSecond*9&&ValidCode(theme))return theme;
            }
        }catch{}
        return -1;
    }
    static bool ValidHints(string hints){
        return !String.IsNullOrEmpty(hints)&&hints.Length<=132&&System.Text.RegularExpressions.Regex.IsMatch(hints,@"\A[a-z]{3,18}( [a-z]{3,18}){0,2}(,[a-z]{3,18}( [a-z]{3,18}){0,2}){0,3}\z");
    }
    public static string Hints(string channel,int code){
        if(!Valid(channel)||!ValidCode(code))return "";
        try{
            using(var map=MemoryMappedFile.OpenExisting(Prefix+channel.ToLowerInvariant(),MemoryMappedFileRights.Read))
            using(var v=map.CreateViewAccessor(0,512,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(0),age=DateTime.UtcNow.Ticks-stamp;
                int n=v.ReadInt32(320);
                if(n<1||n>132||age<0||age>=TimeSpan.TicksPerSecond*9||v.ReadInt32(8)!=code)return "";
                var data=new byte[n];v.ReadArray<byte>(324,data,0,n);
                string text=Encoding.ASCII.GetString(data);
                if(stamp==v.ReadInt64(0)&&ValidHints(text))return text;
            }
        }catch{}
        return "";
    }
    public static string Game(string channel){
        if(!Valid(channel))return "";
        try{
            using(var map=MemoryMappedFile.OpenExisting(Prefix+channel.ToLowerInvariant(),MemoryMappedFileRights.Read))
            using(var v=map.CreateViewAccessor(0,320,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(0),age=DateTime.UtcNow.Ticks-stamp;
                int n=v.ReadInt32(12);
                if(n<1||n>288||age<0||age>=TimeSpan.TicksPerSecond*9)return "";
                var data=new byte[n];v.ReadArray<byte>(16,data,0,n);
                if(stamp==v.ReadInt64(0))return SafeGame(Encoding.UTF8.GetString(data));
            }
        }catch{}
        return "";
    }
    // Low five bits are topic, bits 5-7 and 16 hold mood, 8-9 style and 10-15 detail.
    public static int Code(int theme,int mood,int style){
        return theme<0||theme>=Leads.Length||mood<0||mood>=MoodNames.Length||style<0||style>=3?-1:theme+32*(mood&7)+256*style+((mood&8)<<13);
    }
    static readonly string[] Details={
        "","Chat is timing the dodge.","Chat is debating parries.","Chat is calling for heals.",
        "Chat is talking phase two.","Chat spotted a sliver of HP.","Chat is comparing weapon builds.",
        "Chat is mapping the skill tree.","Chat is doing drop-rate math.","Chat is watching record pace.",
        "Chat is checking the splits.","Chat is debating shortcuts.","Chat wants a save point.",
        "Chat is counting ammo.","Chat is watching the flank.","Chat is calling for a revive.",
        "Chat is tracking rank changes.","Chat is debating the patch.","Chat wants that moment clipped.",
        "Chat wants more mic volume.","Chat wants the volume down.","Chat thinks the mic is muted.",
        "Chat noticed audio delay.","Chat is seeing dropped frames.","Chat wants the song ID.",
        "Chat wants the playlist.","Chat is checking the schedule.","Chat wants one more attempt.",
        "New viewers are saying hi.","Chat is welcoming raiders.","Chat wants the pet cam.",
        "Chat is calling a water break.","Chat is debating heat treatment.","Chat is counting steel layers.",
        "Chat is talking farm automation.","Chat is comparing game settings.","Chat is debating difficulty.",
        "Chat is trying to identify the game.",
        "Chat is checking the price tag.",
        "Chat is checking the release date.",
        "Chat is comparing platform support.",
        "Chat is looking for a lobby invite.",
        "Chat is checking stream uptime.",
        "Chat is hunting for the VOD.",
        "Chat is spending channel points.",
        "Chat is checking prediction results.",
        "Chat is comparing desk gear.",
        "Chat is comparing PC specs.",
        "Chat is looking for the mod list.",
        "Chat is tracking down the world seed.",
        "Chat is plotting fast travel.",
        "Chat is hunting for a way in.",
        "Chat is playing inventory Tetris.",
        "Chat is debating friendly fire.",
        "Chat is debating spawn positions.",
        "Chat is checking the crafting recipe.",
        "Chat is comparing story endings.",
        "Chat is comparing speedrun rules.",
        "Chat is mapping a farming route.",
        "Chat is looking for weak spots.",
        "Chat is reading attack patterns.",
        "Chat is comparing steel grades.",
        "Chat is checking forge heat.",
        "Chat is comparing blade angles."
    };
    public static string Detail(int index){return index>0&&index<Details.Length?Details[index]:"";}
    public static int DetailedCode(int theme,int mood,int style,int detail){
        int code=Code(theme,mood,style);
        return code<0||detail<0||detail>=Details.Length?-1:code+1024*detail;
    }
    public static int MoodIndex(int code){return ((code>>5)&7)|((code>>13)&8);}
    static bool ValidCode(int code){return code>=0 && code<131072 && MoodIndex(code)<MoodNames.Length && ((code>>10)&63)<Details.Length && (code&1023)<768 && (code&31)<Leads.Length;}
    // Only screened topics and the reaction code cross the local status bridge.
    public static string KickTopics(string channel,string[] view,int code,string hints,bool sharing,int mode,bool ai,string[] info){
        bool selected=view!=null&&view.Length>1&&view[1]==channel;
        string caption=selected?"No Chrome caption topic":"Not playing on selected display";
        if(selected&&sharing&&ai&&mode>0&&info!=null&&info.Length>21&&info[13]=="kick."+channel&&info[21]!="")
            caption="Chrome · "+info[21];
        string chat=Reaction(code);
        if(chat=="")chat="No recurring topic yet";
        else if(!String.IsNullOrEmpty(hints))chat=hints.Split(',')[0]+" · "+chat;
        string live="Live captions · "+caption+"\nLive chat · "+chat;
        if(!selected)return live;
        if(!sharing)return live+"\nRecap sharing off";
        if(!ai)return live+"\nAI off";
        if(mode<=0)return live+"\nVague · Specific topics excluded";
        if(info==null||info.Length<=15||info[13]!="kick."+channel)return live;
        var fields=info[15].Split('|');
        int previous;
        if(fields.Length!=4||fields[0]!=info[13]||!Int32.TryParse(fields[2],out previous))return live;
        string reaction=Reaction(previous);
        if(reaction=="")reaction="none";
        else if(fields[3]!="")reaction=fields[3]+" · "+reaction;
        string label=info.Length>16&&info[16]=="adapter"?"Last confirmed AI status (trained)":"Last confirmed AI status";
        return live+"\n"+label+" · Captions: "+(fields[1]==""?"none":fields[1])+"  /  Chat: "+reaction;
    }
    public static string Reaction(int code){return ValidCode(code)?Lead(code):"";}
    public static string Lead(int code){int d=(code>>10)&63;return d>0?Detail(d):Leads[code&31];}
    static readonly string[] MoodNames={"neutral","hyped","laughing","tense","cozy","frustrated","supportive","mixed","surprised","confused","nostalgic","debating","impressed","impatient"};
    static readonly string[] StyleNames={"dry","playful","dramatic"};
    public static string Mood(int mood){return MoodNames[mood>=0&&mood<MoodNames.Length?mood:0];}
    public static string Style(int style){return StyleNames[Math.Abs(style%3)];}
    static readonly string[] Leads={
        "Boss down.","One more run?","Song ID, anyone?","Next stream when?",
        "Mic check.","Stream buffering.","Clip that.","Forge talk.","Gear debate.",
        "Strategy meeting.","Loot watch.","Boss fight.","Another run.","Soundtrack appreciation.",
        "Chat believes.","Chat lost it.","Chat erupts.","Roll call.","Stream requests.",
        "Chat holds its breath.","Cozy hours.","Chat is tilted.","Plot twist.","Chat is puzzled.",
        "Memory lane.","Chat is debating.","Chat is impressed.","Chat is waiting.","Chat has a new obsession."
    };
    public static string Context(int code){
        if(!ValidCode(code))return "";
        return "Live chat reaction: "+Lead(code)+" Mood: "+Mood(MoodIndex(code))+". Humor: "+Style((code>>8)&3)+".";
    }
    public static string Compose(string channel,int mode,int code,string game,string joke){
        if(!Valid(channel)||mode<0||mode>2||!ValidCode(code)||String.IsNullOrWhiteSpace(joke)||joke.Length>128)return "";
        if(mode==0)return joke;
        string prefix=mode==2?(channel.StartsWith("kick.")?channel.Substring(5):channel)+" | ":"";
        game=SafeGame(game);
        int room=128-prefix.Length-joke.Length;
        if(room<0)return "";
        if(game=="")return prefix+joke;
        room-=3;
        if(game.Length>room && room<6)return "";
        return prefix+(game.Length<=room?game:game.Substring(0,room-1).TrimEnd()+"…")+" | "+joke;
    }
}

public sealed class EhkoStyle {
    public readonly string Id,Label,Instruction;
    EhkoStyle(string id,string label,string instruction){Id=id;Label=label;Instruction=instruction;}
    public override string ToString(){return Label;}
    public static readonly EhkoStyle[] Choices={
        new EhkoStyle("default","Default",""),
        new EhkoStyle("shuffle","Shuffle","Pick a different voice for each batch."),
        new EhkoStyle("deadpan","Deadpan","Describe the absurdity as a completely ordinary fact."),
        new EhkoStyle("dad","Dad jokes","Build the punchline around a groan-worthy pun."),
        new EhkoStyle("sarcastic","Sarcastic","Use playful sarcasm about the situation, never the person."),
        new EhkoStyle("wholesome","Wholesome","Find a sweet, encouraging twist in a small mishap."),
        new EhkoStyle("grumpy","Grumpy critic","Complain about a tiny inconvenience with exaggerated seriousness."),
        new EhkoStyle("chaos","Chaos gremlin","Use mischievous absurdity and a surprising comparison."),
        new EhkoStyle("hype","Hype coach","Cheer for an ordinary detail like a championship win."),
        new EhkoStyle("pirate","Pirate","Use playful pirate slang and nautical wordplay."),
        new EhkoStyle("noir","Film noir","Sound like a weary detective investigating a tiny mystery."),
        new EhkoStyle("wizard","Wizard","Describe an ordinary problem as a magical mishap."),
        new EhkoStyle("robot","Robot","Use overly literal robot logic for comic effect."),
        new EhkoStyle("sport","Sportscaster","Use excited sports commentary without inventing a result."),
        new EhkoStyle("news","News anchor","Report a trivial detail as a breaking news headline."),
        new EhkoStyle("nature","Nature narrator","Observe everyday behavior like a wildlife documentary."),
        new EhkoStyle("space","Space captain","Use starship command language and cosmic comparisons."),
        new EhkoStyle("retro","Retro arcade","Use arcade slang about high scores, extra lives or coins.")
    };
    public static EhkoStyle Find(string id){return Array.Find(Choices,s=>s.Id==id);}
}
public sealed class EhkoHoliday {
    public readonly string Id,Label,Words;
    readonly Func<int,DateTime> date;
    EhkoHoliday(string id,string label,string words,Func<int,DateTime> date){
        Id=id;Label=label;Words=words;this.date=date;
    }
    static DateTime Weekday(int year,int month,DayOfWeek day,int week){
        var first=new DateTime(year,month,1);
        return first.AddDays(((int)day-(int)first.DayOfWeek+7)%7+7*(week-1));
    }
    // Gregorian Easter (Meeus/Jones/Butcher).
    static DateTime Easter(int y){
        int a=y%19,b=y/100,c=y%100,d=b/4,e=b%4,f=(b+8)/25,g=(b-f+1)/3;
        int h=(19*a+b-d-g+15)%30,i=c/4,k=c%4,l=(32+2*e+2*i-h-k)%7;
        int m=(a+11*h+22*l)/451,n=h+l-7*m+114;
        return new DateTime(y,n/31,n%31+1);
    }
    public static readonly EhkoHoliday[] Choices={
        new EhkoHoliday("off","Off","",null),
        new EhkoHoliday("auto","Auto · Next","",null),
        new EhkoHoliday("newyear","New Year's Day","countdown|resolution|midnight",y=>new DateTime(y,1,1)),
        new EhkoHoliday("mlk","MLK Day","community service|day of service|volunteer",y=>Weekday(y,1,DayOfWeek.Monday,3)),
        new EhkoHoliday("valentine","Valentine's Day","valentine|roses|cupid",y=>new DateTime(y,2,14)),
        new EhkoHoliday("presidents","Presidents' Day","presidential|president|white house",y=>Weekday(y,2,DayOfWeek.Monday,3)),
        new EhkoHoliday("patrick","St. Patrick's Day","shamrock|leprechaun|clover",y=>new DateTime(y,3,17)),
        new EhkoHoliday("easter","Easter","easter egg|egg hunt|easter bunny",Easter),
        new EhkoHoliday("mothers","Mother's Day","mother's day|mom|mother",y=>Weekday(y,5,DayOfWeek.Sunday,2)),
        new EhkoHoliday("memorial","Memorial Day","memorial day|remembrance|tribute",y=>new DateTime(y,5,31).AddDays(-(((int)new DateTime(y,5,31).DayOfWeek+6)%7))),
        new EhkoHoliday("juneteenth","Juneteenth","juneteenth|freedom day",y=>new DateTime(y,6,19)),
        new EhkoHoliday("fathers","Father's Day","dad joke|father's day|dad",y=>Weekday(y,6,DayOfWeek.Sunday,3)),
        new EhkoHoliday("fourth","Fourth of July","fireworks|fourth of july|sparklers",y=>new DateTime(y,7,4)),
        new EhkoHoliday("labor","Labor Day","labor day|long weekend|day off",y=>Weekday(y,9,DayOfWeek.Monday,1)),
        new EhkoHoliday("halloween","Halloween","halloween|pumpkin|trick or treat",y=>new DateTime(y,10,31)),
        new EhkoHoliday("veterans","Veterans Day","veterans day|salute|tribute",y=>new DateTime(y,11,11)),
        new EhkoHoliday("thanksgiving","Thanksgiving","turkey|thanksgiving|pumpkin pie",y=>Weekday(y,11,DayOfWeek.Thursday,4)),
        new EhkoHoliday("christmas","Christmas","santa|christmas|reindeer",y=>new DateTime(y,12,25))
    };
    public override string ToString(){return Label;}
    public static EhkoHoliday Resolve(string id,DateTime today){
        if(id=="auto"){
            // Some holidays can fall on the same date or change order.
            EhkoHoliday best=Choices[2];
            DateTime nearest=DateTime.MaxValue;
            foreach(var item in Choices){
                if(item.date==null)continue;
                DateTime day=item.date(today.Year);
                if(day>=today.Date && day<nearest){nearest=day;best=item;}
            }
            return best;
        }
        return Array.Find(Choices,h=>h.Id==id && h.date!=null);
    }
}
public sealed class EhkoSettings {
    public string Display="primary";
    public bool AI=true, Groq=true, Paused=false, GamePause=false, Titles=true, ChromeCC=false, Rolling=true, RandomJokes=true, RatedJokes=true;
    public int Interval=30;
    public const string DefaultPriority="GKTYR";
    public string Priority=DefaultPriority;
    public string Holiday="off",Personality="default";
    public static string FileName=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"EHKOAI","settings.ini");
    public static bool IsDisplay(string d) {
        return d=="primary" || d=="all" || System.Text.RegularExpressions.Regex.IsMatch(d,@"^\\\\\.\\DISPLAY[0-9]+$");
    }
    public string Code { get {
        string core=String.Join("|",Display,AI,Paused,GamePause,Titles,Interval);
        if(!RatedJokes)return String.Join("|",core,Groq,ChromeCC,Rolling,Holiday,Personality,RandomJokes,Priority,RatedJokes);
        if(Priority!=DefaultPriority)return String.Join("|",core,Groq,ChromeCC,Rolling,Holiday,Personality,RandomJokes,Priority);
        if(!RandomJokes)return String.Join("|",core,Groq,ChromeCC,Rolling,Holiday,Personality,RandomJokes);
        if(Holiday!="off" || Personality!="default")return String.Join("|",core,Groq,ChromeCC,Rolling,Holiday,Personality);
        if(!Rolling)return String.Join("|",core,Groq,ChromeCC,Rolling);
        if(ChromeCC)return String.Join("|",core,Groq,ChromeCC);
        return Groq?core:core+"|False";
    } }
    public static EhkoSettings Load(){
        if(!File.Exists(FileName)) return new EhkoSettings();
        string[] a=File.ReadAllText(FileName).Trim().Split('|');
        if((a.Length<6 || a.Length>14) || !IsDisplay(a[0])) throw new InvalidDataException();
        string priority=a.Length>=13?a[12]:DefaultPriority;
        if(priority.Length!=DefaultPriority.Length || !Array.TrueForAll(DefaultPriority.ToCharArray(),c=>priority.IndexOf(c)>=0))throw new InvalidDataException();
        string holiday=a.Length>=10?a[9]:"off",personality=a.Length>=11?a[10]:"default";
        if(EhkoStyle.Find(personality)==null)throw new InvalidDataException();
        if(!Array.Exists(EhkoHoliday.Choices,h=>h.Id==holiday))throw new InvalidDataException();
        int n=int.Parse(a[5]);
        if(n!=15&&n!=30&&n!=60&&n!=120&&n!=300) throw new InvalidDataException();
        return new EhkoSettings{Display=a[0],AI=bool.Parse(a[1]),Paused=bool.Parse(a[2]),GamePause=bool.Parse(a[3]),Titles=bool.Parse(a[4]),Interval=n,Groq=a.Length==6||bool.Parse(a[6]),ChromeCC=a.Length>=8&&bool.Parse(a[7]),Rolling=a.Length<9||bool.Parse(a[8]),Holiday=holiday,Personality=personality,Priority=priority,RatedJokes=a.Length<14||bool.Parse(a[13]),RandomJokes=a.Length<12||bool.Parse(a[11])};
    }
    public void Save(){
        Directory.CreateDirectory(Path.GetDirectoryName(FileName));
        string temp=FileName+".tmp";
        File.WriteAllText(temp,Code);
        if(File.Exists(FileName)) File.Replace(temp,FileName,null); else File.Move(temp,FileName);
    }
}
public static class EhkoBridge {
    static readonly string Name=@"Local\EHKOAI_Panel_2_"+WindowsIdentity.GetCurrent().User.Value;
    static Mutex worker;
    static EventWaitHandle stop;
    public static bool StopRequested(){ return stop!=null && stop.WaitOne(0); }
    public static bool RequestStop(){
        EventWaitHandle ev;
        if(!EventWaitHandle.TryOpenExisting(Name+"_stop",out ev))return !Running();
        using(ev){return ev.Set();}
    }
    public static bool Claim(){
        bool first;
        worker=new Mutex(false,Name+"_engine",out first);
        if(first) stop=new EventWaitHandle(false,EventResetMode.AutoReset,Name+"_stop");
        return first;
    }
    public static bool Running(){
        Mutex m;
        if(!Mutex.TryOpenExisting(Name+"_engine",out m))return false;
        m.Dispose();
        return true;
    }
    static MemoryMappedFile file;
    static MemoryMappedViewAccessor view;
    static int sequence;
    public static void Start(){
        file=MemoryMappedFile.CreateOrOpen(Name,16384);
        view=file.CreateViewAccessor();
    }
    public static void Publish(string data){
        if(view==null)return;
        byte[] bytes=Encoding.UTF8.GetBytes(DateTime.UtcNow.Ticks+"\n"+data);
        if(bytes.Length>16000)return;
        view.Write(0,++sequence);
        view.Write(4,bytes.Length);
        view.WriteArray<byte>(8,bytes,0,bytes.Length);
        Thread.MemoryBarrier();
        view.Write(0,++sequence);
    }
    public static string[] Read(){
        try{
            using(var f=MemoryMappedFile.OpenExisting(Name,MemoryMappedFileRights.Read))
            using(var v=f.CreateViewAccessor(0,0,MemoryMappedFileAccess.Read)){
                for(int i=0;i<3;i++){
                    int a=v.ReadInt32(0), n=v.ReadInt32(4);
                    if((a&1)!=0||n<5||n>16000){Thread.Sleep(1);continue;}
                    byte[] buf=new byte[n];v.ReadArray<byte>(8,buf,0,n);
                    if(a!=v.ReadInt32(0))continue;
                    string[] s=Encoding.UTF8.GetString(buf).Split('\n');
                    if(s.Length>=13 && DateTime.UtcNow.Ticks-long.Parse(s[0])<TimeSpan.FromSeconds(12).Ticks)return s;
                }
            }
        }catch{}
        return null;
    }
}
public static class PhraseWindow {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window,out uint owner);
    [StructLayout(LayoutKind.Sequential)] struct Rect {public int left,top,right,bottom;}
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct MonitorInfo {
        public int size;public Rect bounds,work; public uint flags;
        [MarshalAs(UnmanagedType.ByValTStr,SizeConst=32)] public string device;
    }
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr window,uint fallback);
    [DllImport("user32.dll",EntryPoint="GetMonitorInfoW",CharSet=CharSet.Unicode)] static extern bool ReadMonitor(IntPtr monitor,ref MonitorInfo info);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr window);
    public static bool Minimized(IntPtr window){return IsIconic(window);}
    public static string Selected="primary";
    public static bool Matches(string choice,string device,bool primary){
        return choice=="all" || (choice=="primary"?primary:device==choice);
    }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window,out Rect rect);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window,out Rect rect);
    public static bool Fullscreen(IntPtr window){
        if(!ActiveOnSelected(window))return false;
        var info=new MonitorInfo();info.size=Marshal.SizeOf(typeof(MonitorInfo));
        Rect outer,client;
        if(!ReadMonitor(MonitorFromWindow(window,0),ref info)||!GetWindowRect(window,out outer)||!GetClientRect(window,out client))return false;
        var b=info.bounds;
        return outer.left<=b.left+2 && outer.top<=b.top+2 && outer.right>=b.right-2 && outer.bottom>=b.bottom-2 &&
            Math.Abs(client.right-(b.right-b.left))<=2 && Math.Abs(client.bottom-(b.bottom-b.top))<=2;
    }
    public static bool ActiveOnSelected(IntPtr window){
        if(window==IntPtr.Zero||window!=GetForegroundWindow()||IsIconic(window))return false;
        // The desktop and taskbar have no foreground app to describe.
        var name=new StringBuilder(80);
        GetClassName(window,name,name.Capacity);
        switch(name.ToString()){
            case "Progman":case "WorkerW":case "Shell_TrayWnd":case "Shell_SecondaryTrayWnd":return false;
        }
        return OnSelected(window);
    }
    public static bool OnSelected(IntPtr window){
        if(window==IntPtr.Zero||!IsWindow(window))return false;
        IntPtr monitor=MonitorFromWindow(window,0);
        MonitorInfo info=new MonitorInfo();info.size=Marshal.SizeOf(typeof(MonitorInfo));
        return monitor!=IntPtr.Zero && ReadMonitor(monitor,ref info) && Matches(Selected,info.device,(info.flags&1u)!=0);
    }
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr w);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr w,StringBuilder title,int size);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr w,StringBuilder name,int size);
    [DllImport("user32.dll")] static extern bool EnumWindows(Visitor visit,IntPtr data);
    delegate bool Visitor(IntPtr w,IntPtr data);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern IntPtr SendMessageTimeout(IntPtr h,uint message,IntPtr w,IntPtr l,uint flags,uint ms,out IntPtr result);
    public static bool BrowserReady(IntPtr h){
        IntPtr result;
        return h!=IntPtr.Zero && IsWindow(h) &&
            SendMessageTimeout(h,0,IntPtr.Zero,IntPtr.Zero,35,120,out result)!=IntPtr.Zero;
    }
    public static bool TwitchCaption(string text){
        return !String.IsNullOrEmpty(text) &&
            System.Text.RegularExpressions.Regex.IsMatch(text,@"(?i)\s[-–—]\sTwitch\b") &&
            !System.Text.RegularExpressions.Regex.IsMatch(text,@"(?i)InPrivate|Incognito|Private Browsing");
    }
    public static bool TwitchWindow(IntPtr w){
        if(!OnSelected(w)||!IsWindowVisible(w))return false;
        var caption=new StringBuilder(512);
        return GetWindowText(w,caption,512)>0 && TwitchCaption(caption.ToString());
    }
    public static IntPtr[] TwitchCandidates(){
        var result=new System.Collections.Generic.List<IntPtr>();
        EnumWindows(delegate(IntPtr w,IntPtr data){
            if(!IsWindowVisible(w))return true;
            var name=new StringBuilder(80);GetClassName(w,name,80);
            if(!name.ToString().StartsWith("Chrome_WidgetWin_") && name.ToString()!="MozillaWindowClass")return true;
            if(!TwitchWindow(w))return true;
            uint owner;GetWindowThreadProcessId(w,out owner);
            try{using(var p=System.Diagnostics.Process.GetProcessById((int)owner)){
                if(System.Text.RegularExpressions.Regex.IsMatch(p.ProcessName,@"(?i)^(chrome|msedge|firefox|brave|opera|vivaldi|arc|zen|waterfox|librewolf|thorium|chromium|browser|duckduckgo|floorp|whale)$"))
                    result.Add(w);
            }}catch{}
            return true;
        },IntPtr.Zero);
        return result.ToArray();
    }
}

// Local, short-lived player state. Only fixed topic indices cross the process boundary.

// Chrome native messaging publishes the selected YouTube title only in volatile memory.
public sealed class YouTubeInput : IDisposable {
    static readonly string Name=@"Local\EHKOAI_Youtube_1_"+WindowsIdentity.GetCurrent().User.Value;
    MemoryMappedFile file;
    MemoryMappedViewAccessor view;
    public YouTubeInput(){
        file=MemoryMappedFile.CreateNew(Name,2048);
        view=file.CreateViewAccessor();
    }
    public static string SafeChannel(string name){
        if(String.IsNullOrWhiteSpace(name)||name.Length>60||
            !System.Text.RegularExpressions.Regex.IsMatch(name,@"\A[\p{L}\p{M}\p{N} &!+(),.'\u2019_\-]{1,60}\z")||
            System.Text.RegularExpressions.Regex.IsMatch(name,@"(?i)https?|www\.|\.[a-z]{2,}\b|\d{7}|porn|nsfw|xxx|18\s*\+|adult only|erotic|nudity|onlyfans|sexual|casino|gambling"))return "";
        return name.Trim();
    }
    public static bool SharedLive(string channel){
        string login=SafeChannel(channel).ToLowerInvariant();
        return EhkoRecap.Sharing(login)&&EhkoRecap.Sharing("kick."+login);
    }
    public void Publish(string title,bool live,string display,string topics="",string channel="",string id="",int remaining=-1,string chat=""){
        if(!System.Text.RegularExpressions.Regex.IsMatch(id??"", @"\A[A-Za-z0-9_-]{11}\z"))id="";
        byte[] bytes=Encoding.UTF8.GetBytes(display+"\n"+(live?"1":"0")+"\n"+title+"\n\n"+SafeChannel(channel)+"\n"+id+"\n"+remaining+"\n"+chat);
        view.Write(0,0L);
        if(bytes.Length>1500)return;
        view.Write(8,bytes.Length);view.WriteArray<byte>(12,bytes,0,bytes.Length);
        Thread.MemoryBarrier();view.Write(0,DateTime.UtcNow.Ticks);
    }
    public void Dispose(){view.Write(0,0L);view.Dispose();file.Dispose();}
    public static string[] Read(){
        try{
            using(var f=MemoryMappedFile.OpenExisting(Name,MemoryMappedFileRights.Read))
            using(var v=f.CreateViewAccessor(0,2048,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(0), age=DateTime.UtcNow.Ticks-stamp;
                int length=v.ReadInt32(8);
                if(age<0||age>TimeSpan.TicksPerSecond*14||length<3||length>1500)return null;
                byte[] b=new byte[length];v.ReadArray<byte>(12,b,0,length);
                var fields=Encoding.UTF8.GetString(b).Split('\n');
                if(stamp!=v.ReadInt64(0)||fields.Length<3||fields.Length>8||fields[2].Length>200)return null;
                if(fields.Length==3)return new[]{fields[0],fields[1],fields[2],""};
                if(fields.Length>=7){
                    int left;
                    if(!Int32.TryParse(fields[6],out left)||left<0)fields[6]="-1";
                    else fields[6]=Math.Max(0,left-(int)(age/TimeSpan.TicksPerSecond)).ToString();
                }
                if(fields.Length>=6&&!System.Text.RegularExpressions.Regex.IsMatch(fields[5],@"\A(?:[A-Za-z0-9_-]{11})?\z"))return null;
                if(fields.Length>=5)fields[4]=SafeChannel(fields[4]);
                fields[3]=""; // Ignore captions from older browser hosts.
                if(fields.Length==8&&!System.Text.RegularExpressions.Regex.IsMatch(fields[7],@"\A[a-z ]{3,40}\z"))fields[7]="";
                return fields;
            }
        }catch{}
        return null;
    }
}
public sealed class CaptionSignal : IDisposable {
    static readonly string Name=@"Local\EHKOAI_CC_"+WindowsIdentity.GetCurrent().User.Value;
    public static readonly string[] Subjects={
        "first attempt confidence","a final attempt","another retry","a close call","a boss fight","a missed dodge",
        "a risky strategy","a rare drop","an equipment upgrade","a difficult jump","speedrun timing","an ambush",
        "a teammate rescue","a puzzle solution","a wrong turn","a surprising discovery","a challenge run","running out of ammo",
        "a comeback","a lucky escape","a new personal record","a technical problem","a cooking experiment","a crafting project",
        "a song request","a story from the past","a viewer suggestion","taking a break","winning a round","losing a round",
        "a stealth approach","inventory management","resource gathering","a building project","a skill upgrade","a shopping decision",
        "a map route","a game update","a tournament","a difficult decision","a funny mistake","a scary moment"
    };
    MemoryMappedFile map;
    MemoryMappedViewAccessor view;
    public CaptionSignal(){
        map=MemoryMappedFile.CreateNew(Name,128);
        view=map.CreateViewAccessor();
    }
    public void Set(string login,IntPtr handle,int index){
        view.Write(0,0L);
        if(!System.Text.RegularExpressions.Regex.IsMatch(login??"",@"\A[a-z0-9_]{1,25}\z")||handle==IntPtr.Zero)return;
        byte[] bytes=Encoding.ASCII.GetBytes(login);
        view.Write(8,handle.ToInt64());view.Write(16,index);view.Write(20,bytes.Length);view.WriteArray(24,bytes,0,bytes.Length);
        Thread.MemoryBarrier();view.Write(0,DateTime.UtcNow.Ticks);
    }
    public void Clear(){if(view!=null)view.Write(0,0L);}
    public void Dispose(){Clear();if(view!=null)view.Dispose();view=null;if(map!=null)map.Dispose();map=null;}
    public static string[] Read(){
        try{
            using(var f=MemoryMappedFile.OpenExisting(Name,MemoryMappedFileRights.Read))
            using(var v=f.CreateViewAccessor(0,128,MemoryMappedFileAccess.Read)){
                long stamp=v.ReadInt64(0),age=DateTime.UtcNow.Ticks-stamp;
                if(age<0||age>TimeSpan.TicksPerSecond*6)return null;
                var handle=new IntPtr(v.ReadInt64(8));
                int i=v.ReadInt32(16),n=v.ReadInt32(20);
                if(n<1||n>25||!PhraseWindow.OnSelected(handle))return null;
                var bytes=new byte[n];v.ReadArray(24,bytes,0,n);
                string channel=Encoding.ASCII.GetString(bytes);
                if(!System.Text.RegularExpressions.Regex.IsMatch(channel,@"\A[a-z0-9_]{1,25}\z")||stamp!=v.ReadInt64(0))return null;
                return new[]{channel,handle.ToInt64().ToString(),i>=0&&i<Subjects.Length?Subjects[i]:""};
            }
        }catch{return null;}
    }
}
