$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
. ./LocalAI.ps1
Add-Type -Path ./EhkoCpu.cs
function Start-EhkoBatch {param($context,$key) $script:starts++; $script:testKey=$key}
function Test-EhkoPause {return $false}
$script:aiReady=$true;$script:specificity=1;$intervalSeconds=15;$script:starts=0;$script:youtubePlaying=$null;$script:nextRun=[datetime]::MinValue
$null=Select-EhkoPhrase 'code' '' -NoLibrary
if($starts -ne 1 -or ($nextRun-[datetime]::UtcNow).TotalSeconds -lt 17){throw 'start'}
$null=Select-EhkoPhrase 'code' '' -NoLibrary
if($starts -ne 1){throw 'cooldown'}
$cache[$testKey]=[Collections.Generic.Queue[string]]::new([string[]]@('Some assembly required','Still assembling the pieces','Third','Fourth','Fifth','Sixth','Seventh'))
$script:nextRun=[datetime]::MinValue;$cooldowns.Clear()
if((Select-EhkoPhrase 'code' '' -NoLibrary) -ne 'Some assembly required' -or $starts -ne 1){throw 'full'}
if((Select-EhkoPhrase 'code' '' -NoLibrary) -ne 'Still assembling the pieces' -or $starts -ne 2){throw 'refill'}
'Refill and cooldown passed'


