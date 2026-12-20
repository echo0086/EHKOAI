using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Diagnostics;

internal sealed class CaptionTopics {
    static readonly string[] cues={
        "first (try|attempt|time doing this)|one shot this","last (try|attempt|run)|one last time","try again|another try|run it back|go again",
        "so close|almost got|barely made|one hp","boss (fight|battle)|beat (the|this) boss|phase two","missed (the|that) dodge|should have dodged",
        "risky|take a risk|new strat|new strategy","rare drop|legendary drop|drop rate","upgrade (my|this|the) (armor|gear|weapon)|better gear",
        "missed the jump|make this jump|hard jump","speedrun|speed run|split time","ambush|got flanked|behind us",
        "revive|rescue (my|the) teammate","solve (the|this) puzzle|figured it out","wrong way|got lost|wrong turn",
        "found a secret|never seen this|just discovered","challenge run|no hit run|without taking damage","no ammo|out of ammo",
        "comeback|come back from this","got away|escaped|barely survived","personal best|new record|world record",
        "dropped frames|mic muted|audio issues|stream lag","recipe|baking|cooking|ingredients","crafting|forging|blacksmith|workbench",
        "song request|play this song","years ago|when i was|remember when","chat wants|you guys suggested|chat suggested",
        "take a break|be right back","we won|we win|victory","we lost|lost that round",
        "sneak|stealth|stay quiet","inventory|storage space","gather resources|farming|collect materials",
        "build a|building a|base design","skill tree|level up|unlock abilities","should i buy|too expensive|afford it",
        "shortcut|check the map|route","patch notes|new update","tournament|playoffs","which one|hard choice|can t decide",
        "oops|messed up|my bad","jump scare|scared me|terrifying"
    };
    static readonly Regex[] rules=Array.ConvertAll(cues,c=>new Regex(@"\b(?:"+c+@")\b",RegexOptions.CultureInvariant));
    readonly long[] last=new long[cues.Length];
    readonly double[] scores=new double[cues.Length];
    readonly Func<long> now;
    internal CaptionTopics(Func<long> clock){now=clock;if(cues.Length!=CaptionSignal.Subjects.Length)throw new InvalidOperationException();}
    internal void Clear(){Array.Clear(last,0,last.Length);Array.Clear(scores,0,scores.Length);}
    double Weight(int i,long t){long age=t-last[i];return age>=45000?0:scores[i]*Math.Pow(.5,age/14000.0);}
    internal void Push(string text){
        if(String.IsNullOrEmpty(text)||text.Length>1024)return;
        string line=Regex.Replace(text.ToLowerInvariant(),"[^a-z0-9]+"," ");
        long t=now();
        for(int i=0;i<rules.Length;i++)if((scores[i]==0||t-last[i]>=3500)&&rules[i].IsMatch(line)){
            scores[i]=Math.Min(3,Weight(i,t)+1);last[i]=t;
        }
    }
    internal int Best(){
        int result=-1;double best=0;long t=now();
        for(int i=0;i<cues.Length;i++){double w=Weight(i,t);if(w>best){best=w;result=i;}}
        return result;
    }
}
