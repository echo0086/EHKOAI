using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using System.Drawing;
using System.Runtime.InteropServices;
class YouTubeHost {
    const string Origin="chrome-extension://dknjjgkckadeajchlplicmgkmohgocdn/";
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    // These property names match the Chrome native messaging payload.
    public sealed class Video {
        public int streak=-1,level=-1,progress=-1,remaining=-1;
        public int chat=-1;
        public bool focus {get;set;}
        public string id {get;set;}
        public string title {get;set;}
        public string channel {get;set;}
        public bool live {get;set;}
        public int x {get;set;}
        public int y {get;set;}
    }
    public sealed class Report {
        public Video[] playing {get;set;}
        public Video[] kick {get;set;}
    }
    static Video Pick(Video[] items,EhkoSettings cfg){
        if(!cfg.Titles||cfg.Paused||items==null||items.Length>12)return null;
        foreach(var item in items){
            if(item==null||String.IsNullOrWhiteSpace(item.title)||item.title.Length>200||
               Regex.IsMatch(item.title,@"[\p{Cc}\p{Cf}]|porn|nsfw|xxx|18\s*\+|adult only|erotic|nudity|onlyfans|sexual|private video|members only|unlisted",RegexOptions.IgnoreCase))continue;
            if(Math.Abs((long)item.x)>100000||Math.Abs((long)item.y)>100000)continue;
            var point=new Point(item.x,item.y);
            var screen=Screen.FromPoint(point);
            if(screen.Bounds.Contains(point)&&PhraseWindow.Matches(cfg.Display,screen.DeviceName,screen.Primary))return item;
        }
        return null;
    }
    static string[] Catalog(){
        using(var reader=new StreamReader(typeof(YouTubeHost).Assembly.GetManifestResourceStream("topics.js"))){
            string s=reader.ReadToEnd().Trim();
            return new JavaScriptSerializer().Deserialize<string[]>(s.Substring(s.IndexOf('[')).TrimEnd(';'));
        }
    }
    static int Main(string[] args){
        if(args.Length==0||args[0]!=Origin)return 1;
        try{
            try{SetProcessDpiAwarenessContext(new IntPtr(-1));}catch{}
            var terms=Catalog();
            var json=new JavaScriptSerializer{MaxJsonLength=32768,RecursionLimit=5};
            using(var input=new BinaryReader(Console.OpenStandardInput()))
            using(var output=new BinaryWriter(Console.OpenStandardOutput()))
            using(var kick=new KickView())
            using(var feed=new YouTubeInput()){
                while(true){
                    int n=input.ReadInt32();
                    if(n<=0||n>32768)return 1;
                    var bytes=input.ReadBytes(n);if(bytes.Length!=n)return 1;
                    Video chosen=null,stream=null;
                    string display="";bool ai=false;
                    try{
                        var cfg=EhkoSettings.Load();display=cfg.Display;ai=cfg.AI;
                        var report=json.Deserialize<Report>(Encoding.UTF8.GetString(bytes));
                        chosen=Pick(report.playing,cfg);
                        stream=Pick(report.kick,cfg);
                    }catch{}
                    kick.Publish(display,stream==null?"":stream.title,stream!=null&&stream.focus,stream==null?-1:stream.level,stream==null?-1:stream.streak,stream==null?-1:stream.progress);
                    bool shared=chosen!=null&&chosen.live&&ai&&YouTubeInput.SharedLive(chosen.channel);
                    string chat=shared&&chosen.chat>=0&&chosen.chat<terms.Length?terms[chosen.chat]:"";
                    feed.Publish(chosen==null?"":chosen.title,chosen!=null&&chosen.live,display,"",chosen==null?"":chosen.channel,chosen==null?"":chosen.id,chosen==null||chosen.live?-1:chosen.remaining,chat);
                    var reply=Encoding.UTF8.GetBytes(json.Serialize(new {kick=stream!=null,active=chosen!=null,chatId=shared?chosen.id:""}));
                    output.Write(reply.Length);output.Write(reply);output.Flush();
                }
            }
        }catch(EndOfStreamException){return 0;}catch{return 1;}
    }
}
