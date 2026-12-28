# Shared settings and volatile session statistics. No activity history is saved.
if (!('EhkoBridge' -as [type])) {
    try {
        $wpf="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\WPF"
        Add-Type -Path "$PSScriptRoot\Bridge.cs","$PSScriptRoot\CaptionTopics.cs","$PSScriptRoot\ChromeCaption.cs" -ReferencedAssemblies System.dll,System.Core.dll,"$wpf\UIAutomationClient.dll","$wpf\UIAutomationTypes.dll","$wpf\WindowsBase.dll" -ErrorAction Stop
    }catch{Add-Type -Path "$PSScriptRoot\Bridge.cs"}
    if('ChromeCaption' -as [type]){try{[ChromeCaption]::LoadCatalog("$PSScriptRoot\YouTube\topics.js")}catch{}}
}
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
    if ((Get-Command Sync-EhkoSpecificity -CommandType Function -ErrorAction SilentlyContinue) -and (Sync-EhkoSpecificity)) { $script:roll=$null;return $true }
    $path=[EhkoSettings]::FileName
    $stamp=[IO.File]::GetLastWriteTimeUtc($path).Ticks
    $today=[datetime]::Today
    if ($configStamp -eq $stamp -and !$badSettings -and $today -eq $script:holidayDate){return $false}
    try {
        $new=[EhkoSettings]::Load()
        $theme=[EhkoHoliday]::Resolve($new.Holiday,$today)
        $themeChanged=$new.Personality -ne $options.Personality -or $theme.Id -ne $script:activeHoliday.Id -or $new.Holiday -ne $options.Holiday
        $changed=$new.Code -ne $options.Code -or $badSettings -or $themeChanged
        if($changed){$script:pendingStyle='';$script:roll=$null;$script:topicWindow=$null}
        if ($changed -and $aiModuleLoaded) {
            Stop-EhkoBatch
            if($new.Groq -ne $options.Groq){$script:groqState=''}
            if ($themeChanged -or $new.Priority -ne $options.Priority -or $new.RandomJokes -ne $options.RandomJokes -or $new.Groq -ne $options.Groq -or $new.ChromeCC -ne $options.ChromeCC -or $new.Titles -ne $options.Titles -or $new.Display -ne $options.Display -or !$new.AI) {
                $cache.Clear()
                $cooldowns.Clear()
                $script:nextRun=[DateTime]::MinValue
            }
        }
        if($changed -and ('ChromeCaption' -as [type])){[ChromeCaption]::Clear();$script:chromeTopic=''}
        $script:activeHoliday=$theme
        $script:holidayDate=$today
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
# With the tray disabled the dashboard exits. Wake the installed updater once per hour.
$script:nextUpdateCheck=[datetime]::UtcNow.AddHours(1)
function Invoke-WorkerUpdateCheck {
    if([datetime]::UtcNow -lt $script:nextUpdateCheck){return}
    $script:nextUpdateCheck=[datetime]::UtcNow.AddHours(1)
    $panel=$null
    if([Threading.Mutex]::TryOpenExisting('Local\EHKOAI_Control_Center',[ref]$panel)){$panel.Dispose();return}
    $homeDir=Join-Path $env:LOCALAPPDATA "Programs\EHKOAI"
    if($PSScriptRoot -eq $homeDir){
        Start-Process -FilePath (Join-Path $homeDir 'EHKOAI.exe') -ArgumentList '--hourly' -WorkingDirectory $homeDir -WindowStyle Hidden
    }
}
function Publish-EhkoState {
    try{Invoke-WorkerUpdateCheck}catch{Write-Verbose "Background update check unavailable"}
    try{[ActiveInstall]::Tick()}catch{}
    try {
        $mode=if(!$options.AI){'Off'}elseif(!$aiReady){'Unavailable'}elseif($options.Paused -or $badSettings){'Paused'}elseif($gameBlocked){'Game pause'}elseif($batch.cloud){'Groq generating'}elseif($batch){'Generating'}elseif(!$options.Groq){'Local only'}elseif($groqState){$groqState}else{'Ready'}
        $state=if($badSettings){'Settings error'}elseif($options.Paused){'Paused'}else{$engineState}
        if($mode -eq 'Local quota'){$mode='Local (Groq limit)'}
        $queued=0
        if($aiReady){foreach($q in $cache.Values){$queued+=$q.Count}}
        # Local dashboard selection is independent of the last Discord confirmation.
        $currentStream=''
        if($recapPage -and $options.Titles -and !$options.Paused -and !$badSettings -and $recapPage.Channel -match '^(?:[a-z0-9_]{1,25}|kick\.[a-z0-9_-]{1,25})$'){
            if(Test-MonitoredPage $recapPage){$currentStream=$recapPage.Channel.ToLowerInvariant()}
        }
        $viewed='0'
        if($currentStream -and $recapPage.Viewed -eq '1'){$viewed='1'}
        $ccState=if($options.ChromeCC){
            if(!('ChromeCaption' -as [type])){'Reader unavailable'}
            elseif(!$script:chromeSource){'Waiting for a shared stream or video'}
            else{[ChromeCaption]::State}
        }
        $fields=@($sessionStart,$state,$mode,$sentCount,$aiCount,$queued,$lastSeen,$shownSource,$shown,$options.Code,$PID,$script:intervalSeconds,$currentStream,$viewed,$script:kickInputs,$script:confirmedModel,$script:adapterReady,$script:pairStarts,$script:pairAccepted,$script:pairResult,$script:chromeTopic,$script:confirmedChrome,$script:roll.index,$script:roll.pages.Count,$ccState,$script:confirmedLookup)
        [EhkoBridge]::Publish(($fields -join [char]10))
    }catch{}
}
function Start-StreamPreparation {
    # Fill one current slot during the existing wait. Only the main loop can send.
    if(!$aiModuleLoaded -or !$aiReady -or !$options.AI -or !$options.Titles -or $options.Paused -or $badSettings -or $batch -or !$recapPage){return}
    if($options.Groq -and $groqWait -le [datetime]::UtcNow.Ticks){return}
    if($options.GamePause -and ([EhkoCpu]::GameRunning() -or [EhkoCpu]::BusyWindow())){return}
    $channel=$recapPage.Channel
    if(![EhkoRecap]::Sharing($channel)){return}
    $active=Get-CurrentPool
    if($active -notlike 'stream*' -or $recapPage.Channel -cne $channel -or !(Test-StatusWindow) -or ![EhkoRecap]::Sharing($channel)){return}
    $active=Resolve-EhkoPool $active
    Sync-MatchedLive
    $code=[EhkoRecap]::Read($channel)
    if($specificity -gt 0){$script:spotTopic=$twitchGame}
    Sync-ChromeTopic
    $topics=Get-GenerationTopics $code
    $code=$topics.code
    $subject=$topics.subject
    $cc=$topics.caption
    if($code -ge 0){
        $null=Select-EhkoPhrase -PrepareOnly -RefillOnly stream $last $code -Clues $subject -Game $twitchGame -Caption $cc -Topics $topics -DeliveryChannel $channel
    }else{
        $null=Select-EhkoPhrase -PrepareOnly -RefillOnly $active $last -Game $twitchGame -Caption $cc -Topics $topics
    }
}
function Wait-ForControl([double]$seconds,[switch]$WakeOnAI,[switch]$WatchActivity) {
    $until=[DateTime]::UtcNow.AddSeconds($seconds)
    $heartbeat=[datetime]::MinValue
    $nextCheck=[datetime]::UtcNow.AddSeconds(10)
    $eventCheck=[datetime]::UtcNow
    $prepared=$false
    # A generation wait can span multiple pages. Keep the original activity clock.
    $rotate=$WatchActivity -or $WakeOnAI
    while($true){
        if(Sync-EhkoSettings){return}
        if($sharedPage -and ![EhkoRecap]::Sharing($sharedPage.Channel)){return}
        if($shownMatch -and [datetime]::UtcNow -ge $heartbeat -and !(Test-MatchedLive)){return}
        if($WatchActivity -and $sharedPage -and $specificity -gt 0 -and [datetime]::UtcNow -ge $eventCheck){
            $eventCheck=[datetime]::UtcNow.AddSeconds(3)
            $pulse=[EhkoRecap]::Pulse($sharedPage.Channel)
            if(Test-StreamEvent $pulse $lastSeen $script:lastEventWake ([datetime]::UtcNow.Ticks)){
                # Wake generation early. The AI reads the current pulse after verification.
                $script:lastEventWake=[datetime]::UtcNow.Ticks
                return
            }
        }
        # Keep the inactivity clock independent of long rotation intervals.
        if($WatchActivity -and $shown -and [datetime]::UtcNow -ge $nextCheck -and [datetime]::UtcNow -lt $until){
            $script:titleHint=$script:originalHeadline=''
            $wasRandom=$script:randomJoke
            $current=Get-StatusPool
            if($wasRandom -and !$script:randomJoke){return}
            Update-ActivityTimeout (Test-EligibleActivity $current)
            $nextCheck=[datetime]::UtcNow.AddSeconds(10)
        }
        if($WakeOnAI -and $script:emptySince){Update-ActivityTimeout $false}
        if($rotate -and $roll -and [datetime]::UtcNow -lt $until -and [datetime]::UtcNow -ge $roll.next){
            Step-StatusPages
            $heartbeat=[datetime]::MinValue
        }
        if($WatchActivity -and !$prepared -and $shown -and $recapPage -and !$batch -and ($until-[datetime]::UtcNow).TotalSeconds -le 18){
            $prepared=$true
            try{Start-StreamPreparation}catch{Write-Verbose 'Stream preparation unavailable'}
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
            if($options.ChromeCC){Sync-ChromeTopic}
            Publish-EhkoState
            $heartbeat=[DateTime]::UtcNow.AddSeconds($(if($options.ChromeCC -and $script:chromeSource){1}else{2}))
        }
        $delay=($until-[DateTime]::UtcNow).TotalMilliseconds
        if($delay -lt 1){return}
        $cap=if($batch){500}else{1000}
        if($rotate -and $roll){
            $cap=[Math]::Min([double]$cap,[Math]::Max(1.0,($roll.next-[datetime]::UtcNow).TotalMilliseconds))
        }
        Start-Sleep -Milliseconds ([int][Math]::Min([double]$cap,$delay))
    }
}
