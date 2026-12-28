$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
$options=[EhkoSettings]::new()
$records=[IO.File]::ReadAllText((Resolve-Path jokes/top-1000.json)).Replace("`r`n","`n")
$bytes=[Text.Encoding]::UTF8.GetBytes($records)
$catalog=@{lines=@{};task=[Threading.Tasks.Task]::FromResult($bytes)}
$jokeFeed.catalog=$catalog
Read-JokeFeed catalog
if($catalog.lines.Count -ne 1000){throw 'Catalog hash failed'}
$dadLine='What do clouds wear? Thunderwear.'
$sample=@{results=@(@{joke=$dadLine},@{joke='Visit example.com to join!'},@{joke='Just a passing thought.'},@{joke=('X'*61)}) ;total_pages=3}|ConvertTo-Json
$jokeFeed.dad=@{lines=@{};task=[Threading.Tasks.Task]::FromResult([Text.Encoding]::UTF8.GetBytes($sample))}
$options.Personality='dad'
if((Get-OnlineJoke '') -ne $dadLine -or $pickedFeed -ne 'dad' -or $jokeFeed.dad.lines.Count -ne 1){throw 'Dad filtering'}
Confirm-OnlineJoke $dadLine
$jokeFeed.dad.retry=[datetime]::MaxValue
# Preload empty term responses so automated tests never access the network.
foreach($key in $jokeTerms.Keys){$jokeFeed[$key]=@{lines=@{};retry=[datetime]::MaxValue}}
foreach($v in [EhkoStyle]::Choices){
 if($v.Id -notin 'default','shuffle','dad' -and (!$jokeTerms[$v.Id] -or !$onlineRanks[$v.Id])){throw "Missing style $v"}
 $options.Personality=$v.Id;$activeHoliday=$null
 $first=Get-OnlineJoke ''
 if(!$first -or $first.Length -gt 60 -or $pickedFeed -ne 'catalog'){throw "No match $v"}
 Confirm-OnlineJoke $first
 $second=Get-OnlineJoke $first
 if(!$second -or $first -eq $second){throw "Repeated $v"}
}
$stored=$catalog.lines
$count=0
foreach($h in [EhkoHoliday]::Choices|Select-Object -Skip 2){
 $activeHoliday=$h
 if(!$jokeTerms[$h.Id]){throw "Missing holiday query $h"}
 $term=$jokeTerms[$h.Id].Split('|')[0]
 foreach($v in [EhkoStyle]::Choices){
    $options.Personality=$v.Id
    $script:pendingStyle=if($v.Id -eq 'shuffle'){'wizard'}else{''}
    $voice=if($pendingStyle){$pendingStyle}else{$v.Id}
    $keyword=if($voice -in 'dad','default'){'toast'}else{$jokeTerms[$voice].Split('|')[0]}
    $line=ConvertTo-ShortJoke "What about $term and $($keyword)? A twist."
    if(!$line){throw "Invalid test terms $term / $keyword"}
    $jokeFeed[$h.Id].lines=@{$line=$line}
    $catalog.lines=@{}
    $result=Get-OnlineJoke ''
    if($result -ne $line -or ($voice -ne 'default' -and $pickedMatch -ne 'both')){throw "Lost combination $h / $v ($pickedMatch)"}
    Confirm-OnlineJoke $result
    if(!$confirmedLookup.Contains($h.Label)){throw 'Lost confirmation'}
    $count++
 }
 $jokeFeed[$h.Id].lines=@{}
}
$catalog.lines=$stored
$options.Personality='pirate'
$activeHoliday=[EhkoHoliday]::Resolve('christmas',[datetime]::Today)
$exact='Where does Santa keep his pirate hat? In the sleigh.'
$jokeFeed.christmas.lines=@{$exact=$exact}
if((Get-OnlineJoke '') -ne $exact -or $pickedMatch -ne 'both'){throw 'One exact match must win'}
if(!(Get-OnlineJoke $exact) -or $pickedMatch -ne 'style'){throw 'Expected style before holiday'}
$catalog.lines=@{}
$jokeFeed.christmas.lines=@{'Why does Santa fly? He sleighs.'='Why does Santa fly? He sleighs.'}
if(!(Get-OnlineJoke '') -or $pickedMatch -ne 'holiday'){throw 'Holiday fallback'}
$activeHoliday=$null
if(Get-OnlineJoke ''){throw 'Stale holiday carried over'}
"Passed $count simulated holiday and style pairs and exact, style, holiday ordering"
foreach($bad in 'A sentence without a payoff.','Why did it stop?','Visit my site. Click here!','One setup? https://bad.invalid','Are we there? Or here?',('What is it? '+('a'*49))){
 if(ConvertTo-ShortJoke $bad){throw 'Unsafe or long joke passed'}
}
$jokeFeed.catalog=@{lines=@{};task=[Threading.Tasks.Task]::FromResult([byte[]](1,2,3))}
Read-JokeFeed catalog
if($jokeFeed.catalog.lines.Count -or $jokeFeed.catalog.retry -le [datetime]::UtcNow){throw 'Untrusted catalog'}
'Passed online lookup selection, Dad filtering, style coverage, no immediate repeat and catalog integrity'
