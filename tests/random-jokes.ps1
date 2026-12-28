$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
Add-Type -Path ./EhkoCpu.cs
function Get-CurrentPool {return $detectedCase}
function Test-EhkoPause {return $false}
function Start-GroqFree($summary,$context,$modelKey,$slot){$script:cloudText=$summary;return $false}
function Start-EhkoBatch($context,$key){$script:localText=$context;$script:batch=@{key=$key;title=''}}
$options=@{RandomJokes=$true;AI=$true;Groq=$true;ChromeCC=$true;Titles=$true}
$specificity=2;$aiReady=$true
foreach($detectedCase in 'code','panel','hold','wander','social','other','make','rhythm','article'){
 $script:youtubePlaying=@('primary','1','PRIVATE_MARKER','','','Abcdefghijk')
 $script:watchPage=$true
 $script:recapPage=@{Channel='PRIVATE_MARKER'}
 $script:matchedLive=@{game='PRIVATE_MARKER'}
 $script:spotTopic=$script:spotExcerpt=$script:titleHint=$script:originalHeadline=$script:twitchGame=$script:chromeTopic='PRIVATE_MARKER'
 if((Get-StatusPool) -ne 'random' -or !$randomJoke -or !(Test-StatusWindow) -or (Get-PageSource) -ne 'random'){throw 'No generic activity'}
 if($youtubePlaying -or $watchPage -or $recapPage -or $matchedLive -or $chromeTopic -or $titleHint -or $twitchGame -or $spotTopic){throw 'Old context retained'}
}
$activeHoliday=[EhkoHoliday]::Resolve('newyear',[datetime]::Today)
$nextRun=[datetime]::MinValue
$null=Select-EhkoPhrase random ''
foreach($text in $localText,$cloudText){
 if($text -notmatch 'standalone jokes' -or $text -match 'PRIVATE_MARKER' -or (Add-EhkoThemes $text) -notmatch 'countdown'){throw 'Random prompt leak or missing theme'}
}
$null=Save-EhkoLines ("My toaster refused to work today."+[environment]::NewLine+"Why toast at midnight? My bread wanted a raise.")
$batch=$null;$nextRun=[datetime]::MaxValue
if((Select-EhkoPhrase random '') -ne 'Why toast at midnight? My bread wanted a raise.'){throw 'Themed random delivery'}
$options.RandomJokes=$false
if((Test-StatusWindow) -or (Get-StatusPool) -ne 'hold' -or $randomJoke){throw 'Idle jokes disabled'}
foreach($detectedCase in 'play','idle','video','video-baking','stream','stream-Chess'){
 if((Get-StatusPool) -ne $detectedCase -or $randomJoke){throw 'Lost normal activity'}
}
$options.RandomJokes=$true;$detectedCase='hold';$options.AI=$false
if((Get-StatusPool) -eq 'random'){throw 'AI off'}
$options.AI=$true;$options.Paused=$true
if((Get-StatusPool) -eq 'random'){throw 'Paused'}
'Passed random context isolation, holiday, queue delivery and game/video/stream priority'
