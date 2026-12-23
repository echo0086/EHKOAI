$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
Add-Type -TypeDefinition ((Get-Content ./Bridge.cs -Raw).Replace('EHKOAI_Kick_1_',('TestKickCC_'+$PID+'_')))
$view=[KickView]::new()
$view.Publish('primary',('proof'+$PID),$true,5,6,9,'heat treatment')
$src=Get-Content ./DiscordPhrases.ps1 -Raw
$i=$src.IndexOf('            if($sharedPage -and ($badSettings')
$j=$src.IndexOf('            Wait-ForControl $intervalSeconds',$i)
if($i -lt 0 -or $j -lt $i){throw 'missing loop'}
$loop=[scriptblock]::Create('do {'+$src.Substring($i,$j-$i)+'}while($false)')
Add-Type -TypeDefinition 'public class ChromeCaption {public static bool current=true;public static bool Verify(string source,string topic){return current && source.StartsWith("kick.") && (topic=="heat treatment" || topic=="blade angles");}}'
$liveCue='heat treatment'
function Sync-ChromeTopic {$script:chromeTopic=$liveCue;$script:chromeSource=$second}
function Sync-EhkoSettings {return $false}
function Test-StatusWindow {return $true}
function Get-CurrentPool {$script:recapPage=@{Kick=$true;Channel=$second;Topic="heat treatment"};return 'stream'}
function Resolve-EhkoPool {return 'stream'}
. ./LocalAI.ps1
Add-Type -Path ./EhkoCpu.cs
function Test-EhkoPause {return $false}
function Start-EhkoBatch($context,$key){$script:batch=@{key=$key;title=''}}
function Wait-ForControl([double]$seconds,[switch]$WakeOnAI){}
function Send-Frame($op,$body){
    $activity=($body|ConvertFrom-Json).args.activity
    if($activity.buttons.Count -ne 1 -or $activity.buttons[0].label -cne 'Download EHKOAI' -or $activity.buttons[0].url -cne 'https://www.manicformania.com/'){throw 'Discord download button'}
    $script:sentActivity=$activity
    $script:frames++
}
function Receive-Frame {return @{nonce=$nonce;data=@{details=$sentActivity.details;state=$sentActivity.state;status_display_type=$(if($reject){0}else{$sentActivity.status_display_type})}}}
$options=@{AI=$true;Titles=$true;ChromeCC=$true;Display="primary"};$specificity=2;$second='kick.proof'+$PID
$b=[EhkoRecap]::new($second)
try{
$b.Update(11,'Chess','final boss fight,dodge',$true)
$twitchGame='Chess';$aiModuleLoaded=$true;$aiReady=$true;$frames=0;$sentCount=0;$last='old'
. $loop
if(!$batch -or !$batch.slot -or $frames){throw "start $($batch.key)"}
$line='Final boss fight made my health bar disappear.'
Save-EhkoLines ("Joke 1: "+$line+[Environment]::NewLine)
$slot=$batch.slot;$script:batch=$null
$b.Update(9+256+32,'Chess','new game,magic',$true)
$liveCue='blade angles'
$view.Publish('primary',('proof'+$PID),$true,5,6,9,'other');[ChromeCaption]::current=$false
. $loop
if($frames){throw 'stale caption sent'}
$view.Publish('primary',('proof'+$PID),$true,5,6,9,'heat treatment')
[ChromeCaption]::current=$true;$reject=$true
. $loop
if($frames -ne 1 -or !$cache[$slot].Count -or $recent.Count -or $last -ne 'old'){throw "reject $frames $source $phrase $slot"}
if($script:kickInputs){throw 'rejected status marked confirmed'}
if($retryAt -le [datetime]::UtcNow){throw 'missing retry delay'}
. $loop
if($frames -ne 1){throw 'resent during cooldown'}
$script:retryAt=[datetime]::MinValue
$intervalSeconds=30;$nextRun=[datetime]::MinValue;$cooldowns.Clear();$reject=$false
. $loop
if($frames -ne 2 -or $cache[$slot].Count -or $recent.Count -ne 1 -or !$last.EndsWith($line) -or $aiCount -ne 1){throw "confirm $frames $source $phrase $slot"}
if($script:kickInputs -cne "$second|heat treatment|11|"){throw "incorrect confirmed local topics: $script:kickInputs"}
$cache[$slot].Enqueue('A second punchline for the final boss fight.')
foreach($args2 in @(@('different','Chess','final boss fight'),@($second,'Poker','final boss fight'),@($second,'Chess','new game'))){
 if(Select-EhkoPhrase stream '' 11 -Clues $args2[2] -Game $args2[1] -DeliveryChannel $args2[0]){throw 'leak'}
}
if(!$shownSource.StartsWith('recapAICC:kick.') -or $last.Contains('kick.')){throw 'wrong source or display'}
$lastSeen=[datetime]::UtcNow.AddSeconds(-30).Ticks
$eventStamp=[datetime]::UtcNow.AddSeconds(-3).Ticks
$current=Get-GenerationTopics 297 $topicWindow.until.AddMilliseconds(-1)
if($current.caption -ne 'heat treatment' -or $current.code -ne 11){throw 'early topic switch'}
$current=Get-GenerationTopics 297 $topicWindow.until
if($current.caption -ne 'blade angles' -or $current.code -ne 297){throw 'topic did not expire'}
$twitchGame='Poker'
if((Get-GenerationTopics 11).code -ne 11){throw 'stale game'}
$chromeTopic=''
if((Get-GenerationTopics 297).caption){throw 'lost caption source'}
$twitchGame='Chess'
$b.Update(11,'Chess','dodge',$true,$eventStamp,2,'ranked',84)
. $loop
if($frames -ne 2 -or $aiCount -ne 1){throw "Event bypassed AI"}
'Passed stable topic, reject, retry, confirm, channel/game/topic isolation and event delivery'
}finally{$b.Dispose();$view.Dispose()}
