$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
[EhkoSettings]::FileName=Join-Path (New-Item -Type Directory -Path ("work/jokes-"+[guid]::NewGuid())).FullName settings.ini
$options=[EhkoSettings]::new()
$options.Priority='RGKTY'
$options.Personality='shuffle'
$options.RatedJokes=$false;$options.Save()
if([EhkoSettings]::Load().Code -cne $options.Code){throw 'Rating switch persistence'}
$brief=New-RandomJokePrompt
if((Add-EhkoThemes $brief -RandomStatus) -match 'original standalone'){throw 'Disabled lookup'}
$options.RatedJokes=$true
foreach($v in [EhkoStyle]::Choices){
 $options.Personality=$v.Id
 $prompt=Add-EhkoThemes $brief -RandomStatus
 $group=if($v.Id -eq 'shuffle'){$lastVoice}else{$v.Id}
 if(!$ratedTopics[$group] -or $lastIdeaGroup -ne $group -or $prompt -notmatch 'original standalone jokes' -or !$prompt.Contains($recentIdeas[0])){throw "Style $group"}
}
$options.Personality='default'
foreach($h in [EhkoHoliday]::Choices|Select-Object -Skip 2){
 $activeHoliday=$h
 $prompt=Add-EhkoThemes $brief -RandomStatus
 if(!$ratedTopics[$h.Id] -or $lastIdeaGroup -ne $h.Id -or !$prompt.Contains($h.Label)){throw "Holiday $($h.Id)"}
}
$activeHoliday=$null
if((Add-EhkoThemes 'A game about chess') -ne 'A game about chess'){throw 'Other activities affected'}
$short='Why did coffee retire? It was tired of the daily grind.'
$short=$short.TrimEnd('.').PadRight(59,'s')+'.'
$long=$short.TrimEnd('.')+'s.'
foreach($cloud in $false,$true){
 $cache.Clear();$batch=@{key='1|random||';title='';cloud=$cloud}
 $null=Save-EhkoLines (@($long,$short,'Why do clocks need a holiday?') -join [environment]::NewLine)
 if($cache[$batch.key].Count -ne 1 -or $cache[$batch.key].Peek() -cne $short){throw 'Length or incomplete question filter'}
}
'Passed style and holiday lookups, opt-out, activity isolation and 60-character boundary'
if($referenceLines.Count -ne 1000 -or !$jokeGroups.nature.Count){throw 'Missing catalog'}
$records=[IO.File]::ReadAllText((Resolve-Path jokes/top-1000.json))|ConvertFrom-Json
$seen=@{};$last=[int]::MaxValue;$rank=0
foreach($j in $records){
 if($j.rank -ne (++$rank) -or $j.score -gt $last -or $seen[$j.id] -or $j.text.Length -gt 160){throw 'Invalid rank or duplicate'}
 $last=$j.score;$seen[$j.id]=$true
 if(Test-RandomPunchline $j.text){throw 'Reference copy accepted'}
}
if(!(Get-RatedIdea 'nature').rank){throw 'Catalog not used'}
$cache.Clear();$batch=@{key='1|random||';title=''}
$null=Save-EhkoLines ("An ordinary bird in the forest."+[environment]::NewLine+"Why hire a broom? It sweeps elections!"+[environment]::NewLine+"Why did the bee quit?"+[environment]::NewLine+"It hated the *buzz*.")
if($cache[$batch.key].Count -ne 1 -or $cache[$batch.key].Peek() -cne 'Why did the bee quit? It hated the buzz.'){throw 'Setup and answer pairing'}
'Passed 1000 reference ranks, exact copy rejection, phrase rejection and split answer recovery'
