using System;
using System.IO;
using System.Net;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

public static class GameContext {
    static readonly Dictionary<string,string> local=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase){
        {"Just Chatting","The streamer talks with viewers, reacts to stories and follows chat tangents."},
        {"IRL","A live outing where chat tags along for real-world encounters."},
        {"Art","An artist builds a piece through sketching, color choices and revisions."},
        {"Music","Live performances, song requests, instruments and improvisation."},
        {"Food & Drink","Cooking, testing recipes and judging the results."},
        {"Makers & Crafting","Building handmade projects with tools, materials and trial and error."},
        {"Science & Technology","Experiments, demonstrations and technical problem solving."},
        {"Software and Game Development","Writing code, testing prototypes and chasing bugs."},
        {"Special Events","Live coverage of a scheduled community event."},
        {"Travel & Outdoors","Exploring places, scenery and local culture with viewers."},
        {"Sports","Watching or playing sports, with tactics, scoring and commentary."},
        {"Fitness & Health","Workouts, exercise routines and training goals."},
        {"Talk Shows & Podcasts","Hosts and guests discuss stories and take questions."},
        {"ASMR","Soft sounds, quiet voices and relaxing sensory triggers."},
        {"Chess","Two players trade pieces, set traps and try to checkmate the opposing king."},
        {"Revolution Idle","Spinning circles earn multipliers, upgrades and prestige resets for bigger numbers."},
        {"Minecraft","Mine blocks, craft tools, build shelters and survive nighttime mobs."},
        {"Elden Ring","Explore the Lands Between, spend runes on upgrades and dodge punishing bosses."},
        {"Fortnite","Scavenge loot, avoid a shrinking storm and compete to be the last player standing."},
        {"League of Legends","Two teams farm lanes, contest objectives and try to destroy the enemy Nexus."},
        {"Counter-Strike 2","Teams manage a round economy and battle to plant or defuse a bomb."},
        {"VALORANT","Agents combine tactical abilities and precise aim to plant or defuse the Spike."},
        {"Grand Theft Auto V","Open-world driving, heists and chaotic escapes around Los Santos."},
        {"World of Warcraft","Adventurers level characters, collect gear and team up for dungeons and raids."},
        {"Escape from Tarkov","Search for loot and reach extraction before losing your equipment."},
        {"Rust","Gather resources and fortify a base against raids in a survival sandbox."},
        {"Dead by Daylight","Four survivors repair generators and evade a killer to escape."},
        {"Rocket League","Rocket-powered cars play soccer with aerial shots and dramatic saves."},
        {"Apex Legends","Squads use distinct character abilities and loot to survive a closing ring."},
        {"Stardew Valley","Restore a farm, grow crops, explore mines and befriend villagers."}
    };
    static readonly Dictionary<string,string> cache=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
    static readonly object gate=new object();
    static Task<string> pending;
    static string active;
    static DateTime started;
    // Only fixed gameplay concepts leave this parser, never arbitrary article text.
    static readonly string[] tags=("metroidvania|action role-playing|role-playing|open world|open-world|sandbox|survival|crafting|platformer|platform game|first-person shooter|third-person shooter|tactical shooter|shooter|battle royale|real-time strategy|turn-based|strategy|tower defense|simulation|management|city-building|farming|racing|driving|puzzle|horror|stealth|adventure|fighting|sports|rhythm|deck-building|card game|roguelike|roguelite|dungeon crawler|multiplayer|cooperative|single-player|online battle arena|space exploration|exploration|combat|base building|resource management|building|fishing|mining|trading|dragons|magic|monsters|zombies|robots|spaceships|vehicles|football|basketball|soccer|fantasy|science fiction|post-apocalyptic|medieval|pirates|bosses|unlock abilities|exploring|insectoid|subterranean|kingdom|quests|weapons|spells|dungeons|racing cars|treasure|aliens|dinosaurs|islands|trains|aircraft|puzzles|obstacles|enemies|towers|waves|jumping|climbing|escape|factory|automation").Split('|');
    static string Normal(string name){return Regex.Replace(name.ToLowerInvariant().Replace("™","").Replace("®",""),@"[\W_]+"," ").Trim();}
    public static string Extract(string game,string json){
        var row=new JavaScriptSerializer{MaxJsonLength=65536}.Deserialize<Dictionary<string,object>>(json);
        if(row==null||!row.ContainsKey("title")||!row.ContainsKey("extract")||!row.ContainsKey("type")||(string)row["type"]!="standard")return "";
        string title=Regex.Replace((string)row["title"],@" \((?:\d{4} )?video game\)$","");
        string body=(string)row["extract"];
        if(Normal(game)!=Normal(title)||String.IsNullOrEmpty(body)||!Regex.IsMatch(body,@"(?i)\b(video game|computer game|arcade game|mmorpg)\b"))return "";
        var parts=new List<string>();
        foreach(var tag in tags){
            if(!Regex.IsMatch(body,@"\b"+Regex.Escape(tag)+@"\b",RegexOptions.IgnoreCase))continue;
            if(parts.Exists(x=>x.Replace('-',' ').Contains(tag.Replace('-',' '))))continue;
            string mechanic=tag;
            switch(tag){
                case "metroidvania": mechanic="exploring connected areas and unlocking new paths with abilities";break;
                case "roguelike": case "roguelite": mechanic="repeated runs through changing challenges";break;
                case "battle royale": mechanic="competing to be the last survivor";break;
                case "tower defense": mechanic="placing defenses against waves of enemies";break;
                case "deck-building": mechanic="building card combinations";break;
                case "unlock abilities": if(parts.Exists(x=>x.Contains("with abilities")))continue;mechanic="unlocking abilities";break;
                case "insectoid": mechanic="insect-like characters";break;
                case "subterranean": mechanic="underground areas";break;
                case "exploring": if(parts.Contains("exploration") || parts.Exists(x=>x.StartsWith("exploring ")))continue;mechanic="exploration";break;
            }
            parts.Add(mechanic);
            if(parts.Count==4)break;
        }
        return parts.Count==0?"":"Game features include "+String.Join(", ",parts)+".";
    }
    static string Fetch(string game){
        foreach(string suffix in new[]{"","_(video_game)"}){
            try{
                var request=(HttpWebRequest)WebRequest.Create("https://en.wikipedia.org/api/rest_v1/page/summary/"+Uri.EscapeDataString(game.Replace(' ','_'))+suffix);
                request.UserAgent="EHKOAI/2.2 (Windows desktop game context; local personal use)";
                request.AllowAutoRedirect=false;request.Timeout=3500;request.ReadWriteTimeout=2500;
                using(var response=(HttpWebResponse)request.GetResponse())
                using(var reader=new StreamReader(response.GetResponseStream())){
                    if(response.StatusCode!=HttpStatusCode.OK||response.ContentLength>65536)continue;
                    var buf=new char[65536];int n=reader.ReadBlock(buf,0,buf.Length);
                    if(n==buf.Length)continue;
                    string result=Extract(game,new string(buf,0,n));
                    if(result!="")return result;
                }
            }catch(WebException ex){if(ex.Response==null)return "";using(var r=ex.Response as HttpWebResponse){if(r==null||r.StatusCode!=HttpStatusCode.NotFound)return "";}}
            catch{return "";}
        }
        return "";
    }
    // null means a lookup is in flight. An empty result allows normal generation.
    public static string Get(string game){
        if(String.IsNullOrWhiteSpace(game)||game.Length>72)return "";
        string result;
        if(local.TryGetValue(game,out result))return result;
        lock(gate){
            if(pending!=null && pending.IsCompleted){
                if(cache.Count>=128)cache.Clear();
                cache[active]=pending.Status==TaskStatus.RanToCompletion?pending.Result:"";
                pending=null;
            }
            if(cache.TryGetValue(game,out result))return result;
            if(pending==null){
                active=game;started=DateTime.UtcNow;
                pending=Task.Run(()=>Fetch(game));
            }
            return (DateTime.UtcNow-started).TotalSeconds<7?null:"";
        }
    }
}
