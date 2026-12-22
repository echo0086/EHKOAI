$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
. ./LocalAI.ps1
$bridge=(Get-Content -Raw ./Bridge.cs).Replace('EHKOAI_Recap_1_', "Mix_${PID}_").Replace('EHKOAI_Youtube_1_', "Video_${PID}_")
Add-Type -TypeDefinition $bridge
Add-Type -Path ./EhkoCpu.cs
$tw=[EhkoRecap]::new('demo')
$ki=[EhkoRecap]::new('kick.demo')
$feed=[YouTubeInput]::new()
try{
    $options=@{Display='primary';AI=$true;Titles=$true;ChromeCC=$true;Groq=$true}
    $specificity=2
    $avoid='forbidden'
    $feed.Publish('Example',$true,'primary','legacy','Demo','01234567890',-1,'checkmate')
    $v=[YouTubeInput]::Read()
    if($v[3] -or $v[7] -ne 'checkmate'){throw 'legacy caption or lost chat'}
    $tw.Update(11,'Chess','opening',$true)
    $ki.Update(11,'Chess','knight',$true)
    foreach($stream in '','demo','kick.demo'){
        $m=Get-MatchedLive $v $stream
        if($m.game -ne 'Chess' -or $m.context -notlike '*Twitch chat: opening*Kick chat: knight*YouTube chat: checkmate*'){throw "Missing context $stream $($m.context)"}
    }
    if(Get-MatchedLive $v 'different'){throw 'unrelated channel'}
    $youtubePlaying=$v
    Sync-MatchedLive
    $shownMatch=$matchedLive
    if(!(Test-MatchedLive)){throw 'fresh match'}
    $layout=Get-StatusLayout 'Demo | chess reaction'
    if($layout.heading -cne 'Demo | Chess' -or $layout.body -ne 'chess reaction'){throw 'YouTube game'}
    function Test-EhkoPause {return $false}
    function Start-GroqFree($summary,$context,$modelKey,$slot){$script:cloud=$summary;$script:localText=$context;$script:slot=$slot;return $true}
    $aiReady=$true;$nextRun=[datetime]::MinValue
    $null=Select-EhkoPhrase stream '' -NoLibrary
    foreach($prompt in $cloud,$localText){if($prompt -notlike '*Chess*opening*knight*checkmate*'){throw "merged prompt missing"}}
    $ki.Update(11,'Poker','knight',$true)
    if((Get-MatchedLive $v '').game){throw 'game conflict'}
    $ki.Update(11,'Poker','knight',$false)
    if(Test-MatchedLive){throw 'revoked match'}
    $only=Get-MatchedLive $v ''
    if($only.game -ne 'Chess' -or $only.context -match 'chat'){throw 'game fallback or sharing'}
    $v[1]='0'
    if(Get-MatchedLive $v ''){throw 'ordinary upload'}
    $v[1]='1';$specificity=0
    if(Get-MatchedLive $v ''){throw 'vague leak'}
    'Passed three matching feeds, both AI prompts, privacy, conflicts, game fallback and YouTube heading'
}finally{$feed.Dispose();$tw.Dispose();$ki.Dispose()}
