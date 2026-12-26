using System;
using System.IO;
using System.Net;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

public static class GameContext {
    static readonly Dictionary<string,string> verified=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase){
        // See the Steam and Wikipedia links in tests/game-sources.ps1.
        {"Stardew Valley","Restore a farm, grow crops, explore mines and befriend villagers."},
        {"Balatro","Game features include poker hands, jokers, chips, multipliers. Jokers can change the score of poker hands. Chips are multiplied by Mult to score points."},
        {"Hades","Game features include boons, escape, weapons, underworld. Divine boons can enhance attacks during an escape attempt."},
        {"Satisfactory","Game features include conveyor belts, production lines, factory, trains. Conveyor belts move parts between machines in automated production lines."},
        {"Slay the Spire","Game features include cards, relics, deck building, bosses. Players build a deck of cards and gain relics with special effects during a climb."},
        {"Factorio","Game features include transport belts, mining, automation, factories. Transport belts carry materials between factory machines."},
        {"Deep Rock Galactic","Game features include dwarves, minerals, caves, swarms. Dwarves mine minerals in caves while fighting alien swarms."},
        {"Portal 2","Game features include portals, test chambers, cubes, lasers. Redirection cubes steer lasers to solve puzzles in test chambers."},
    };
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
    };
    static readonly Dictionary<string,string> cache=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
    static readonly object gate=new object();
    static Task<string> pending;
    static string active;
    static DateTime started;
    // Only fixed gameplay concepts leave this parser, never arbitrary article text.
    static readonly string[] tags=("fishing|mining|alchemy|blacksmithing|forging|breeding|harvesting|cooking|trading|heists|lockpicking|parrying|dodging|respawning|permadeath|checkpoints|skill trees|boss fights|deck building|card combos|base defense|tower defense|train routes|supply chains|conveyor belts|production lines|resource management|city building|dungeon crawling|spellcasting|shipbuilding|terraforming|space exploration|offline progress|prestige layers|incremental|idle|deckbuilder|turn-based combat|co-op|boss battles|base-building|platforming|loot|upgrades|prestige|multiplier|factory automation|colony|settlements|dodge|swordplay|tactical|hacking|parkour|trucking|drifting|rally|zombie|survivors|crops|villagers|metroidvania|action role-playing|role-playing|open world|open-world|sandbox|survival|crafting|platformer|platform game|first-person shooter|third-person shooter|tactical shooter|shooter|battle royale|real-time strategy|turn-based|strategy|simulation|management|city-building|farming|racing|driving|puzzle|horror|stealth|adventure|fighting|sports|rhythm|deck-building|card game|roguelike|roguelite|dungeon crawler|multiplayer|cooperative|single-player|online battle arena|exploration|combat|base building|building|dragons|magic|monsters|zombies|robots|spaceships|vehicles|football|basketball|soccer|fantasy|science fiction|post-apocalyptic|medieval|pirates|bosses|unlock abilities|exploring|insectoid|subterranean|kingdom|quests|weapons|spells|dungeons|racing cars|treasure|aliens|dinosaurs|islands|trains|aircraft|puzzles|obstacles|enemies|towers|waves|jumping|climbing|escape|factory|automation").Split('|');
    static string Normal(string name){return Regex.Replace(name.ToLowerInvariant().Replace("™","").Replace("®",""),@"[\W_]+"," ").Trim();}
    public static string Extract(string game,string json){
        var row=new JavaScriptSerializer{MaxJsonLength=65536}.Deserialize<Dictionary<string,object>>(json);
        if(row==null||!row.ContainsKey("title")||!row.ContainsKey("extract")||!row.ContainsKey("type")||(string)row["type"]!="standard")return "";
        string title=Regex.Replace((string)row["title"],@" \((?:\d{4} )?video game\)$","");
        string body=(string)row["extract"];
        if(Normal(game)!=Normal(title)||String.IsNullOrEmpty(body)||!Regex.IsMatch(body,@"(?i)\b(video game|computer game|arcade game|mmorpg|(?:factory simulation|deck-building|action role-playing|puzzle-platform) game)\b"))return "";
        string known;
        return verified.TryGetValue(game,out known)?known:Mechanics(body);
    }
    static string Mechanics(string body){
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
                case "deck building": case "deck-building": mechanic="building card combinations";break;
                case "unlock abilities": if(parts.Exists(x=>x.Contains("with abilities")))continue;mechanic="unlocking abilities";break;
                case "insectoid": mechanic="insect-like characters";break;
                case "subterranean": mechanic="underground areas";break;
                case "exploring": if(parts.Contains("exploration") || parts.Exists(x=>x.StartsWith("exploring ")))continue;mechanic="exploration";break;
            }
            if(parts.Contains(mechanic))continue;
            parts.Add(mechanic);
            if(parts.Count==4)break;
        }
        return parts.Count==0?"":"Game features include "+String.Join(", ",parts)+".";
    }
    // A foreground game must have a Steam library match or an explicitly recognized executable.
    // The worker never uses a window caption, command line or path as a web search.
    static readonly Dictionary<string,string> games=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase){
        {"Revolution Idle","Revolution Idle"},{"RevolutionIdle","Revolution Idle"},
        {"cs2","Counter-Strike 2"},{"eldenring","Elden Ring"},{"minecraft","Minecraft"},{"Minecraft.Windows","Minecraft"},
        {"RobloxPlayerBeta","Roblox"},{"Terraria","Terraria"},{"Stardew Valley","Stardew Valley"},
        {"FortniteClient-Win64-Shipping","Fortnite"},{"RocketLeague","Rocket League"},{"Balatro","Balatro"},
        {"Overwatch","Overwatch 2"},{"VALORANT-Win64-Shipping","VALORANT"},{"GTA5","Grand Theft Auto V"},
        {"League of Legends","League of Legends"},{"Wow","World of Warcraft"},{"r5apex","Apex Legends"},
        {"EscapeFromTarkov","Escape from Tarkov"},{"RustClient","Rust"},{"Hades","Hades"},{"Hollow Knight","Hollow Knight"},
        {"Cyberpunk2077","Cyberpunk 2077"},{"bg3","Baldur's Gate 3"},{"bg3_dx11","Baldur's Gate 3"},
        {"SkyrimSE","The Elder Scrolls V: Skyrim"},{"Fallout4","Fallout 4"},{"Sims4","The Sims 4"},{"TS4_x64","The Sims 4"}
    };
    static string Field(string acf,string key){
        return Regex.Match(acf,"(?im)^\\s*\""+key+"\"\\s+\"([^\"\\r\\n]+)\"").Groups[1].Value;
    }
    static string SteamId(string exe){
        string path=Path.GetFullPath(exe);
        const string marker=@"\steamapps\common\";
        int split=path.LastIndexOf(marker,StringComparison.OrdinalIgnoreCase);
        if(split<0)return "";
        string[] parts=path.Substring(split+marker.Length).Split('\\');
        if(parts.Length<2 || parts[0].Length==0)return "";
        string library=path.Substring(0,split)+@"\steamapps";
        foreach(var file in Directory.EnumerateFiles(library,"appmanifest_*.acf")){
            try{
                if(new FileInfo(file).Length>512000)continue;
                string data=File.ReadAllText(file),id=Field(data,"appid");
                if(Regex.IsMatch(id,@"\A[1-9][0-9]{0,9}\z") && Path.GetFileName(file)=="appmanifest_"+id+".acf" &&
                    String.Equals(Field(data,"installdir"),parts[0],StringComparison.OrdinalIgnoreCase))return id;
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
        return "";
    }
    public static string[] SteamSummary(string id,string json){
        var root=new JavaScriptSerializer{MaxJsonLength=524288}.Deserialize<Dictionary<string,object>>(json);
        if(root==null||!root.ContainsKey(id))return null;
        var row=root[id] as Dictionary<string,object>;
        if(row==null || !row.ContainsKey("data") || !row.ContainsKey("success") || !true.Equals(row["success"]))return null;
        var data=row["data"] as Dictionary<string,object>;
        if(data==null||!data.ContainsKey("type")||!data.ContainsKey("steam_appid")||!data.ContainsKey("name")||
           (string)data["type"]!="game"||Convert.ToString(data["steam_appid"])!=id)return null;
        var name=WebUtility.HtmlDecode((string)data["name"]).Trim();
        if(name.Length>72||!Regex.IsMatch(name,@"\A[\p{L}\p{M}\p{N} .'\u2019&+!():,\-™®–]+\z")||
           Regex.IsMatch(name,@"(?i)\b(nsfw|hentai|sex|porn|nude|adult|explicit|erotic|nudity|sexual)\b|18\+"))return null;
        string body=data.ContainsKey("short_description")?Convert.ToString(data["short_description"]):"";
        if(data.ContainsKey("genres"))body+=" "+new JavaScriptSerializer().Serialize(data["genres"]);
        string known;
        return new[]{name,verified.TryGetValue(name,out known)?known:Mechanics(WebUtility.HtmlDecode(body))};
    }
    static string[] Lookup(string exe,string known){
        string id="";
        try{id=SteamId(exe);}catch{}
        string name=known,summary="";
        if(id.Length!=0){
            try{
                var req=(HttpWebRequest)WebRequest.Create("https://store.steampowered.com/api/appdetails?appids="+id+"&l=english&filters=basic,genres");
                req.UserAgent="EHKOAI/2.3 (https://github.com/echo0086/EHKOAI)";
                req.AllowAutoRedirect=false;req.Timeout=4000;req.ReadWriteTimeout=3000;
                using(var resp=(HttpWebResponse)req.GetResponse())
                using(var reader=new StreamReader(resp.GetResponseStream())){
                    var buf=new char[524288];int n=reader.ReadBlock(buf,0,buf.Length);
                    if(n==buf.Length)return null;
                    var result=SteamSummary(id,new string(buf,0,n));
                    if(result==null)return null;
                    name=result[0];summary=result[1];
                }
            }catch(WebException e){if(e.Response!=null)e.Response.Dispose();}
            catch{return null;}
        }
        if(String.IsNullOrEmpty(name))return null;
        string builtIn;
        if(local.TryGetValue(name,out builtIn))summary=summary+" "+builtIn;
        if(summary=="" && verified.TryGetValue(name,out builtIn))summary=builtIn;
        if(String.IsNullOrWhiteSpace(summary))summary=Fetch(name);
        return new[]{name,summary.Trim()};
    }
    static readonly Dictionary<string,string[]> playCache=new Dictionary<string,string[]>(StringComparer.OrdinalIgnoreCase);
    static Task<string[]> lookup;
    static string lookupPath;
    // Empty array means work is pending. Null means unrecognized.
    public static string[] Playing(string exe){
        if(String.IsNullOrEmpty(exe)||exe.StartsWith(@"\\")||Regex.IsMatch(Path.GetFileNameWithoutExtension(exe),@"(?i)(launcher|crashreport|crashhandler|anti.?cheat|unins\d*|^setup$|^steam$)"))return null;
        string known;
        if(!games.TryGetValue(Path.GetFileNameWithoutExtension(exe),out known) &&
           exe.IndexOf(@"\steamapps\common\",StringComparison.OrdinalIgnoreCase)<0)return null;
        lock(gate){
            if(lookup!=null && lookup.IsCompleted){
                if(playCache.Count>=64)playCache.Clear();
                playCache[lookupPath]=lookup.Status==TaskStatus.RanToCompletion?lookup.Result:null;
                lookup=null;
            }
            string[] hit;
            if(playCache.TryGetValue(exe,out hit))return hit;
            if(lookup==null){
                lookupPath=exe;
                lookup=Task.Run(()=>Lookup(exe,known));
            }
            return new string[0];
        }
    }
    // Only topic labels can reach either prompt. Discard biographical text.
    static readonly string[] creatorTags=("blacksmithing|bladesmithing|woodworking|metalworking|restoration|speedrunning|minecraft|fortnite|video games|gaming|gameplay|challenges|stunts|pranks|experiments|engineering|science|physics|astronomy|mathematics|technology|reviews|programming|robotics|education|history|documentaries|comedy|sketches|animation|commentary|film|music|art|photography|travel|cooking|food|sports|cars|fitness|crafts|fashion|magic|wildlife|chess|philanthropy").Split('|');
    public static string CreatorTopics(string name,string json){
        var row=new JavaScriptSerializer{MaxJsonLength=65536}.Deserialize<Dictionary<string,object>>(json);
        object title,body,type;
        if(row==null||!row.TryGetValue("type",out type)||(string)type!="standard"||
           !row.TryGetValue("title",out title)||!row.TryGetValue("extract",out body)||!(body is string)||!(title is string))return "";
        bool exact=String.Equals(Regex.Replace((string)title,@"(?i) \(YouTube(?:r| channel)\)$",""),name,StringComparison.OrdinalIgnoreCase);
        bool alias=Regex.IsMatch((string)body,@"(?i)\bYouTube channel "+Regex.Escape(name)+@"(?=[,.;!]|$)");
        if(!alias&&(!exact||!Regex.IsMatch((string)body,@"(?i)\b(?:YouTubers?|YouTube (?:channel|creator|personality|series))\b")))return "";
        var topics=new List<string>();
        string intro=(string)body;
        if(intro.Length>350)intro=intro.Substring(0,350);
        intro=Regex.Replace(intro,@"(?i)\bengineers?\b","engineering");
        foreach(var tag in creatorTags){
            if(Regex.IsMatch(intro,@"(?i)\b"+tag+@"\b"))topics.Add(tag);
            if(topics.Count==3)break;
        }
        return String.Join(", ",topics);
    }
    static string Fetch(string game,bool creator=false){
        Uri redirect=null;
        foreach(string suffix in (creator?new[]{"","_(YouTuber)"}:new[]{"","_(video_game)"})){
            try{
                var request=(HttpWebRequest)WebRequest.Create(redirect??new Uri("https://en.wikipedia.org/api/rest_v1/page/summary/"+Uri.EscapeDataString(game.Replace(' ','_'))+suffix));
                request.UserAgent="EHKOAI/2.3.4 (https://github.com/echo0086/EHKOAI)";
                request.AllowAutoRedirect=false;request.Timeout=3500;request.ReadWriteTimeout=2500;
                using(var response=(HttpWebResponse)request.GetResponse())
                using(var reader=new StreamReader(response.GetResponseStream())){
                    if(creator&&suffix==""&&(int)response.StatusCode>=300&&(int)response.StatusCode<400){
                        Uri target;
                        if(Uri.TryCreate(request.RequestUri,response.Headers["Location"],out target)&&target.AbsoluteUri.StartsWith("https://en.wikipedia.org/api/rest_v1/page/summary/",StringComparison.Ordinal))redirect=target;
                        continue;
                    }
                    if(response.StatusCode!=HttpStatusCode.OK||response.ContentLength>65536)continue;
                    var buf=new char[65536];int n=reader.ReadBlock(buf,0,buf.Length);
                    if(n==buf.Length)continue;
                    string result=creator?CreatorTopics(game,new string(buf,0,n)):Extract(game,new string(buf,0,n));
                    if(result!="")return result;
                }
            }catch(WebException ex){if(ex.Response==null)return "";using(var r=ex.Response as HttpWebResponse){if(r==null||r.StatusCode!=HttpStatusCode.NotFound)return "";}}
            catch{return "";}
        }
        return "";
    }
    // null means a lookup is in flight. An empty result allows normal generation.
    public static string Get(string game){return LookupSummary(game,false);}
    public static string Creator(string name){
        if(String.IsNullOrWhiteSpace(name)||name.Length>60||!Regex.IsMatch(name,@"^[\p{L}\p{N}]"))return "";
        return LookupSummary(name,true);
    }
    static string LookupSummary(string game,bool creator){
        if(String.IsNullOrWhiteSpace(game)||game.Length>72)return "";
        string result;
        if(!creator&&(verified.TryGetValue(game,out result)||local.TryGetValue(game,out result)))return result;
        string key=(creator?"creator:":"game:")+game;
        lock(gate){
            if(pending!=null && pending.IsCompleted){
                if(cache.Count>=128)cache.Clear();
                cache[active]=pending.Status==TaskStatus.RanToCompletion?pending.Result:"";
                pending=null;
            }
            if(cache.TryGetValue(key,out result))return result;
            if(pending==null){
                active=key;started=DateTime.UtcNow;
                pending=Task.Run(()=>Fetch(game,creator));
            }
            return (DateTime.UtcNow-started).TotalSeconds<7?null:"";
        }
    }
}
