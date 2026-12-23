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
$brief=Get-GameBrief 'Sample Factory' $facts 'fishing' 'conveyor belts'
if($brief.chat -ne 'fishing' -or $brief.caption -ne 'conveyor belts' -or $brief.targets.Count -ne 2){throw 'Matched live inputs missing'}
foreach($cloud in $false,$true){
    $cache.Clear()
    $batch=@{key='play';title='';cloud=$cloud;gameFirst=$true;gamePattern=$brief.pattern;targets=$brief.targets;budget=1}
    $winner='My conveyor belts bring fishing to the factory.'
    Save-EhkoLines ($detail+[Environment]::NewLine) -Partial
    if($cache.play){throw 'Published before comparison'}
    Save-EhkoLines (($detail,$winner) -join [Environment]::NewLine)
    if($cache.play.Peek() -ne $winner){throw 'Two mechanics should outrank one'}
}
$single=Get-GameBrief 'Demo' 'Game features include fishing.' 'baking' 'guitar'
if($single.targets.Count -ne 1 -or $single.text -match 'guitar|baking|both terms'){throw 'Single mechanic prompt'}
$cache.Clear()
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
    if(!$batch.gameFirst -or !$batch.gamePattern -or $batch.pair){throw 'Game summary should override paired chat prompt'}
    foreach($text in $cloudText,$localText){
        if($text -notlike 'Game: Sample Factory. Mechanics:*conveyor belts*' -or $text -match 'PRIVATE_MARKER|dodge|boss fight'){throw "Distractor leaked or mechanics missing in $text"}
    }
    if($gameInput.caption -or $gameInput.chat -or $batch.kickSubject){throw 'Ignored clue marked as used'}
    Save-EhkoLines ('The conveyor belts are winning a boss fight.'+[Environment]::NewLine)
    if($cache[$batch.slot]){throw 'Rejected clue survived as a punchline'}
    Save-EhkoLines ($generic+[Environment]::NewLine)
    if($cache[$batch.slot]){throw 'Chat-only line escaped the game filter'}
    Save-EhkoLines ($detail+[Environment]::NewLine)
    if($cache[$batch.slot].Peek().Trim() -ne $detail){throw 'Missing game-based joke'}
    $display=[EhkoRecap]::Compose('kick.example',2,11,'Sample Factory',$detail)
    if($display -cne "example | Sample Factory | $detail"){throw 'Unrelated chat prefix'}
}
$batch=$null;$nextRun=[datetime]::MinValue;$cooldowns.Clear()
$youtubePlaying=@('primary','1','Demo','','','Abcdefghijk')
$matchedLive=@{game='Sample Factory';key='sample';context='Game: Sample Factory.'}
$null=Select-EhkoPhrase video ''
if(!$batch.gamePattern -or $cloudText -notmatch 'conveyor belts' -or $localText -notmatch 'conveyor belts'){throw 'Matched game'}
$batch=$youtubePlaying=$matchedLive=$null;$nextRun=[datetime]::MinValue;$cooldowns.Clear()
$null=Select-EhkoPhrase stream '' -Game 'No Summary'
if(!$batch -or $batch.gamePattern -or $localText -match 'Game background'){throw 'No summary fallback'}
'Passed game priority, Wiki filtering, local and cloud prompts, paired captions, matched game and fallbacks'
