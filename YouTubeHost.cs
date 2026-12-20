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
    public sealed class Video {public int streak=-1,level=-1,progress=-1; public bool cue; public bool focus; public int remaining=-1; public string id; public string title; public string channel; public int[] topics; public bool live; public int x; public int y;}
    public sealed class Report {public Video[] playing,kick;}
    static Video Pick(Report report,EhkoSettings cfg){
        if(!cfg.Titles||cfg.Paused||report==null||report.playing==null||report.playing.Length>12)return null;
        foreach(var item in report.playing){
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
    static string Resolve(Video video,string[] terms){
        if(video==null||video.topics==null||video.topics.Length>3)return "";
        var result=new List<string>();
        foreach(int id in video.topics){
            if(id<0||id>=terms.Length)return "";
            if(!result.Contains(terms[id]))result.Add(terms[id]);
        }
        return String.Join(",",result);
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
                    string display="";
                    try{
                        var cfg=EhkoSettings.Load();display=cfg.Display;
                        var report=json.Deserialize<Report>(Encoding.UTF8.GetString(bytes));
                        chosen=Pick(report,cfg);
                        stream=Pick(new Report{playing=report.kick},cfg);
                    }catch{}
                    string kickTopic=Resolve(stream,terms).Split(',')[0];
                    kick.Publish(display,stream==null?"":stream.title,stream!=null&&stream.focus,stream==null?-1:stream.level,stream==null?-1:stream.streak,stream==null?-1:stream.progress,kickTopic,stream!=null&&stream.cue);
                    string cues=Resolve(chosen,terms);
                    feed.Publish(chosen==null?"":chosen.title,chosen!=null&&chosen.live,display,cues,chosen==null?"":chosen.channel,chosen==null?"":chosen.id,chosen==null||chosen.live?-1:chosen.remaining);
                    var reply=Encoding.UTF8.GetBytes(json.Serialize(new {cue=stream!=null&&stream.cue,kick=stream!=null,active=chosen!=null,captions=cues.Length>0||kickTopic.Length>0}));
                    output.Write(reply.Length);output.Write(reply);output.Flush();
                }
            }
        }catch(EndOfStreamException){return 0;}catch{return 1;}
    }
}
