$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
function Test-StatusWindow {return $valid}
function Send-Frame($op,$body){
    $request=$body | ConvertFrom-Json
    if($op -ne 1 -or $request.cmd -ne 'SET_ACTIVITY' -or $request.args.pid -ne $PID -or
        'activity' -notin $request.args.PSObject.Properties.Name -or $null -ne $request.args.activity){throw 'Wrong clear request'}
    $script:frames++
}
function Receive-Frame {return @{nonce=$nonce;evt=$(if($reject){'ERROR'})}}
function Publish-EhkoState {$script:updates++}
$options=@{Paused=$false}
$valid=$true
foreach($pool in 'panel','hold','wander',''){
    if(Test-EligibleActivity $pool){throw "Unexpected eligibility: $pool"}
}
foreach($pool in 'play','idle','stream','video','code'){
    if(!(Test-EligibleActivity $pool)){throw "Missing eligibility: $pool"}
}
$valid=$false
if(Test-EligibleActivity 'stream'){throw 'Unverified stream'}
$start=[datetime]::UtcNow
$frames=$updates=0
Update-ActivityTimeout $false $start
if($emptySince){throw 'Timer without activity'}
$shown='sample';$shownSource='kickCC';$kickInputs='example';$lastSeen=1;$sharedPage=@{Channel='example'}
Update-ActivityTimeout $false $start
Update-ActivityTimeout $false $start.AddMilliseconds(299999)
Update-ActivityTimeout $true $start.AddSeconds(300)
Update-ActivityTimeout $false $start.AddSeconds(301)
$options.Paused=$true
Update-ActivityTimeout $false $start.AddSeconds(602)
$options.Paused=$false
Update-ActivityTimeout $false $start.AddSeconds(603)
Update-ActivityTimeout $false $start.AddSeconds(902)
if($frames -or !$shown){throw 'Premature clear'}
$reject=$true
try{Update-ActivityTimeout $false $start.AddSeconds(903)}catch{if($_.Exception.Message -ne 'Discord could not clear activity'){throw}}
if($frames -ne 1 -or !$shown -or !$emptySince -or $updates){throw 'Failed clear lost state'}
$reject=$false
Update-ActivityTimeout $false $start.AddSeconds(904)
Update-ActivityTimeout $false $start.AddSeconds(1300)
if($frames -ne 2 -or $updates -ne 1 -or $shown -or $shownSource -or $kickInputs -or $sharedPage -or $lastSeen -or $emptySince){throw 'Clear state or duplicate'}
'Five-minute activity timeout, recovery, pause, rejection and retry passed'
