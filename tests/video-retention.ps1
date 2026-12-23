$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
. ./LocalAI.ps1
$script:aiReady=$true
$script:specificity=2
$script:nextRun=[datetime]::MaxValue
$script:youtubePlaying=@('primary','0','Steel','anvil','Forge School','Abcdefghijk')
$key=Get-EhkoVideoKey $youtubePlaying
$script:batch=@{slot=$key;key="$key|sub:anvil";cloud=$true;title=''}
$first='The anvil has requested a quieter workplace.'
Save-EhkoLines "$first`nThe hammer really made its point."
$script:batch=$null
foreach($topic in 'hammer','','steel'){
    $youtubePlaying[3]=$topic
    $joke=Select-EhkoPhrase 'video' ''
    if($joke -cne $first -or !$ytCue -or (Get-EhkoQueued) -ne 2){throw 'caption drift or premature dequeue'}
}
$youtubePlaying[5]='abcdefghijk'
if(Select-EhkoPhrase 'video' ''){throw 'same title, different video'}
$youtubePlaying[5]='Abcdefghijk'
$youtubePlaying[2]='Edited title'
$joke=Select-EhkoPhrase 'video' ''
if($joke -cne $first){throw 'title edited'}
Confirm-EhkoJoke $joke
if((Get-EhkoQueued) -ne 1 -or (Select-EhkoPhrase 'video' '') -ne 'The hammer really made its point.'){throw 'confirmation'}
$youtubePlaying[5]=''
$legacy=Get-EhkoVideoKey $youtubePlaying
$youtubePlaying[2]='Different title'
if((Get-EhkoVideoKey $youtubePlaying) -eq $legacy){throw 'legacy identity'}
'Video retention and confirmed delivery passed'
$video=@('primary','0','Example','','Channel','Abcdefghijk','20')
if((Get-EhkoVideoBudget $video 0 30 $false) -ne 0){throw 'too late'}
$video[6]='90'
if((Get-EhkoVideoBudget $video 0 30 $false) -ne 3){throw 'first generation'}
if((Get-EhkoVideoBudget $video 1 30 $true) -ne 1){throw 'queued refill'}
if((Get-EhkoVideoBudget $video 2 30 $true) -ne 0){throw 'full duration'}
if((Get-EhkoVideoBudget $video 0 60 $true) -ne 1){throw 'interval'}
$video[6]='5000'
if((Get-EhkoVideoBudget $video 5 30 $true) -ne 15){throw 'long video'}
$video[6]='0'
$video[1]='1'
if((Get-EhkoVideoBudget $video 0 30 $false) -ne 20){throw 'live stream'}
$script:batch=@{key='yt|test';cloud=$true;title='';budget=1}
Save-EhkoLines "The anvil has unionized again today.`nThe hammer still has a point."
if($cache['yt|test'].Count -ne 1){throw 'overshoot'}
'Duration-aware requests passed'
$options=@{AI=$true;ChromeCC=$true;Display='primary'}
$youtubePlaying=@('primary','1','Steel','','Forge School','Abcdefghijk')
$chromeSource='yt:Abcdefghijk';$chromeTopic='anvil'
$first='My anvil has taken up heavy metal.'
$at=[datetime]::UtcNow
$topics=Get-GenerationTopics -1 $at
$key=Get-EhkoVideoKey $youtubePlaying
$cache[$key]=[Collections.Generic.Queue[string]]::new([string[]]@($first))
$chromeTopic='hammer'
$topics=Get-GenerationTopics -1 $at.AddSeconds(119)
if((Select-EhkoPhrase video '' -Topics $topics) -cne $first){throw 'Dropped queued YouTube AI line'}
$topics=Get-GenerationTopics -1 $at.AddSeconds(120)
if($topics.caption -ne 'hammer' -or (Select-EhkoPhrase video '' -Topics $topics)){throw 'Expired YouTube cue'}
$youtubePlaying[5]='abcdefghijk';$chromeSource='yt:abcdefghijk';$chromeTopic='steel'
if((Get-GenerationTopics -1 $at.AddSeconds(121)).caption -ne 'steel'){throw 'Cross-video topic'}
'Chrome caption window and video isolation passed'
