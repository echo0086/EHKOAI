$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
$bridge=Get-Content -Raw ./Bridge.cs
Add-Type -TypeDefinition ($bridge.Replace('EHKOAI_Kick_1_',('EHKOAI_Kick_Test_'+$PID+'_')))
$t='forge'+$PID
$k='kick.'+$t
$view=[KickView]::new()
$one=[EhkoRecap]::new($k)
$two=[EhkoRecap]::new($t)
try{
    $options=@{Titles=$true;Paused=$false;Display='primary'}
    $specificity=2;$avoid='unsafe'
    $view.Publish('primary',$t,$true,42,9,67,'heat treatment')
    if([KickView]::Read('secondary')){throw 'Wrong display'}
    $v=[KickView]::Read('primary')
    $info=[string[]]::new(23);$info[21]='heat treatment'
    $info[13]=$k;$info[15]="$k|old topic|11|checkmate"
    $text=[EhkoRecap]::KickTopics($t,$v,7,'steel,hammer',$true,2,$true,$info)
    if(!$text.Contains('Live captions · Chrome · heat treatment') -or !$text.Contains('Live chat · steel') -or !$text.Contains('Captions: old topic  /  Chat: checkmate') -or $text.Contains('hammer')){throw 'topic separation'}
    foreach($hidden in @(
        [EhkoRecap]::KickTopics($t,$v,7,'',$false,2,$true,$info)
        [EhkoRecap]::KickTopics($t,$v,7,'',$true,0,$true,$info)
        [EhkoRecap]::KickTopics($t,$v,7,'',$true,1,$false,$info)
    )){if($hidden.Contains('old topic')){throw 'hidden input'}}
    $other=[EhkoRecap]::KickTopics('other',$v,-1,'',$true,1,$true,$info)
    if($other -match 'old topic|heat treatment' -or !$other.Contains('No recurring topic')){throw 'wrong channel'}
    $v[6]='';$v[7]='1'
    if(![EhkoRecap]::KickTopics($t,$v,-1,'',$true,2,$true,$null).Contains('No Chrome caption topic')){throw 'cue only'}
    $v=[KickView]::Read('primary')
    if($v[3] -ne '42' -or $v[4] -ne '9' -or $v[5] -ne '67'){throw 'Kick badges'}
    $one.Update(11,'Chess','checkmate',$true);$two.Update(3,'Minecraft','blocks',$true)
    if([EhkoRecap]::Read($k) -ne 11 -or [EhkoRecap]::Game($t) -ne 'Minecraft'){throw 'Mixed platforms'}
    function Get-StreamPool {return 'stream'}
    if((Get-KickPool $v) -ne 'stream' -or !(Test-RecapPage $recapPage)){throw 'Kick playback'}
    if($recapPage.Topic){throw 'Legacy Kick caption was used'}
    $options.ChromeCC=$true;$chromeSource=$k;$chromeTopic='heat treatment'
    . ./LocalAI.ps1
    Add-Type -Path ./EhkoCpu.cs
    function Test-EhkoPause {return $false}
    function Start-GroqFree($summary,$context,$modelKey,$slot){$script:testCloud=$summary;$script:testLocal=$context;$script:testSlot=$slot;$script:batch=@{key=$modelKey;slot=$slot;cloud=$true};return $true}
    $script:aiReady=$true
    foreach($level in 2,1,0){
        $specificity=$level;$script:nextRun=[datetime]::MinValue;$cooldowns.Clear()
        $null=Get-KickPool $v
        $script:testCloud=$script:testLocal=$script:testSlot=''
        $null=Select-EhkoPhrase 'stream' '' 11 -Clues 'checkmate' -Game 'Chess' -Caption $chromeTopic -DeliveryChannel $k -NoLibrary
        if([bool]$batch.kickSubject -ne ($level -gt 0)){throw 'Groq subject attribution'}
        if($level -eq 2){
            $line='Checkmate arrived before my coffee got cold.'
            Save-EhkoLines ("Joke 1: "+$line+[Environment]::NewLine)
            $picked=Select-EhkoPhrase 'stream' '' 11 -Clues 'checkmate' -Game 'Chess' -Caption $chromeTopic -DeliveryChannel $k -NoLibrary
            if($picked -cne $line -or $script:kickSubject -cne 'checkmate'){throw 'cached subject attribution'}
            Confirm-EhkoJoke $picked
            if($cache[$testSlot].Count){throw 'marked joke was not removed'}
        }
        $script:batch=$null
        if(!$testCloud -or !$testLocal){throw 'Kick prompts missing'}
        foreach($value in $testCloud,$testLocal,$testSlot){
            if($value.Contains('heat treatment') -ne ($level -gt 0)){throw 'caption privacy'}
        }
        if($level -gt 0 -and (!$testCloud.Contains('checkmate') -or !$testCloud.Contains('Chess'))){throw 'chat or game missing'}
    }
    foreach($mode in 0,1,2){
        $line=[EhkoRecap]::Compose($k,$mode,11,0,'Chess','The rook filed a complaint.','checkmate')
        if(!$line -or $line.Length -gt 128 -or $line.Contains('kick.') -or $line.Contains($t) -ne ($mode -eq 2)){throw 'specificity'}
    }
    $view.Publish('primary','other-name',$true,-1,-1)
    if(Test-RecapPage $recapPage){throw 'stale channel'}
    $one.Update(11,'Chess','checkmate',$false)
    if([EhkoRecap]::Sharing($k) -or ![EhkoRecap]::Sharing($t)){throw 'consent'}
    $view.Publish('primary','',$false,-1,-1)
    if([KickView]::Read('primary')){throw 'inactive player'}
}finally{$one.Dispose();$two.Dispose();$view.Dispose()}
'Kick and Twitch isolation, viewer badges, playback, sharing and specificity passed'
