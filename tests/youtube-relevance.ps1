$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
. ./LocalAI.ps1
$script:aiReady=$true
$script:nextRun=[datetime]::MaxValue
$options=@{ChromeCC=$false}
$script:youtubePlaying=@('primary','0','Welding a steel frame','','','Abcdefghijk')
$catLine='My cat wants to supervise the welding.'
$good='Catching sparks is a terrible hobby.'
foreach($mode in 0,1,2){
    $script:specificity=$mode
    $key=Get-EhkoVideoKey $youtubePlaying
    $script:batch=@{slot=$key;key=$key;cloud=($mode -eq 2);title=''}
    Save-EhkoLines "$catLine`n$good`n"
    $script:batch=$null
    $result=Select-EhkoPhrase 'video' '' -NoLibrary
    if($result -cne $good -or $cache[$key].Count -ne 1){throw "Unrelated joke or lost valid line in mode $mode"}
}
function Test-QueuedJoke([string]$line,[bool]$allow){
    $key=Get-EhkoVideoKey $youtubePlaying
    $cache[$key]=[Collections.Generic.Queue[string]]::new()
    $cache[$key].Enqueue($line)
    $result=Select-EhkoPhrase 'video' '' -NoLibrary
    if([bool]$result -ne $allow){throw "Unexpected decision for $line"}
}
Test-QueuedJoke 'The kitten is purring again.' $false
Test-QueuedJoke 'The catapult won its category.' $true
Test-QueuedJoke 'The dog chases its tail.' $false
$youtubePlaying[2]='Puppy training'
Test-QueuedJoke 'The dog chases its tail.' $true
Test-QueuedJoke $catLine $false
$youtubePlaying[2]='Funny kittens'
Test-QueuedJoke $catLine $true
$youtubePlaying[2]='Wildlife documentary'
$youtubePlaying[3]='big cats'
Test-QueuedJoke $catLine $false
$youtubePlaying[3]=''
Test-QueuedJoke $catLine $false
$script:chromeTopic='big cats'
Test-QueuedJoke $catLine $false
$options.ChromeCC=$true
$script:chromeSource='yt:other'
Test-QueuedJoke $catLine $false
$script:chromeSource='yt:Abcdefghijk'
Test-QueuedJoke $catLine $true
foreach($poolName in $phrases.Keys){
    if($phrases[$poolName] -match '\bcat(s)?\b'){throw "Cat fallback in $poolName"}
}
'YouTube relevance, changing captions, opt-in, word boundaries and library checks passed'
