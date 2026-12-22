# Shared settings and volatile session statistics. No activity history is saved.
if (!('EhkoBridge' -as [type])) { Add-Type -Path "$PSScriptRoot\Bridge.cs" }
if (![EhkoBridge]::Claim()) { exit 0 }
try { [EhkoBridge]::Start() } catch {}
$script:options=[EhkoSettings]::new()
$script:sessionStart=[DateTime]::UtcNow.Ticks
$script:sentCount=0
$script:aiCount=0
$script:lastSeen=0
$script:shown=''
$script:shownSource=''
$script:kickInputs=''
$script:sharedPage=$null
$script:recapPage=$null
$script:engineState='Connecting'
$script:gameBlocked=$false
$script:badSettings=$false
$script:intervalSeconds=30
$script:configStamp=-1
function Sync-EhkoSettings {
    if ([EhkoBridge]::StopRequested()) {
        if ($aiModuleLoaded) { Stop-EhkoBatch }
        exit 0
    }
    if ((Get-Command Sync-EhkoSpecificity -CommandType Function -ErrorAction SilentlyContinue) -and (Sync-EhkoSpecificity)) { return $true }
    $path=[EhkoSettings]::FileName
    $stamp=[IO.File]::GetLastWriteTimeUtc($path).Ticks
    if ($configStamp -eq $stamp -and !$badSettings){return $false}
    try {
        $new=[EhkoSettings]::Load()
        $changed=$new.Code -ne $options.Code -or $badSettings
        if ($changed -and $aiModuleLoaded) {
            Stop-EhkoBatch
            if($new.Groq -ne $options.Groq){$script:groqState=''}
            if ($new.Groq -ne $options.Groq -or $new.Titles -ne $options.Titles -or $new.Display -ne $options.Display -or !$new.AI) {
                $cache.Clear()
                $cooldowns.Clear()
                $script:nextRun=[DateTime]::MinValue
            }
        }
        $script:options=$new
        $script:configStamp=$stamp
        $script:badSettings=$false
        [PhraseWindow]::Selected=$options.Display
        $script:intervalSeconds=$options.Interval
        $script:gameBlocked=$false
        return $changed
    }catch{
        $script:badSettings=$true
        if ($aiModuleLoaded){ Stop-EhkoBatch }
        return $true
    }
}
# Share one recent check between background monitoring and the dashboard.
# Status submission still checks the browser directly before sending.
function Test-MonitoredPage($page){
    if(!$page -or !$options.Titles -or $options.Paused -or $badSettings){return $false}
    $now=[datetime]::UtcNow
    $front=[PhraseWindow]::GetForegroundWindow()
    $ttl=if($page.Window -eq $front){1.8}else{5}
    if($page.CheckedAt -and $page.Front -eq $front -and ($now-$page.CheckedAt).TotalSeconds -lt $ttl){return $page.IsCurrent}
    $page.CheckedAt=$now
    $page.Front=$front
    $page.IsCurrent=Test-RecapPage $page
    $page.Viewed='0'
    if(!$page.Embedded -and $page.IsCurrent -and $page.Window -eq $front){
        try{
            $selectedTab=(!$page.Tab -or $page.Tab.GetCurrentPropertyValue([System.Windows.Automation.SelectionItemPattern]::IsSelectedProperty) -eq $true)
            if($selectedTab -and $page.Address -and $page.Pattern.Current.Value -ceq $page.Address){$page.Viewed='1'}
        }catch{}
    }
    return $page.IsCurrent
}
function Publish-EhkoState {
    try {
        $mode=if(!$options.AI){'Off'}elseif(!$aiReady){'Unavailable'}elseif($options.Paused -or $badSettings){'Paused'}elseif($gameBlocked){'Game pause'}elseif($batch.cloud){'Groq generating'}elseif($batch){'Generating'}elseif(!$options.Groq){'Local only'}elseif($groqState){$groqState}else{'Ready'}
        $state=if($badSettings){'Settings error'}elseif($options.Paused){'Paused'}else{$engineState}
        $queued=0
        if($aiReady){foreach($q in $cache.Values){$queued+=$q.Count}}
        # Local dashboard selection is independent of the last Discord confirmation.
        $currentStream=''
        if($recapPage -and $options.Titles -and !$options.Paused -and !$badSettings -and $recapPage.Channel -match '^(?:[a-z0-9_]{1,25}|kick\.[a-z0-9_-]{1,25})$'){
            if(Test-MonitoredPage $recapPage){$currentStream=$recapPage.Channel.ToLowerInvariant()}
        }
        $viewed='0'
        if($currentStream -and $recapPage.Viewed -eq '1'){$viewed='1'}
        $fields=@($sessionStart,$state,$mode,$sentCount,$aiCount,$queued,$lastSeen,$shownSource,$shown,$options.Code,$PID,$script:intervalSeconds,$currentStream,$viewed,$script:kickInputs,$script:confirmedModel,$script:adapterReady,$script:pairStarts,$script:pairAccepted,$script:pairResult)
        [EhkoBridge]::Publish(($fields -join [char]10))
    }catch{}
}
function Wait-ForControl([double]$seconds,[switch]$WakeOnAI,[switch]$WatchActivity) {
    $until=[DateTime]::UtcNow.AddSeconds($seconds)
    $heartbeat=[datetime]::MinValue
    $nextCheck=[datetime]::UtcNow.AddSeconds(10)
    while($true){
        if(Sync-EhkoSettings){return}
        if($sharedPage -and ![EhkoRecap]::Sharing($sharedPage.Channel)){return}
        # Keep the inactivity clock independent of long rotation intervals.
        if($WatchActivity -and $shown -and [datetime]::UtcNow -ge $nextCheck -and [datetime]::UtcNow -lt $until){
            $script:titleHint=$script:originalHeadline=''
            $current=Get-CurrentPool
            Update-ActivityTimeout (Test-EligibleActivity $current)
            $nextCheck=[datetime]::UtcNow.AddSeconds(10)
        }
        if($batch -and $aiModuleLoaded){
            try {
                if($options.GamePause -and ([EhkoCpu]::GameRunning() -or [EhkoCpu]::BusyWindow())){
                    Stop-EhkoBatch
                    $script:gameBlocked=$true
                } else {Update-EhkoBatch}
            }catch{Stop-EhkoBatch}
            if($WakeOnAI -and (!$batch -or $batch.wake)){
                if($batch){$batch.wake=$false}
                return
            }
        }
        if([DateTime]::UtcNow -ge $heartbeat){
            if($recapPage.Kick){$null=Get-KickCaption ([KickView]::Read($options.Display))}
            Publish-EhkoState
            $heartbeat=[DateTime]::UtcNow.AddSeconds(2)
        }
        $delay=($until-[DateTime]::UtcNow).TotalMilliseconds
        if($delay -lt 1){return}
        $cap=if($batch){500}else{1000}
        Start-Sleep -Milliseconds ([int][Math]::Min([double]$cap,$delay))
    }
}
