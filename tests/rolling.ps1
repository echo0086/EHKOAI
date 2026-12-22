$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
Add-Type -TypeDefinition ((Get-Content ./Bridge.cs -Raw).Replace('EHKOAI_Recap_1_',("RollingTest_"+$PID+"_")))
$options=[EhkoSettings]::new()
$shown='A very long test with some examples to really highlight spacing'
$pages=@(Get-StatusPages $shown)
if(($pages -join ' ') -cne $shown -or $pages.Count -lt 2 -or @($pages|Where-Object {$_.Length -gt 26}).Count){throw 'word split'}
$frames=0;$sentCount=5;$lastSeen=111
function Send-Frame($op,$json){$script:frames++;$script:payload=($json|ConvertFrom-Json).args.activity}
function Receive-Frame {if($reject -and $payload.state){return @{nonce=$nonce;evt='ERROR'}};if($mismatch){return @{nonce=$nonce;data=@{}}};return @{nonce=$nonce;data=$payload}}
function Test-StatusWindow {return $true}
function Sync-EhkoSettings {return $false}
if(!(Start-StatusPages $shown) -or $payload.details -cne $shown -or $payload.state -cne $pages[0] -or $payload.status_display_type -ne 1){throw 'first page'}
if([math]::Abs(($roll.next-[datetime]::UtcNow).TotalSeconds-5) -gt 0.5){throw 'First rotation interval'}
Step-StatusPages
if($frames -ne 1){throw 'too early'}
for($i=1;$i -le $pages.Count;$i++){
    $roll.next=[datetime]::MinValue
    Step-StatusPages
    if([math]::Abs(($roll.next-[datetime]::UtcNow).TotalSeconds-5) -gt 0.5){throw 'Subsequent rotation interval'}
    if($payload.state -cne $pages[$i%$pages.Count] -or $payload.details -cne $shown -or $lastSeen -ne 111 -or $sentCount -ne 5){throw 'rotation'}
}
$control=Get-Content -Raw ./Control.ps1
. ([scriptblock]::Create($control.Substring($control.IndexOf('function Wait-ForControl('))))
function Publish-EhkoState {}
$roll.next=[datetime]::MinValue
$before=$frames
Wait-ForControl 0.2 -WakeOnAI
if($frames -ne $before+1 -or $lastSeen -ne 111 -or $sentCount -ne 5){throw 'Rotation stopped during AI wait'}
$roll.next=[datetime]::MinValue;$before=$frames;$recapPage=@{Channel='another'}
Wait-ForControl 0.2 -WakeOnAI
if($roll -or $frames -ne $before){throw 'changed source'}
if($payload.type -ne 0){throw 'default Playing'}
$reject=$true
$recapPage=$null
$before=$frames
if((Start-StatusPages $shown) -or $frames -ne $before+1 -or $retrySeconds -ne 5){throw 'rejected first page resent immediately'}
$reject=$false
$script:retryAt=[datetime]::MinValue
if(!(Start-StatusPages $shown)){throw 'first page retry'}
$reject=$true
foreach($delay in 5,10,20,40,60,60){
    $roll.next=[datetime]::MinValue
    Step-StatusPages
    if(!$roll -or $roll.index -ne 0 -or $retrySeconds -ne $delay -or $roll.next -ne $retryAt){throw 'retry schedule'}
    $before=$frames
    Step-StatusPages
    if($frames -ne $before){throw 'premature retry'}
}
$reject=$false
$roll.next=[datetime]::MinValue
Step-StatusPages
if($roll.index -ne 1 -or $payload.state -cne $pages[1] -or $retrySeconds){throw 'resume after rejection'}
$mismatch=$true
$roll.next=[datetime]::MinValue
Step-StatusPages
if(!$roll -or $retrySeconds -ne 5){throw 'unconfirmed page'}
$recapPage=@{Channel='another'}
$roll.next=[datetime]::MinValue
Step-StatusPages
if($roll){throw 'stale retry'}
$mismatch=$false
$script:retryAt=[datetime]::MinValue
function Receive-Frame {if($payload.state){return @{nonce=$nonce;data=@{}}};return @{nonce=$nonce;data=$payload}}
if(!(Start-StatusPages $shown) -or $roll -or $payload.status_display_type -ne 2){throw 'static fallback'}
if($payload.name -cne 'Twitch' -or $payload.type -ne 3){throw 'Twitch fallback Watching'}
function Receive-Frame {return @{nonce=$nonce;data=$payload}}
if(!(Start-StatusPages 'short phrase') -or $roll -or $payload.state){throw 'short phrase'}
$options.Rolling=$false
if(!(Start-StatusPages $shown) -or $roll -or $payload.state){throw 'disabled'}
$options.Rolling=$true
$recapPage=@{Kick=$true;Channel='kick.example'}
$null=Start-StatusPages $shown
$now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
if($payload.name -cne 'Kick' -or $payload.type -ne 3 -or [math]::Abs($payload.timestamps.start-$now) -gt 2000){throw 'Kick start'}
if($payload.state -cne $shown -or $payload.details -cne $pages[0] -or $payload.status_display_type -ne 2){throw 'Watching first page'}
$presenceSession.start=$now-60000
$roll.next=[datetime]::MinValue
Step-StatusPages
if($payload.state -cne $shown -or $payload.details -cne $pages[1]){throw 'Watching rotation'}
if($payload.timestamps.start -ne ($now-60000) -or $payload.type -ne 3){throw 'page reset'}
$null=Start-StatusPages 'new phrase'
if($payload.timestamps.start -ne ($now-60000)){throw 'phrase reset'}
$recapPage.Channel='kick.other'
$null=Start-StatusPages 'other channel'
if($payload.timestamps.start -lt ($now-2000)){throw 'channel switch'}
$recapPage=$null
$youtubePlaying=@(1,'','title','','','videoId')
$null=Start-StatusPages 'video'
if($payload.name -cne 'YouTube' -or $payload.type -ne 3){throw 'YouTube Watching'}
$specificity=2
$youtubePlaying[4]='Example Creator'
$null=Start-StatusPages 'Example Creator | short video'
if($payload.details -cne 'Example Creator' -or $payload.state -cne 'short video'){throw 'YouTube channel'}
$null=Start-StatusPages 'Examp… | short video'
if($payload.details -cne 'Example Creator' -or $payload.state -cne 'short video'){throw 'shortened creator'}
$null=Start-StatusPages 'Other… | short video'
if($payload.state -or $payload.details -cne 'Other… | short video'){throw 'unrelated creator'}
$youtubePlaying=$null
foreach($id in 'example','kick.example'){
    $recapPage=@{Channel=$id;Kick=$id.StartsWith('kick.')}
    $feed=[EhkoRecap]::new($id)
    try{
        $feed.Update(-1,'Example Game','',$true)
        $twitchGame='Example Game'
        $shown='example | Example Game | A very long test with some examples to really highlight spacing'
        $null=Start-StatusPages $shown
        if($payload.details -cne 'example | Example Game' -or $payload.state -cne $pages[0] -or $payload.status_display_type -ne 1){throw 'channel above first page'}
        $roll.next=[datetime]::MinValue
        Step-StatusPages
        if($payload.details -cne 'example | Example Game' -or $payload.state -cne $pages[1]){throw 'channel above next page'}
        $null=Start-StatusPages 'example | short reaction'
        if($roll -or $payload.details -cne 'example | Example Game' -or $payload.state -cne 'short reaction'){throw 'short channel reaction'}
        $null=Start-StatusPages 'example | Examp… | short reaction'
        if($payload.details -cne 'example | Example Game' -or $payload.state -cne 'short reaction'){throw 'shortened game label'}
        $twitchGame=''
        $null=Start-StatusPages 'example | short reaction'
        if($payload.details -cne 'example' -or $payload.state -cne 'short reaction'){throw 'missing game'}
    }finally{$feed.Dispose()}
    $before=$frames
    if((Start-StatusPages 'example | stale reaction') -or $frames -ne $before){throw 'shared prefix after disconnect'}
    if($recapPage.Kick){continue}
    $null=Start-StatusPages 'Game title | reaction'
    if($payload.details -cne 'Game title | reaction' -or $payload.state){throw 'unrelated prefix'}
}
$recapPage=@{Channel="quiet$PID"}
$quiet=[EhkoRecap]::new($recapPage.Channel)
try{
    $twitchGame='Example Game'
    $quiet.Update(-1,$twitchGame,'',$true)
    $null=Start-StatusPages 'Example Game | reaction'
    if($payload.details -cne "quiet$PID | Example Game" -or $payload.state -cne 'reaction'){throw 'quiet shared channel'}
    $quiet.Update(-1,$twitchGame,'',$false)
    $null=Start-StatusPages 'Example Game | reaction'
    if($payload.details -cne 'Example Game | reaction' -or $payload.state){throw 'unshared channel'}
}finally{$quiet.Dispose()}
$specificity=1
$null=Start-StatusPages 'balanced example'
if($payload.details -cne 'balanced example' -or $payload.state){throw 'channel privacy'}
$recapPage=$null
$fullscreenGame=@{Pid=123}
$null=Start-StatusPages 'game'
if($payload.name -or $payload.type -ne 0 -or $presenceSession.key -ne 'game|123'){throw 'game Playing'}
Clear-EhkoActivity
if($presenceSession){throw 'session not cleared'}
$options.Rolling=$false
[EhkoSettings]::FileName=Join-Path (Resolve-Path work).Path "rolling-$PID.ini"
$options.ChromeCC=$true;$options.Groq=$false;$options.Save()
$copy=[EhkoSettings]::Load()
if($copy.Rolling -or !$copy.ChromeCC -or $copy.Groq){throw 'persist'}
'Passed rolling word boundaries, delivery, static fallback, settings and source changes'
