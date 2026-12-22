$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
Add-Type -Path ./Bridge.cs
. ./LocalAI.ps1
Add-Type -Path ./EhkoCpu.cs
function Test-EhkoPause {return $false}
function Start-GroqFree($summary,$description,$modelKey,$slot,$budget){
    if($summary -notmatch 'Title theme: ranked' -or $description -notmatch 'reaction wave' -or $summary -notmatch 'Energetic chat'){throw 'context missing'}
    $script:received=$true
    return $true
}
$aiReady=$true;$specificity=2
$src=Get-Content -Raw ./ChatSummary.cs
Add-Type -TypeDefinition ($src+@"
public class LiveChecks {
    public static void Run(){
        long now=0;var chat=new ChatSummary(()=>now);
        DateTime utc=DateTime.UtcNow;
        chat.Meta=new ChatSummary.Stats{viewers=499,started=utc.AddHours(-2).ToString("o"),topic="ranked",sampled=(utc.Ticks-621355968000000000L)/10000000};
        var p=chat.Measure("Chess",utc);
        if(p.Kind!=0||p.Topic!="ranked"||!p.Uptime.StartsWith("Live 2h")||!p.Audience.Contains("499"))throw new Exception("metadata");
        for(int i=0;i<12;i++)chat.Add("[emote:1:PogChamp]");
        p=chat.Measure("Chess",utc);
        if(p.Kind!=2||p.Score<70||p.Rate!=12||!p.Display("pawn","board","hyped").Contains("High"))throw new Exception("wave");
        if(chat.Measure("Chess",utc.AddSeconds(2)).Stamp!=p.Stamp)throw new Exception("repeat");
        now=Stopwatch.Frequency*65L;
        p=chat.Measure("Chess",utc.AddSeconds(65));
        if(p.Kind!=0||p.Score!=0||p.Rate!=0)throw new Exception("stale");
        chat.Meta.viewers=501;
        if(chat.Measure("Chess",utc.AddSeconds(70)).Kind!=3)throw new Exception("milestone");
        if(chat.Measure("Fishing",utc.AddSeconds(75)).Kind!=4)throw new Exception("game");
        if(chat.Measure("Fishing",utc.AddSeconds(170)).Topic!="")throw new Exception("expired");
        for(int i=0;i<18;i++)chat.Add("chess");
        if(chat.Measure("Fishing",utc.AddSeconds(171)).Kind!=1)throw new Exception("chat");
    }
}
"@)
[LiveChecks]::Run()
foreach($name in "kick.pulse$PID","pulse$PID"){
    $feed=[EhkoRecap]::new($name)
    try{
        $now=[DateTime]::UtcNow.Ticks
        $feed.Update(11,"Chess","pawn",$true,$now-50000000,2,"ranked",85)
        $p=[EhkoRecap]::Pulse($name)
        if($p[1] -ne "reaction wave" -or $p[2] -ne "ranked" -or $p[3] -ne 85){throw "pulse"}
        if(!(Test-StreamEvent $p ($now-300000000) 0 $now)){throw "event"}
        if((Test-StreamEvent $p ($now-100000000) 0 $now) -or (Test-StreamEvent $p ($now-300000000) ($now-500000000) $now)){throw "cooldown"}
        $received=$false;$script:nextRun=[datetime]::MinValue
        $null=Select-EhkoPhrase stream '' 11 -Clues pawn -Game Chess -DeliveryChannel $name
        if(!$received){throw 'Missing live prompt context'}
        if(!(Get-StreamEventLine $p[1])){throw "template"}
        $feed.Update(11,"Chess","pawn",$false,$now,1,"ranked",85)
        if([EhkoRecap]::Pulse($name)){throw "private feed"}
    }finally{$feed.Dispose()}
}
'Passed live metrics, reactions, velocity, timeline, expiry, event cooldown and sharing'
