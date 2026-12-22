$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
Add-Type -Path ./EhkoCpu.cs
$src=Get-Content -Raw ./Control.ps1
$i=$src.IndexOf('function Start-StreamPreparation')
. ([scriptblock]::Create($src.Substring($i,$src.IndexOf('function Wait-ForControl')-$i)))
function Test-EhkoPause {return $false}
function Test-StatusWindow {return $true}
function Get-CurrentPool {$script:recapPage=@{Channel=$selected;Kick=$selected.StartsWith('kick.')};return 'stream'}
function Start-GroqFree {$script:cloudCalls++;return $false}
function Start-EhkoBatch($context,$key,$budget,$pair){$script:batch=@{key=$key;budget=$budget;title=''}}
$aiModuleLoaded=$aiReady=$true;$specificity=2;$cloudCalls=0
$options=@{AI=$true;Titles=$true;Groq=$true}
$groqWait=[datetime]::UtcNow.AddHours(1).Ticks
foreach($name in "kick.early$PID","early$PID"){
    $feed=[EhkoRecap]::new($name)
    try{
        $feed.Update(11,'Chess','pawn',$true)
        $recapPage=@{Channel=$name};$selected='other'
        $nextRun=[datetime]::MinValue;$cooldowns.Clear();$cache.Clear()
        Start-StreamPreparation
        if($batch){throw 'Prepared wrong channel'}
        $selected=$name;$recapPage=@{Channel=$name}
        $options.Paused=$true
        Start-StreamPreparation
        if($batch){throw 'Paused'}
        $options.Paused=$false;$twitchGame='Chess'
        Start-StreamPreparation
        if(!$batch -or $batch.budget -ne 1 -or $cloudCalls){throw 'No local preparation'}
        $slot=$batch.slot
        Save-EhkoLines ("A pawn walks into a chess tournament."+[Environment]::NewLine)
        $batch=$null;$nextRun=[datetime]::MinValue;$cooldowns.Clear()
        Start-StreamPreparation
        if($batch -or $cache[$slot].Count -ne 1){throw 'Prefetch consumed line or generated twice'}
        if(!(Select-EhkoPhrase stream '' 11 -Game Chess -Clues pawn -DeliveryChannel $name)){throw 'No ready line'}
        $nextRun=[datetime]::MaxValue
        if(Select-EhkoPhrase stream '' 11 -Game Chess -Clues knight -DeliveryChannel $name){throw 'Stale delivery'}
        $batch=$null
    }finally{$feed.Dispose()}
}
if((Get-AiGraceRemaining $true $false 14 15) -ne 1 -or (Get-AiGraceRemaining $true $false 15 15) -ne 0){throw 'Extra wait'}
'Passed stream preparation, pause, channel change, safe queue reuse and deadline'
