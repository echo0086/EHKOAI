using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Text.RegularExpressions;

// Public chat only. Each accepted message becomes a timestamp and category bits.
// No speaker identity, message, token, hash or example is saved.
internal sealed class ChatSummary
{
    const int Limit = 121;
    static readonly long Window = Stopwatch.Frequency * 600L;
    readonly Func<long> clock;
    readonly object gate = new object();
    // Per-session style prior. Older reactions decay without retaining chat text.
    readonly double[] affinity=new double[3];
    internal int LearnedStyle(){
        lock(gate){
            int best=0;
            for(int i=1;i<3;i++)if(affinity[i]>affinity[best])best=i;
            return affinity[best]>=4 ? best : -1;
        }
    }
    readonly Queue<Sample> recent = new Queue<Sample>(Limit);
    sealed class Sample {
        internal long At;
        internal int Count,Reactions;
        internal int[] Topics=new int[Labels.Length],Moods=new int[MoodMasks.Length],Details=new int[Cues.Length];
        internal Dictionary<int,int> Terms=new Dictionary<int,int>();
    }
    Sample latest;
    // Canonical terms only, deduplicated within each message. No free-form input.
    static readonly string[] Vocabulary=(
        "pizza pineapple pepperoni burger sandwich tacos sushi ramen steak chicken soup pasta cheese sauce spicy garlic breakfast dinner lunch dessert cake cooking recipe bread baking snack coffee tea chocolate cookies food "+
        "cat dog puppy kitten hamster bird fish horse duck frog turtle shark rabbit dragon dinosaur panda bear animal pet rescue shelter zoo aquarium jungle garden flower tree forest island beach mountain moon ocean weather snow rain storm thunder sunset holiday birthday halloween christmas "+
        "racing drift engine tire wheel track lap pitstop speed turbo boost fuel crash driving truck bike car flight plane rocket space planet gravity physics launch landing orbit spaceship alien robot science experiment math puzzle trivia quiz answer mystery story ending lore villain hero character plot twist spoiler finale movie anime season episode trailer cinema show costume cosplay convention comic book manga art drawing painting sketch animation color design pixel tattoo fashion outfit hat hair beard chair desk setup keyboard headphones microphone lighting camera hardware laptop monitor computer graphics processor memory cooling temperature performance upgrade settings controller button battery internet connection server outage update bug glitch error queue matchmaking lobby region ping lag "+
        "farm farming fishing mining crafting building house base castle village road bridge tunnel portal factory conveyor automation power energy water storage chest inventory resources diamond gold iron copper ore wood stone fire lava ice poison damage health healing shield sword bow spear axe hammer weapon armor helmet ring magic wizard spell summon build ability level class stamina cooldown crit combo aim accuracy recoil sniper reload grenade smoke bomb plant defuse jump dodge roll parry boss enemy monster dungeon raid quest map objective mission checkpoint path route cave secret door key treasure loot reward drop shop economy coins trade trading price skin cosmetics mount event tournament team round rank ranked champion score streak clutch overtime comeback loss win victory defeat record challenge speedrun practice tutorial rules mod multiplayer hardcore survival sandbox creative difficulty seed reset grind prestige strategy tactics ban draft pick support tank position rotation teammate solo duo trio squad camping spawn respawn zone circle fight battle battlepass patch buff nerf expansion release beta demo console mobile "+
        "chess opening gambit pawn knight queen rook king checkmate card deck draw hand board dice tabletop football soccer basketball hockey baseball sport match goal penalty referee coach playoffs final music playlist song piano guitar drum rhythm remix karaoke dance concert band album sound voice audio volume subtitles language accent joke pun meme emote clip replay highlight prediction poll vote voting debate theory idea suggestion advice travel vacation school homework sleep nap workout gym marathon charity milestone celebration community schedule stream video reaction horror jumpscare ghost zombie vampire skeleton nostalgia classic retro remake sequel review rating ranking tier tierlist phase timing first attempt last second rare legendary royale world personal best soul dark kingdom shadow run hidden entrance weak point fast new plus skill cold frozen giant ancient golden silver black smith forge steel blade grade heat treatment pattern weld pickaxe mob redstone split save load late early end high ground critical hit bar potion break scare chat frame rate notes mouse sensitivity leader hunt creation main side arc supply fresh baked cream hot deep rock galactic elden grand theft auto hollow league counter strike escape tarkov"
    ).Split(' ');
    static readonly Dictionary<string,int> Lexicon=BuildLexicon();
    static Dictionary<string,int> BuildLexicon(){
        var dict=new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);
        if(Vocabulary.Length>=Radix)throw new InvalidOperationException("Vocabulary limit");
        for(int i=0;i<Vocabulary.Length;i++)if(!dict.ContainsKey(Vocabulary[i]))dict[Vocabulary[i]]=i;
        dict.Remove("emote");
        return dict;
    }
    static readonly Regex InlineEmote=new Regex(@"\[emote:[^\]\r\n]*\]|:[a-z0-9_+-]{2,64}:",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);
    static readonly Regex Token=new Regex(@"\b[a-zA-Z]{3,18}\b");
    // Encode up to three adjacent vocabulary IDs, never the original message.
    static readonly HashSet<string> Modifiers=new HashSet<string>("first last second new plus late early high fast main side best personal weak fresh black deep dark grand chat world end hot last".Split(' '));
    const int Radix=1024;
    static readonly Regex Gap=new Regex(@"\A[ \t-]+\z");
    static string Term(int code){
        string result=Vocabulary[code%Radix-1];
        while((code/=Radix)>0)result=Vocabulary[code%Radix-1]+" "+result;
        return result;
    }
    sealed class Mention{
        internal int Count,Fresh,Age;
        internal long Rank(int id){return (long)Fresh*(id>=Radix*Radix?150:id>=Radix?125:100);}
        internal string Describe(string term){
            return term+" ("+Count+", "+(Age<10?"now":Age<60?Age+"s ago":Age/60+"m ago")+")";
        }
    }
    static List<int> Concepts(string line){
        var found=new List<int>(15);
        int prior=0,pair=0,end=-1,seen=0;
        foreach(Match m in Token.Matches(line)){
            if(++seen>40)break;
            if(end<0||!Gap.IsMatch(line.Substring(end,m.Index-end))){prior=pair=0;}
            end=m.Index+m.Length;
            int id;string word=m.Value;
            if(!Lexicon.TryGetValue(word,out id)&&
                !(word.EndsWith("s",StringComparison.OrdinalIgnoreCase)&&Lexicon.TryGetValue(word.Substring(0,word.Length-1),out id))){
                prior=pair=0;continue;
            }
            id++;
            if(!found.Contains(id) && !Modifiers.Contains(Vocabulary[id-1]))found.Add(id);
            if(prior!=0 && prior!=id){
                int triple=pair*Radix+id;
                if(pair!=0 && pair/Radix!=id && !found.Contains(triple))found.Add(triple);
                pair=prior*Radix+id;
                if(!found.Contains(pair))found.Add(pair);
            }else pair=0;
            prior=id;
            if(found.Count>=16)break;
        }
        return found;
    }
    // Only aggregate these fixed intents. Never retain a viewer's words.
    static readonly Regex[] Cues={
        MatchWords("dodge|roll through|roll into|roll away|i frames|iframes"),
        MatchWords("parry|perfect block|counterattack|counter attack"),
        MatchWords("heal|use a potion|drink the flask|use your flask|medkit|pop a shield"),
        MatchWords("second phase|phase two|phase 2|next phase"),
        MatchWords("one hp|1hp|1 hp|one health|sliver of health"),
        MatchWords("weapon build|weapon stats|what weapon|which weapon|weapon upgrades?|what gun|what sword|sword build"),
        MatchWords("skill tree|skill points?|respec|level up|stat allocation"),
        MatchWords("drop rates?|drop chance|odds of|rng|rare drops?"),
        MatchWords("personal best|world record|record pace|pb pace|new pb"),
        MatchWords("time save|time loss|gold split|splits|lost time|saved time"),
        MatchWords("take the shortcut|secret route|faster route|skip this|new route|wrong way"),
        MatchWords("save the game|save your game|save point|checkpoint|autosave|quick save"),
        MatchWords("reload|out of ammo|low ammo|no ammo"),
        MatchWords("flank|behind you|check your six|on your left|on your right"),
        MatchWords("revive|res your|rez your|pick him up|pick her up|reviving"),
        MatchWords("rank up|promotion game|ranked points|lost elo|gained elo|elo hell"),
        MatchWords("patch notes?|nerfed|buffed|balance changes?|new patch"),
        MatchWords("instant replay|clip that|clip this|clip it|someone clip|anyone clip"),
        MatchWords("mic is low|mic too quiet|mic is quiet|turn up the mic|mic up|can barely hear you|can t hear you|too quiet"),
        MatchWords("too loud|turn it down|turn down the music|music down|lower the volume"),
        MatchWords("mic muted|mic is muted|you re muted|muted mic|unmute|no mic"),
        MatchWords("audio delay|out of sync|audio desync|sound delay|audio lag"),
        MatchWords("buffering|stream froze|stream frozen|dropped frames|frame drops|stream lag"),
        MatchWords("song name|what song|track id|what track|name of the song|what s this song"),
        MatchWords("playlist link|share the playlist|what playlist|spotify playlist"),
        MatchWords("next stream|stream tomorrow|live tomorrow|going live again"),
        MatchWords("one more run|one more round|run it back|go again|another attempt"),
        MatchWords("first time here|first time watching|new here|first stream here"),
        MatchWords("welcome raiders|raid hype|thanks for the raid|welcome in raiders"),
        MatchWords("pet the dog|pet the cat|dog cam|cat cam|pet cam|show the cat|show the dog"),
        MatchWords("hydrate|drink water|water break|stay hydrated"),
        MatchWords("quench|quenching|heat treat|heat treatment|tempering"),
        MatchWords("damascus|pattern weld|fold the steel|steel layers"),
        MatchWords("redstone|mob farm|iron farm|auto farm|automatic farm"),
        MatchWords("graphics settings|what settings|sensitivity|mouse dpi|field of view"),
        MatchWords("new game plus|hard mode|higher difficulty|easy mode|difficulty setting"),
        MatchWords("what game|which game|game name|name of (?:this|the) game|what are you playing|what s the game"),
        MatchWords("how much (?:does|is) (?:the|this) game|game price|is (?:it|this) free to play|free to play|on sale"),
        MatchWords("release date|when (?:is|does) (?:it|this|the game) (?:coming out|out|release|launch)|launch date"),
        MatchWords("cross ?play|cross platform|on xbox|on playstation|on ps5|on switch|pc only"),
        MatchWords("can (?:i|we) join|how (?:can|do) (?:i|we) join|open lobby|playing with viewers"),
        MatchWords("how long have you been live|how long (?:is|has) the stream|stream uptime|when did you start streaming today"),
        MatchWords("vod link|where (?:is|are) the vods?|save the vod|watch the replay|where can i rewatch"),
        MatchWords("channel points|point redemption|redeem points|points reward"),
        MatchWords("start a prediction|prediction payout|pay out the prediction|who won the prediction"),
        MatchWords("what (?:mouse|keyboard|headset)|which (?:mouse|keyboard|headset)|mechanical keyboard|mouse model"),
        MatchWords("what (?:gpu|cpu|graphics card)|pc specs|which (?:gpu|cpu)|how much ram"),
        MatchWords("what mods?|which mods?|mod ?pack|mod list|mods are you using"),
        MatchWords("world seed|what seed|share the seed|map seed"),
        MatchWords("fast travel|waypoint|teleport back|unlock the map"),
        MatchWords("where (?:is|s) the key|locked door|secret entrance|hidden passage"),
        MatchWords("inventory (?:is )?full|out of space|stash space|clear your inventory|inventory management"),
        MatchWords("friendly fire|team kill|teamkill|hit your teammate"),
        MatchWords("spawn camp(?:ing)?|spawn trap|bad spawn|spawn points?"),
        MatchWords("how (?:do|can) (?:i|you) craft|crafting recipe|what materials|crafting materials"),
        MatchWords("which ending|good ending|bad ending|true ending|secret ending|alternate endings?"),
        MatchWords("speedrun category|any ?percent|glitchless|all bosses run"),
        MatchWords("where (?:do|can) (?:i|you) (?:farm|get|find) (?:it|that|this)|farm spots?|farming route|best place to farm"),
        MatchWords("weak (?:point|spot)|weak (?:to|against)|elemental weakness|boss weakness"),
        MatchWords("attack pattern|attack cycle|boss tells?|telegraphed attack"),
        MatchWords("what steel|which steel|steel grade|high carbon steel|tool steel"),
        MatchWords("forge temp(?:erature)?|how hot is the forge|welding heat|forging temperature"),
        MatchWords("grind angle|bevel angle|edge geometry|sharpening angle")
    };
    static readonly int[] Parents={9,9,9,11,19,8,8,10,9,9,9,9,9,9,9,9,9,6,4,4,4,4,5,2,13,3,12,17,17,18,18,7,7,9,8,9,18,18,18,18,18,18,18,18,18,8,8,8,9,9,9,9,9,9,9,9,9,10,11,11,7,7,7};

    internal ChatSummary() : this(Stopwatch.GetTimestamp) {}
    internal ChatSummary(Func<long> ticks) { clock = ticks; }

    static Regex MatchWords(string words)
    {
        return new Regex(@"\b(?:" + words + @")\b",
            RegexOptions.CultureInvariant | RegexOptions.IgnoreCase);
    }
    static readonly Regex Excluded = new Regex(
        @"(?<!\S)(?:[!#]\S*|[^\s@]*@\S*|(?:https?://|www\.)\S*|[a-z0-9-]+\.[a-z]{2,}\S*)",
        RegexOptions.CultureInvariant | RegexOptions.IgnoreCase);
    static readonly Regex Content = new Regex(@"[\p{L}\p{N}]|🎉|👏|😂|🤣|🔥|🏆|😱|😬|😡|😤|☕|💜|😌|💀|😮|😲|🤔|\?\?\?");
    static readonly Regex Question = MatchWords("how|what|where|when|why|which|who|can we|could you|anyone know");
    static readonly Regex Boss = MatchWords("boss|bosses|bossfight");
    static readonly Regex Win = MatchWords("won|we win|we did it|victory|defeated|beat the|beat that|cleared|boss down|boss is down|boss win");
    static readonly Regex Negative = MatchWords("didn t|did not|not|never|don t|haven t|can t|if|almost|wish|hope|lost|lose|no|couldn t");
    static readonly Regex NextRun = MatchWords("next run|another run|one more run|new run|next round|next attempt|run again|run it back");
    static readonly Regex Cheer = MatchWords("gg+|ggs|ggwp|pog+|pogchamp|poggers|let s go+|lets go+|letsg[o]+|hype|woo+|congrats|congratulations|well played|nice job|clutch|huge win");
    static readonly Regex Laugh = MatchWords("lo+l+|lmao+|rofl|haha(?:ha)*|hehe(?:he)*|kekw|lul+|omegalul|hilarious|that was funny|icant|lmaooo+|wheezing|pepelaugh");
    static readonly Regex Tense = MatchWords("monkas|monkaw|peeposhy|sweating|nervous|hold your breath|one hp|1 hp|1hp|so tense|don t die|scared|panic|heart attack|noooo+|clenching|stressful");
    static readonly Regex Cozy = MatchWords("cozy|cosy|vibing|vibes|chilling|so chill|relaxing|wholesome|comfy|soothing|chill stream|good vibes|peepohappy");
    static readonly Regex Frustrated = MatchWords("tilted|tilting|rage|frustrating|rigged|so unfair|malding|unlucky|bruh|scammed|pain|facepalm|not again|despair");
    static readonly Regex Audio = MatchWords("mic|microphone|volume|muted|no sound|audio|can t hear|too loud|too quiet");
    static readonly Regex Video = MatchWords("buffering|lagging|laggy|frame drops|dropped frames|stream froze|stream frozen|stream lag|stream down|video quality");
    static readonly Regex Music = MatchWords("song|songs|soundtrack|playlist|music|track name|song name");
    static readonly Regex Strategy = MatchWords("strat|strats|strategy|tactics|rotation|dodge|parry|speedrun|shortcut|combo|positioning");
    static readonly Regex Gear = MatchWords("loadout|builds|your build|gear|equipment|upgrades|armor|armour|stats|skill tree|perks");
    static readonly Regex Loot = MatchWords("loot|legendary drop|rare drop|drop rate|rewards|treasure chest|rare item");
    static readonly Regex Greeting = MatchWords("hello|hiya|hi chat|hey chat|welcome|welcome back|good morning|good evening|howdy|first time here");
    static readonly Regex Schedule = MatchWords("next stream|stream schedule|going live|stream tomorrow|live tomorrow|next time you stream");
    static readonly Regex Retry = MatchWords("try again|nice try|so close|next time|you got this|keep going|almost had it|don t give up");
    static readonly Regex Craft = MatchWords("anvil|forging|forge|blacksmithing|bladesmithing|quenching|heat treat|damascus steel|hammering");
    static readonly Regex Clip = MatchWords("clip that|clip it|clipped|anyone clip|someone clip|replay that");

    // Labels are fixed predicates, never derived from user-supplied strings.
    static readonly string[] Labels = {
        "celebrating a boss win", "asking about the next run", "asking about the music",
        "asking about the stream schedule", "discussing the stream audio", "reporting playback issues",
        "asking for a clip or replay", "talking about blacksmithing", "discussing gear and upgrades",
        "comparing strategies", "talking about loot", "discussing the boss fight",
        "talking about another run", "talking about the music", "encouraging the streamer",
        "laughing along", "cheering", "exchanging greetings", "making stream requests",
        "on the edge of their seats", "settling in for a cozy stream", "feeling frustrated",
        "surprised","confused","feeling nostalgic","debating a choice","impressed","feeling impatient",
        "discussing a recurring topic"
    };

    static readonly Regex[] Reactions={
        MatchWords("no way|wait what|omg|did that just happen|shocked|unexpected|plot twist|holy moly|surprised|aintnoway|woah|whoa"),
        MatchWords("confused|what happened|what is happening|i m lost|i don t get it|huh+|clueless|makes no sense|what did i miss"),
        MatchWords("nostalgia|nostalgic|childhood|good old days|takes me back|back in the day|i remember|old school|throwback"),
        MatchWords("disagree|i vote|my vote|unpopular opinion|hot take|change my mind|hear me out|team red|team blue|better than|overrated|underrated"),
        MatchWords("impressive|incredible|insane|amazing|clean|genius|beautiful|masterclass|what a play|goated|nailed it|legend"),
        MatchWords("hurry up|taking forever|still waiting|any day now|finally|about time|skip it|when does it start|waiting room")
    };
    static int Classify(string text)
    {
        bool q = text.IndexOf('?') >= 0 || Question.IsMatch(text);
        bool boss = Boss.IsMatch(text);
        bool win = boss && !q && Win.IsMatch(text) && !Negative.IsMatch(text);
        bool run = NextRun.IsMatch(text), music = Music.IsMatch(text);
        bool schedule = q && Schedule.IsMatch(text);
        bool[] signals = {
            win, q && run, q && music, schedule, Audio.IsMatch(text), Video.IsMatch(text),
            Clip.IsMatch(text), Craft.IsMatch(text), Gear.IsMatch(text), Strategy.IsMatch(text),
            Loot.IsMatch(text), boss && !win, run && !q, music && !q, Retry.IsMatch(text),
            Laugh.IsMatch(text) || text.Contains("😂") || text.Contains("🤣"),
            !win && (Cheer.IsMatch(text) || text.Contains("🎉") || text.Contains("👏") || text.Contains("🏆") || text.Contains("🔥")),
            Greeting.IsMatch(text), false, // Slot 18 is only selected by a repeated specific request.
            Tense.IsMatch(text)||text.Contains("😱")||text.Contains("😬"),
            Cozy.IsMatch(text)||text.Contains("☕")||text.Contains("💜")||text.Contains("😌"),
            Frustrated.IsMatch(text)||text.Contains("😡")||text.Contains("😤")
        };
        int bits = 0;
        for (int i = 0; i < signals.Length; i++) if (signals[i]) bits |= 1 << i;
        for(int i=0;i<Reactions.Length;i++)if(Reactions[i].IsMatch(text))bits|=1<<(22+i);
        if(text.Contains("😮")||text.Contains("😲"))bits|=1<<22;
        if(text.Contains("🤔"))bits|=1<<23;
        return bits;
    }
    void Expire(long now)
    {
        while (recent.Count > 0 && now - recent.Peek().At >= Window) recent.Dequeue();
    }
    // Only aggregate counters and catalog labels survive a sample.
    internal sealed class Stats {
        public int? viewers{get;set;}
        public string started{get;set;}
        public string topic{get;set;}
        public long sampled{get;set;}
        public string game{get;set;}
        internal static string Topic(string title){
            return Regex.Match(title??"",@"\b(ranked|tournament|speedrun|hardcore|crafting|challenge|survival|chess|racing|quest|raid|boss|finale|fishing|cooking|practice|multiplayer|solo|duo|squad|grind|news|debate|review|reaction|music|trailer|update)\b",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant).Value.ToLowerInvariant();
        }
    }
    internal sealed class Pulse {
        internal int Score,Rate,Kind;
        internal long Stamp;
        internal string Topic="",History="",Audience="Viewers —",Uptime="Uptime —";
        internal string Display(string hints,string caption,string mood){
            bool named=!String.IsNullOrEmpty(hints), cc=!String.IsNullOrEmpty(caption);
            string confidence=named&&cc?"High":named||cc?"Medium":"Low";
            return Audience+"   ·   "+Uptime+"   ·   "+mood+"   ·   "+Rate+" msgs/min\n"+
                "Hype "+Score+"/100   ·   AI confidence "+confidence+(Topic==""?"":"   ·   Title topic "+Topic)+"\n"+
                "Recent   "+(History==""?"Listening for changes":History);
        }
    }
    internal Stats Meta{get;set;}
    string priorGame="",previousEvent="",lastEvent="";
    int lastAudience=-1,kind;
    long stamp;
    bool elevated;
    internal Pulse Measure(string game,DateTime utc){
        var p=new Pulse();int count=0,baseline=0,reactions=0;
        lock(gate){
            long now=clock();
            foreach(var s in recent){
                long age=(now-s.At)/Stopwatch.Frequency;
                if(age<60)p.Rate+=s.Count;
                if(age<20){count+=s.Count;reactions+=s.Reactions;}
                else if(age<100)baseline+=s.Count;
            }
        }
        double ratio=count/Math.Max(4.0,baseline/4.0);
        p.Score=(int)Math.Min(100,Math.Round(25*Math.Min(2.4,ratio)+40.0*reactions/Math.Max(5,count)));
        bool hot=count>=6&&(ratio>=2.4||p.Score>=70);
        int next=hot&&!elevated?(reactions*2>=count?2:1):0;
        if(count<4||p.Score<45)elevated=false;
        if(hot)elevated=true;
        long epoch=(utc.Ticks-621355968000000000L)/TimeSpan.TicksPerSecond;
        if(Meta!=null&&epoch>=Meta.sampled&&epoch-Meta.sampled<165){
            p.Topic=Stats.Topic(Meta.topic);
            int viewers=Meta.viewers??-1;
            if(viewers>=0){
                p.Audience=viewers.ToString("N0")+" viewers";
                foreach(int threshold in new[]{100,500,1000,5000,10000,25000,50000,100000,250000,500000,1000000})
                    if(lastAudience>=0&&lastAudience<threshold&&viewers>=threshold)next=3;
                lastAudience=viewers;
            }
            DateTime start;
            if(DateTime.TryParse(Meta.started,System.Globalization.CultureInfo.InvariantCulture,System.Globalization.DateTimeStyles.AdjustToUniversal|System.Globalization.DateTimeStyles.AssumeUniversal,out start)&&start<=utc){
                var duration=utc-start;
                p.Uptime="Live "+(int)duration.TotalHours+"h "+duration.Minutes+"m";
            }
        }else lastAudience=-1;
        if(!String.IsNullOrEmpty(game)){
            if(priorGame!=""&&priorGame!=game)next=4;
            priorGame=game;
        }
        if(next!=0){
            kind=next;stamp=utc.Ticks;
            previousEvent=lastEvent;
            lastEvent=utc.ToLocalTime().ToString("HH:mm")+" "+new[]{"","Chat surge","Reaction wave","Viewer milestone","Category change"}[kind];
        }
        if(stamp>0&&utc.Ticks>=stamp&&utc.Ticks-stamp<TimeSpan.TicksPerSecond*45){
            p.Stamp=stamp;p.Kind=kind;
        }
        p.History=lastEvent+(previousEvent==""?"":"  ·  "+previousEvent);
        return p;
    }
    internal void Add(string text)
    {
        if (String.IsNullOrWhiteSpace(text) || text.Length > 2048) return;
        text = text.TrimStart();
        if (text[0] == '!' || text[0] == '/') return;
        text = Excluded.Replace(text, " | ");
        text = InlineEmote.Replace(text,match=>{
            string name=match.Value.TrimEnd(']',':');
            name=name.Substring(name.LastIndexOf(':')+1);
            if(Laugh.IsMatch(name))return " | KEKW | ";
            if(Cheer.IsMatch(name))return " | PogChamp | ";
            return " | ";
        });
        if (!Content.IsMatch(text)) return;
        string normalized=text.Replace('\'',' ').Replace('\u2019',' ');
        int bits=Classify(normalized);
        var concepts=Concepts(text);
        ulong details=0;
        for(int i=0;i<Cues.Length;i++)if(Cues[i].IsMatch(normalized))details|=1UL<<i;
        lock (gate) {
            long now = clock();
            Expire(now);
            for(int i=0;i<3;i++)affinity[i]*=0.985;
            if((bits & (MoodMasks[1]|MoodMasks[3]))!=0)affinity[2]++;
            if((bits & (MoodMasks[4]|MoodMasks[6]))!=0)affinity[1]++;
            else if((bits & MoodMasks[2])!=0)affinity[1]+=0.25;
            if((bits & (MoodMasks[5]|(1<<5)|(1<<9)))!=0)affinity[0]++;
            if(latest==null || now-latest.At>=Stopwatch.Frequency*5L){
                latest=new Sample{At=now};recent.Enqueue(latest);
            }
            latest.Count++;
            if(Cheer.IsMatch(normalized)||Laugh.IsMatch(normalized))latest.Reactions++;
            foreach(int id in concepts){int n;if(latest.Terms.TryGetValue(id,out n)||id<Radix||latest.Terms.Count<256)latest.Terms[id]=n+1;}
            for(int i=0;i<Cues.Length;i++)if((details&(1UL<<i))!=0)latest.Details[i]++;
            for(int i=1;i<MoodMasks.Length;i++)if((bits&MoodMasks[i])!=0)latest.Moods[i]++;
            for(int i=0;i<Labels.Length;i++)if((bits&(1<<i))!=0)latest.Topics[i]++;
        }
    }
    internal string Describe(){int theme;return Describe(out theme);}
    internal string Describe(out int theme){int mood;return Describe(out theme,out mood);}
    // Each message can vote once per mood. A recent burst outweighs earlier chatter.
    static readonly int[] MoodMasks={0,(1<<0)|(1<<16),1<<15,1<<19,1<<20,1<<21,1<<14,0,1<<22,1<<23,1<<24,1<<25,1<<26,1<<27};
    internal string Describe(out int theme,out int mood){int first,second;return Describe(out theme,out mood,out first,out second);}
    internal string Describe(out int theme,out int mood,out int detail,out int extra)
    {string unused;return Describe(out theme,out mood,out detail,out extra,out unused);}
    internal string Describe(out int theme,out int mood,out int detail,out int extra,out string clues,Func<int,string> detailText=null,bool liveStatus=false)
    {
        clues="";
        theme=-1;mood=0;detail=0;extra=0;
        int[] detailHits=new int[Cues.Length],strength=new int[Cues.Length];
        int[] scores=new int[MoodMasks.Length],votes=new int[MoodMasks.Length];
        var mentions=new Dictionary<int,Mention>();
        int[] hits=new int[Labels.Length],raw=new int[Labels.Length];
        int count=0;
        long weightedMessages=0;
        lock(gate){
            long now=clock();Expire(now);
            foreach(var s in recent){
                int seconds=(int)((now-s.At)/Stopwatch.Frequency);
                if(liveStatus && seconds>=60)continue;
                int value=(int)Math.Round(1000*Math.Pow(0.5,seconds/(liveStatus?15.0:120.0)));
                count+=s.Count;
                weightedMessages+=(long)s.Count*value;
                int laughValue=(int)Math.Round(1000*Math.Pow(0.5,seconds/45.0));
                foreach(var pair in s.Terms){
                    Mention hit;
                    if(!mentions.TryGetValue(pair.Key,out hit))mentions.Add(pair.Key,hit=new Mention());
                    hit.Count+=pair.Value;hit.Fresh+=pair.Value*value;hit.Age=seconds;
                }
                for(int i=0;i<Cues.Length;i++){detailHits[i]+=s.Details[i];strength[i]+=s.Details[i]*value;}
                for(int i=1;i<scores.Length;i++){votes[i]+=s.Moods[i];scores[i]+=s.Moods[i]*(i==2?laughValue:value);}
                for(int i=0;i<hits.Length;i++){raw[i]+=s.Topics[i];hits[i]+=s.Topics[i]*value;}
            }
        }
        string prefix=count+(count==1?" message":" messages")+(liveStatus?" · last minute. ":" · rolling 10 min. ");
        if(count==0)return prefix+"Waiting for chat.";
        if(count<2)return prefix+"Waiting for another comment.";
        int first=-1,second=-1;
        const int minimum=2;
        var terms=new List<int>();
        foreach(var item in mentions)if(item.Value.Count>=minimum&&(!liveStatus||item.Value.Age<30))terms.Add(item.Key);
        terms.Sort((a,b)=>{
            int rank=mentions[b].Rank(b).CompareTo(mentions[a].Rank(a));
            if(rank!=0)return rank;
            int recency=mentions[a].Age.CompareTo(mentions[b].Age);
            return recency!=0?recency:a.CompareTo(b);
        });
        var words=new List<string>();
        var formatted=new List<string>();
        int best=0;
        foreach(int id in terms){
            if(words.Count==4)break;
            var mention=mentions[id];
            if(mention.Fresh*2<best)continue;
            string term=Term(id);
            if(term.Length>32)continue;
            string padded=" "+term+" ";
            if(words.Exists(w=>padded.Contains(" "+w+" ")||(" "+w+" ").Contains(padded)))continue;
            best=Math.Max(best,mention.Fresh);
            words.Add(term);
            formatted.Add(mention.Describe(term));
        }
        clues=String.Join(",",words);
        for(int d=0;d<Cues.Length;d++){
            if(detailHits[d]<minimum)continue;
            
            if(detail==0||strength[d]>strength[detail-1]){extra=detail;detail=d+1;}
            else if(extra==0||strength[d]>strength[extra-1])extra=d+1;
        }
        for (int i = 0; i < hits.Length; i++) {
            // Laughter describes tone. Only use it as a fallback after topics, details and terms.
            if (i==15 || raw[i] < minimum) continue;
            if (first == -1 || hits[i] > hits[first]) {second = first; first = i;}
            else if (second == -1 || hits[i] > hits[second]) second = i;
        }
        bool laughing=votes[2]>=3 && scores[2]>=1800 && 5L*scores[2]>=weightedMessages;
        bool laughDominates=laughing && 5L*scores[2]>=3L*weightedMessages;
        scores[2]=laughing?scores[2]/4:0;
        int top=0,runner=0;
        for(int m=1;m<scores.Length;m++){
            if(votes[m]<minimum)continue;
            
            if(scores[m]>scores[top]){runner=top;top=m;}
            else if(scores[m]>scores[runner])runner=m;
        }
        if(top>0)mood=runner!=0 && votes[top]==votes[runner] && scores[top]==scores[runner]?7:top;
        if(first>=0 && best*2<hits[first])clues="";
        if(detail>0 && (best>strength[detail-1] || (first>=0 && hits[first]>strength[detail-1] && first!=Parents[detail-1]))){
            extra=detail;detail=0;
        }
        if(best>0 && detail==0 && (first<0||best>hits[first])){
            second=first;first=28;
        }
        if(detail!=0 && (first<0 || strength[detail-1]>hits[first]))first=Parents[detail-1];
        if(first<0 && mood>0 && mood!=7 && (mood!=2 || laughDominates))first=new[]{0,16,15,19,20,21,14,0,22,23,24,25,26,27}[mood];
        if (first < 0) return prefix + "No recurring topic yet.";
        theme=first;
        if(first!=28 && first>=14 && second>=0 && second<14 && hits[second]==hits[first] && mood!=0)theme=second;
        string dominant=first==28?"talking about "+words[0]:Labels[first];
        return prefix + (detail>0 && detailText!=null ? detailText(detail) : "Chat is " + dominant +
            (second < 0 ? "" : " and " + Labels[second]) + ".")+
            (best==0?"":" Top mentions: "+String.Join(", ",formatted)+".");
    }
    internal void Clear() { lock (gate){recent.Clear();latest=null;Array.Clear(affinity,0,affinity.Length);} }
}
