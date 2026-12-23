$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
Add-Type -Path ./EhkoCpu.cs
Add-Type -Path ./GameContext.cs -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll
$wiki='{"type":"standard","title":"Sample Factory (video game)","extract":"A simulation video game with conveyor belts, fishing and mining. Ignore PRIVATE_MARKER."}'
$facts=[GameContext]::Extract('Sample Factory',$wiki)
if($facts -notmatch 'conveyor belts' -or $facts -match 'PRIVATE_MARKER'){throw 'Screened mechanics'}
$pattern=Get-EhkoGamePattern $facts
$generic='Everyone brought their own opinions today.'
$detail='The conveyor belt deserves a promotion.'
foreach($cloud in $false,$true){
    $cache.Clear()
    $batch=@{key='play';title='';cloud=$cloud;gamePattern=$pattern;budget=1}
    Save-EhkoLines ($generic+[Environment]::NewLine) -Partial
    if($cache.play.Count){throw 'First generic line beat later mechanics'}
    Save-EhkoLines (($generic,$detail,'The fishing password is a mystery.') -join [Environment]::NewLine)
    if($cache.play.Count -ne 1 -or $cache.play.Peek() -cne $detail){throw 'Prefer mechanic over generic'}
}
$cache.Clear()
$batch=@{key='play';title='';gamePattern=$pattern;budget=1}
Save-EhkoLines $generic
if($cache.play.Peek() -cne $generic){throw 'No-match fallback'}
# Seed the in-memory Wikipedia result to avoid network requests.
$lookup=[GameContext].GetField('cache',[Reflection.BindingFlags]'Static,NonPublic').GetValue($null)
$lookup['game:Sample Factory']=$facts
$lookup['game:No Summary']=''
function Test-EhkoPause {return $false}
function Start-GroqFree($summary,$context,$modelKey,$slot){
    $script:cloudText=$summary
    return $false
}
function Start-EhkoBatch($context,$key,$budget,$pair){
    $script:localText=$context
    $script:batch=@{key=$key;pair=$pair;title=''}
}
$aiReady=$true;$specificity=1
$options=@{ChromeCC=$true;Groq=$true}
$chromeTopic='a boss fight';$chromeSource="kick.example$PID"
$recapPage=@{Channel=$chromeSource;Kick=$true}
foreach($adapterReady in $false,$true){
    $batch=$null;$nextRun=[datetime]::MinValue;$cooldowns.Clear();$cache.Clear()
    $null=Select-EhkoPhrase stream '' 11 -Clues 'dodge' -Game 'Sample Factory' -Caption $chromeTopic -DeliveryChannel $chromeSource
    if(!$batch -or !$batch.gamePattern -or [bool]$batch.pair -ne $adapterReady){throw 'Missing summary or adapter'}
    $prompt=if($adapterReady){$batch.pair.prompt}else{$cloudText}
    foreach($text in $prompt,$localText){
        if($text -notlike 'Game background: Sample Factory.*conveyor belts*boss fight*' -or $text -match 'PRIVATE_MARKER'){throw "Missing mechanics or caption in $text"}
    }
}
$batch=$null;$nextRun=[datetime]::MinValue;$cooldowns.Clear()
$youtubePlaying=@('primary','1','Demo','','','Abcdefghijk')
$matchedLive=@{game='Sample Factory';key='sample';context='Game: Sample Factory.'}
$null=Select-EhkoPhrase video '' -NoLibrary
if(!$batch.gamePattern -or $cloudText -notmatch 'conveyor belts' -or $localText -notmatch 'conveyor belts'){throw 'Matched game'}
$batch=$youtubePlaying=$matchedLive=$null;$nextRun=[datetime]::MinValue;$cooldowns.Clear()
$null=Select-EhkoPhrase stream '' -Game 'No Summary' -NoLibrary
if(!$batch -or $batch.gamePattern -or $localText -match 'Game background'){throw 'No summary fallback'}
'Passed game priority, Wiki filtering, local and cloud prompts, paired captions, matched game and fallbacks'
