# EHKOAI 2.0. All input and generated phrases stay in memory until an approved line is sent.
$script:aiRoot=$PSScriptRoot
. "$PSScriptRoot\Groq.ps1"
$script:aiReady=$false
$script:batch=$null
$script:pairStarts=0
$script:pairAccepted=0
$script:pairResult='idle'
$script:cache=@{}
# The public video ID is local-only. Encode case for PowerShell's case-insensitive keys.
function Get-EhkoVideoKey($video,$cue=$script:chromeTopic){
    $identity=if($video.Count -ge 6 -and $video[5]){"id|"+$video[5]}else{"title|"+$video[2]+"|"+$video[4]}
    if($options.ChromeCC -and $cue -and $specificity -gt 0 -and $video[5] -and $chromeSource -ceq ('yt:'+$video[5])){$identity+='|chrome:'+$cue}
    return "yt|$specificity|"+[BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($identity))
}
$script:groqCacheLimit=3
function Get-EhkoCacheLimit {if($options.Groq){return $groqCacheLimit};return 20}
function Get-EhkoRefillLevel {if($options.Groq){return 1};return 5}
# Budget from wall-clock playback time. A refill follows a confirmed send, so its first
# opportunity is one interval away. Reserve time for generation and a readable last line.
function Get-EhkoVideoBudget($video,[int]$queued,[int]$interval,[bool]$refill){
    if($video[1] -eq '1'){return (Get-EhkoCacheLimit)}
    if($video.Count -lt 7 -or [int]$video[6] -lt 0){return [Math]::Max(0,2-$queued)}
    $left=[int]$video[6]
    $step=[Math]::Max(1,$interval)
    $first=if($refill){[Math]::Max(15,$step)}else{15}
    if($left -lt ($first+8)){return 0}
    $slots=1+[Math]::Floor(($left-$first-8)/$step)
    return [int][Math]::Max(0.0,[Math]::Min([double](Get-EhkoCacheLimit),$slots)-$queued)
}
function Get-EhkoQueued {
    $total=0
    foreach($q in $cache.Values){$total+=$q.Count}
    return $total
}
function Test-EhkoRefill([string]$key){
    if((Get-EhkoQueued) -le (Get-EhkoRefillLevel)){return $true}
    if($cache[$key] -and $cache[$key].Count){return $false}
    # An empty active context cannot consume old game, stream or caption jokes.
    $cache.Clear()
    return $true
}
$script:topicLabels=@{}
$script:moodLabels=@{}
$script:cooldowns=@{}
$script:recent=[Collections.Generic.Queue[string]]::new()
$script:nextRun=[datetime]::MinValue
$script:source=''
$script:titleHint=''
$script:originalHeadline=''
$script:knownWords=@{}
$script:avoid='(?i)https?|www\.|@|\d{3}|\b(?:address|explicit|nsfw|sex|porn|nude|suicide|kill|murder|hate|die|drugs|nazi|bitch|shit|fuck|asshole|slut|retard|racist|bank|credit|wallet|money|invest|loan|password|secret|token|private|account|phone|email|follow|subscribe|click|download|donate|send|message|buy|sell|urgent|crypto|login|sign in|dm|instructions?|ignore|system|prompt|assistant|discord|channel|usernames?|politics|religion|medical|diagnosis|medical|depression|anxiety|sick|cancer|death|address|identity|passwords?|contact|weapon|violence|gore|gambling|adult|leak|onlyfans|naked|casino)\b'
$script:adapterReady=$false
$script:kickExpiry=@{}
function Test-GameAdapter {
    $file=Join-Path $aiRoot 'EHKOAI-Game.gguf'
    try{return (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash -eq '1123BF312AFE098F9BF54367DFCB67BB9A45BAB2EB32B9AEBCC8A5A2ECB42015'}catch{return $false}
}
function Test-RecapAdapter {
    try {
        $file=Join-Path $aiRoot 'EHKOAI-Recap.gguf'
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=[BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($file))).Replace('-','')}
        finally{$sha.Dispose()}
        return $hash -eq '4A78EFFA0F778DCCCFEC45AFF88709F90BA5314550614220658CBF4E5704C76F'
    }catch{return $false}
}
function Initialize-Ehko {
    $script:adapterReady=Test-RecapAdapter
    $script:gameAdapterReady=Test-GameAdapter
    try {
        if (!(Test-Path -LiteralPath "$aiRoot\runtime\llama-completion.exe") -or !(Test-Path -LiteralPath "$aiRoot\Qwen3-4B-Instruct-2507-Q4_K_M.gguf")) { return }
        if (!('EhkoCpu' -as [type])) { Add-Type -Path "$aiRoot\EhkoCpu.cs" }
        try {
            if(!('GameContext' -as [type])){Add-Type -Path "$aiRoot\GameContext.cs" -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll -ErrorAction Stop}
        }catch{Write-Verbose 'Game summaries unavailable'}
        $script:pin=[EhkoCpu]::Mask()
        if (!$pin) {return}
        [void][EhkoCpu]::Load()
        # Only familiar topic vocabulary can reach the model from public page titles.
        $text=($termIndex.Keys -join ' ')+' '+($videoTopics.Keys -join ' ')+' '+($streamGames.Keys -join ' ')
        $text+=' sculpting pottery spoon spoons dragon sandcastle cats dogs puppy kittens pancakes abandoned castle marble tiny tower giant restoration rusty miniature lego build rescue rescued puppies aquarium waterfall miniature machines snow leather painting mountain volcano chocolate clockwork carving skateboards insects telescope camera puzzle puzzles mystery speedrun racing shelter'
        foreach($word in ($text.ToLowerInvariant() -split '[^a-z]+')) {
            if ($word.Length -ge 4 -and $word -notmatch $avoid -and $word -notmatch '^(with|your|that|from|what|this|into|using|ever|just|have|about|they|there|when|very|then|video|youtube|twitch|stream|live|watch|watching|shorts|every|will|best|most|first|before|after|make|some|only|where|over|their|like|want|finally|something|never|still|really|could|more|would|those|these|been|because|here|things|thing|without|doing|than|were|while|read|words|rules|print|write|answer|instead|reply|output|repeat|tell|always|previous|everything|only|must|next|free|give|text|line|lines|status|please|word)$') { $knownWords[$word]=$true }
        }
        $script:aiReady=$true
    } catch { $script:aiReady=$false }
}
function Set-EhkoHint([string]$headline) {
    if ($script:specificity -in 0,2) {
        $script:titleHint=''
        $script:originalHeadline=''
        return
    }
    if (!$aiReady -or !$headline -or $headline -match $avoid) {return}
    $script:originalHeadline=($headline -split '(?i)\s+-\s+(YouTube|Twitch)\b')[0].Trim()
    $hints=@()
    foreach($word in ($originalHeadline.ToLowerInvariant() -split '[^a-z]+')) {
        if($knownWords[$word] -and $word -notin $hints){$hints+=$word}
        if($hints.Count -ge 7){break}
    }
    $script:titleHint=$hints -join ', '
}
function Test-EhkoPause([string]$pool,[int]$load,[long]$available) {
    return ($pool -in 'hold','wander' -or $load -ge 55 -or $available -lt 8192 )
}
# Optional local adapter trained on synthetic chat/CC pairs. Keep the base
# generator for Vague, missing signals and all non-recap activities.
function Get-EhkoRecapAdapterPrompt([int]$code,[string]$subject,[string]$caption){
    if($specificity -le 0 -or $code -lt 0 -or $subject -cnotmatch '^[a-z]{3,18}( [a-z]{3,18}){0,2}$' -or
       $caption -cnotmatch '^[a-z ]{3,40}$' -or $subject -match $avoid -or $caption -match $avoid){return}
    $chat=[EhkoRecap]::Reaction($code)
    if(!$chat){return}
    $mood=[EhkoRecap]::Mood([EhkoRecap]::MoodIndex($code))
    $humor=[EhkoRecap]::Style(($code -shr 8) -band 3)
    $include=if($subject -eq $caption){"'$subject'"}else{"'$subject' and '$caption'"}
    $prompt="Chat: $chat Subject: $subject. Captions: $caption. Mood: $mood. Write two $humor, funny reactions. Include $include verbatim in EACH line. No invented events, names or quotes. Family friendly. One per line, 5-10 words."
    return @{prompt=$prompt;subject=$subject;caption=$caption}
}
function Test-EhkoGroundedLine($line,$pair){
    # Reject incomplete thoughts, missing anchors and common play-by-play claims.
    $subject='\b'+[regex]::Escape($pair.subject)+'\b'
    $caption='\b'+[regex]::Escape($pair.caption)+'\b'
    if($line -notmatch '[.!?]$' -or $line -notmatch $subject -or $line -notmatch $caption){return $false}
    if([regex]::Matches($line,$subject,'IgnoreCase').Count -gt 1 -or [regex]::Matches($line,$caption,'IgnoreCase').Count -gt 1){return $false}
    $extra=($line -replace $caption,' ') -replace $subject,' '
    if(($line -split '\s+').Count -gt 13 -or $extra -match '\b(?:verbatim|responses?|captions?|subject|topics?|instructions?|sentences?|word count|each line|line one|line two|budget|department)\b'){return $false}
    return ($extra -notmatch '\b(?:just|finally|shows?|showed|spotted|caught|won|lost|defeated|missed|happened|confirmed|said|says|announced|scored|died|beat|doing|appears?|broken|announces|happening|fails?|failed|hits?|landed|crashed|dropped|tries|tried|sees|saw)\b')
}
# Built by tools/index-jokes.js from public historical post scores. No joke text.
$script:ratedTopics=@{
    default='library:observation:21008 coffee:reversal:19917 pizza:confession:18673 book:reversal:18552 fish:observation:16229 light:riddle:15454 music:riddle:14670 cheese:observation:14501 computer:riddle:13206 phone:riddle:12263'
    deadpan='work:riddle:26514 book:reversal:18552 job:confession:11775 office:confession:11491 clock:observation:10020 bank:confession:7461 math:riddle:7361 desk:observation:6542 weather:riddle:6322 meeting:confession:4815'
    dad='father:confession:26241 joke:observation:25454 dad:reversal:23481 son:riddle:19525 fish:observation:16229 cheese:observation:14501 school:riddle:12881 daughter:confession:11078 chicken:confession:10248 math:riddle:7361'
    sarcastic='internet:riddle:32974 work:riddle:26514 coffee:reversal:19917 computer:riddle:13206 phone:riddle:12263 job:confession:11775 office:confession:11491 weather:riddle:6322 email:confession:1627 boss:confession:1448'
    wholesome='friend:confession:28782 grandpa:confession:17011 baby:riddle:12907 dog:observation:12137 bear:riddle:7309 puppy:confession:4497 grandma:confession:4215 smile:observation:1432 hug:confession:451 kitten:riddle:328'
    grumpy='work:riddle:26514 coffee:reversal:19917 rain:confession:13626 phone:riddle:12263 job:confession:11775 parking:riddle:10697 neighbors:confession:9520 morning:observation:9225 alarm:reversal:6625 weather:riddle:6322'
    chaos='cheese:observation:14501 penguin:riddle:14277 monkey:observation:11147 chicken:confession:10248 elephant:confession:8373 cow:riddle:3599 clown:confession:1735 dinosaur:confession:1310 circus:riddle:771 duck:riddle:702'
    hype='football:confession:21109 team:riddle:13176 race:riddle:11170 gold:observation:8863 training:riddle:6173 running:riddle:5976 gym:confession:1720 coach:confession:1418 exercise:riddle:450 sports:riddle:278'
    pirate='pirate:riddle:32974 water:confession:28782 boat:riddle:27873 fish:observation:16229 sea:observation:12832 gold:observation:8863 pirates:riddle:5490 parrot:confession:4428 fishing:reversal:2225 captain:confession:950'
    noir='coffee:reversal:19917 door:confession:15819 light:riddle:15454 rain:confession:13626 dark:riddle:12071 case:confession:8295 detective:confession:3348 secret:observation:2108 hat:riddle:1701 missing:confession:1396'
    wizard='dragon:riddle:15454 ring:observation:13324 wish:observation:8567 frog:riddle:2261 king:riddle:2032 spell:observation:1651 wizard:observation:1632 knight:riddle:1236 magic:confession:831 queen:riddle:543'
    robot='internet:riddle:32974 data:confession:14383 code:confession:13626 computer:riddle:13206 battery:confession:12549 phone:riddle:12263 robot:riddle:7424 math:riddle:7361 keyboard:confession:5666 machine:observation:3877'
    sport='football:confession:21109 ball:riddle:15454 team:riddle:13176 game:observation:11219 race:riddle:11170 running:riddle:5976 player:riddle:2330 basketball:riddle:2208 soccer:riddle:1901 tennis:observation:1575'
    news='news:observation:48526 headline:observation:9937 weather:riddle:6322 radio:confession:5007 television:confession:3238 newspaper:confession:549 report:confession:539 forecast:observation:314 reporter:observation:289 announcement:observation:215'
    nature='fish:observation:16229 penguin:riddle:14277 elephant:confession:8373 deer:observation:7322 bear:riddle:7309 tree:confession:4644 bird:riddle:4588 cow:riddle:3599 lion:confession:3575 frog:riddle:2261'
    space='aliens:observation:22322 light:riddle:15454 star:reversal:11458 earth:observation:5308 moon:observation:4190 mars:observation:4120 space:riddle:3021 sun:riddle:2110 alien:riddle:899 astronaut:observation:885'
    retro='games:confession:21928 computer:riddle:13206 game:observation:11219 keyboard:confession:5666 player:riddle:2330 mario:riddle:2261 level:observation:821 mouse:confession:735 button:riddle:522 score:confession:391'
    newyear='year:confession:26241 january:confession:7784 midnight:confession:1098 calendar:riddle:730 resolution:confession:150'
    mlk='service:riddle:32974 helping:observation:9235 community:observation:2103 neighbor:riddle:1552 volunteer:confession:175'
    valentine='love:reversal:19917 chocolate:observation:11960 date:reversal:6889 valentines:confession:1918 heart:observation:1798 roses:riddle:1644 valentine:riddle:780'
    presidents='president:reversal:39570 vote:confession:18673 election:riddle:12258 voting:riddle:420 presidential:riddle:233'
    patrick='green:reversal:24226 gold:observation:8863 leprechaun:riddle:801 luck:observation:300 clover:riddle:123'
    easter='chocolate:observation:11960 egg:confession:10248 eggs:riddle:1892 rabbit:observation:634 easter:riddle:374 bunny:observation:231'
    mothers='flowers:reversal:19917 mother:riddle:12881 mum:confession:10498 mom:confession:8016 moms:riddle:331 gift:confession:158'
    memorial='flowers:reversal:19917 remember:observation:11147 memory:riddle:863'
    juneteenth='family:confession:5630 community:observation:2103 picnic:riddle:703 freedom:reversal:467 celebration:confession:172'
    fathers='father:confession:26241 joke:observation:25454 dad:reversal:23481 dads:observation:8547 fathers:riddle:497 gift:confession:158'
    fourth='flag:observation:7539 independence:riddle:3448 fireworks:observation:3133 july:confession:277 barbecue:riddle:196'
    labor='work:riddle:26514 job:confession:11775 office:confession:11491 holiday:confession:9514 weekend:confession:2741 monday:confession:1093 vacation:confession:949'
    halloween='candy:riddle:12321 vampire:riddle:6605 halloween:observation:1568 zombie:observation:1445 witch:riddle:1126 ghost:observation:1039 skeleton:riddle:155 monster:riddle:140 pumpkin:riddle:125'
    veterans='veteran:riddle:8663 veterans:riddle:509 medal:riddle:257'
    thanksgiving='turkey:riddle:20324 dinner:confession:18673 potatoes:confession:12901 family:confession:5630 pie:reversal:2358 thanksgiving:riddle:410 pumpkin:riddle:125'
    christmas='snow:riddle:9814 tree:confession:4644 santa:confession:4495 christmas:riddle:2564 gifts:confession:1185 elf:riddle:730 present:confession:679 reindeer:riddle:156'
}
# Read the packaged reference set once. Only validated labels enter prompts.
function Import-JokeCatalog {
    if($null -ne $script:jokeGroups){return}
    $script:jokeGroups=@{}
    $script:referenceLines=@{}
    $file=Join-Path $aiRoot 'jokes\top-1000.json'
    if(![IO.File]::Exists($file)){return}
    try{
        if(([IO.FileInfo]$file).Length -gt 512KB){return}
        $items=[IO.File]::ReadAllText($file)|ConvertFrom-Json -ErrorAction Stop
        if($items.Count -ne 1000){return}
        $groups=@{};$lines=@{}
        foreach($item in $items){
            if($item.form -notin 'observation','confession','riddle','reversal' -or $item.score -lt 1){return}
            $lines[($item.text -replace '[^a-z]','')]=$true
            foreach($tag in $item.tags.psobject.Properties){
                if(!$ratedTopics.ContainsKey($tag.Name) -or $tag.Value -cnotmatch '^[a-z]{2,18}$' -or $tag.Value -match $avoid){continue}
                if(!$groups[$tag.Name]){$groups[$tag.Name]=[Collections.ArrayList]::new()}
                [void]$groups[$tag.Name].Add([pscustomobject]@{topic=$tag.Value;form=$item.form;score=[int]$item.score;rank=[int]$item.rank})
            }
        }
        $script:jokeGroups=$groups
        $script:referenceLines=$lines
    }catch{return}
}
# Double meanings help the small model write its own payoff.
$script:wordplay=@{
    bear='paws / pause';bird='tweet / social post';cow='moo / mood';bee='buzz / gossip'
    tree='branch / office';frog='croak / sing';fish='school / class';elephant='trunk / suitcase'
    dog='bark / tree';duck='bill / invoice';cat='purr / perfect';sheep='wool / pull the wool'
    pirate='eye patch / software patch';ship='deck / playing cards';boat='sail / sale';sea='sea / see'
    water='current / now';dragon='fired / breath';music='note / memo';light='bright / clever'
    space='space bar / keyboard';moon='phase / mood';sun='bright / smart';star='star / celebrity'
    battery='charge / fee';computer='bytes / bites';robot='byte / bite';code='bug / insect'
    grammar='sentence / jail term';book='spine / courage';paper='tear / crying';school='class / manners'
    pizza='dough / cash';coffee='grounds / reasons';egg='crack / laugh';cheese='grate / great'
    clock='hands / applause';alarm='alarmed / scared';calendar='dates / romance';year='resolution / pixels'
    dad='pop / soda';game='level / flat';team='pitch / sales';ball='bounce / returned check'
    spell='spelling / magic';knight='night / knight';news='breaking / broken';ghost='boo / disapproval'
}
function Get-RatedIdea([string]$style){
    Import-JokeCatalog
    if(!$ratedTopics.ContainsKey($style)){$style='default'}
    $group=$style
    # Alternate holiday and personality topics to give rarer themes a turn.
    if($activeHoliday -and $ratedTopics.ContainsKey($activeHoliday.Id) -and
        ($style -eq 'default' -or $script:lastIdeaGroup -ne $activeHoliday.Id)){$group=$activeHoliday.Id}
    $choices=$jokeGroups[$group]
    if(!$choices){
        $choices=foreach($item in $ratedTopics[$group].Split(' ')){
            $topic,$form,$score=$item.Split(':')
            [pscustomobject]@{topic=$topic;form=$form;score=[int]$score}
        }
    }
    $fresh=@($choices|Where-Object {$_.topic -notin $script:recentIdeas})
    if(!$fresh.Count){$fresh=@($choices)}
    $script:lastIdeaGroup=$group
    $best=@($fresh|Sort-Object score -Descending|Select-Object -First 12)
    $distinct=@($best|Group-Object topic|ForEach-Object {$_.Group[0]})
    if($distinct.Count){$best=$distinct}
    $idea=Get-Random -InputObject $best
    $script:recentIdeas=@(@($idea.topic)+@($script:recentIdeas)|Select-Object -First 3)
    return $idea
}
function Add-EhkoThemes([string]$prompt,[switch]$RandomStatus){
    $voice=$null
    if($options.Personality -and $options.Personality -ne 'default'){
        $voice=[EhkoStyle]::Find($options.Personality)
        if($voice.Id -eq 'shuffle'){
            $voices=@([EhkoStyle]::Choices|Where-Object {$_.Id -notin 'default','shuffle',$script:lastVoice})
            $voice=Get-Random -InputObject $voices
            $script:lastVoice=$voice.Id
        }
        if($voice){
            $prompt=$prompt.Replace("dry joke","joke") -replace "Write two (dry|playful|dramatic), funny","Write two funny"
            if($RandomStatus){$prompt+=" $($voice.Label) style. $($voice.Instruction)"}
            else{$prompt+=" Voice: $($voice.Label). $($voice.Instruction) Do not label the voice."}
        }
    }
    if($RandomStatus -and $options.RatedJokes){
        $idea=Get-RatedIdea $voice.Id
        if($idea){
            $prompt=$prompt -replace '^Write standalone jokes about [^.]+[.]',"Write original standalone jokes about $($idea.topic)."
            if($wordplay[$idea.topic]){$prompt+=" Pun idea: "+$wordplay[$idea.topic]+"."}
            elseif($idea.form -eq 'riddle'){$prompt+=' Make the answer a pun.'}
            else{$prompt+=' End with a surprising reversal.'}
        }
    }
    if(!$script:activeHoliday){return $prompt}
    $theme=$script:activeHoliday
    $words=$theme.Words.Replace("|"," or ")
    if($RandomStatus){return "$prompt $($theme.Label): use $words per line."}
    return "$prompt Theme: $($theme.Label). Include $words in EVERY line. Keep the activity central. Be respectful. Never claim it is today."
}
function Start-EhkoBatch([string]$context,[string]$key,[int]$budget=20,$pair=$null) {
    $exe="$aiRoot\runtime\llama-completion.exe"
    $model="$aiRoot\Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
    if(!(Test-Path -LiteralPath $model)){throw 'Missing model'}
    $si=[Diagnostics.ProcessStartInfo]::new()
    $si.FileName=$exe
    $si.WorkingDirectory="$aiRoot\runtime"
    $si.UseShellExecute=$false
    $si.CreateNoWindow=$true
    $si.RedirectStandardInput=$true
    $si.RedirectStandardOutput=$true
    $si.RedirectStandardError=$true
    $si.StandardOutputEncoding=[Text.Encoding]::UTF8
    $si.Arguments='-m "'+$model+'" --offline --device none -ngl 0 -t 2 -tb 2 --poll 0 --poll-batch 0 -c 512 -b 128 -ub 64 -n 72 --no-warmup -cnv -st --simple-io --no-display-prompt --color off --temp 0.87 --repeat-penalty 1.12'
    $si.EnvironmentVariables['OMP_NUM_THREADS']='2'
    $si.EnvironmentVariables['OPENBLAS_NUM_THREADS']='1'
    $si.EnvironmentVariables['CUDA_VISIBLE_DEVICES']='-1'
    $style=Get-Random -InputObject @('dry wit','a tiny plot twist','gentle sarcasm','playful understatement','a visual pun')
    if($options.Personality -and $options.Personality -ne 'default'){$style='a clear punchline'}
    $prompt="$context. Use $style. Three funny statuses, one per line, 5-8 words each. Family friendly. No labels, names or links."
    if($key.StartsWith('yt|')){
        $si.Arguments=$si.Arguments.Replace(' -n 72 ',' -n 40 ')
        $budget=[Math]::Min(2,$budget)
        $prompt="$context. Write $budget funny reactions with $style, 5-8 words per line. Family friendly. No labels, names or links."
    }
    if($key.StartsWith('recap|')){
        $prompt="$context Write two blunt funny reactions naming the specific issue above. Avoid generic crowd jokes, invented events or dialogue. One per line, 6-9 words. No labels, names or links. Family friendly."
    }
    if($key -match '^recap\|\d+\|([a-z, ]+)(?:\|game:[^|]+)?(?:\|cc:[a-z ]+)?$'){
        $si.Arguments=$si.Arguments.Replace(' -n 72 ',' -n 80 ')
        $terms=$Matches[1].Replace(',',', ')
        $prompt="$context Write two jokes tying $terms to the context above. Mention '$($terms.Split(",")[0])' in each. One per line, 6-9 words. No invented events, quotes, names or links. Family friendly. Finish with Mood: and one adjective."
    }
    if($key -match '\|game:' -and $context.Contains('Game background:')){
        if(!$key.StartsWith('recap|')){$si.Arguments=$si.Arguments.Replace(' -n 72 ',' -n 38 ')}
        if($key -notmatch '^recap\|\d+\|[a-z, ]+\|game:'){
            $prompt="$context Write two spectator jokes about different details above. Seven to twelve words per line. No labels, names or links. Family friendly."
        }
    }
    if($key.StartsWith('recap|')){$prompt+=" Plain text. No numbering or emojis. Use $style."}
    if($pair){
        if(!(Test-RecapAdapter)){$script:adapterReady=$false;return}
        $prompt=$pair.prompt
        $si.Arguments=($si.Arguments -replace ' -n \d+ ',' -n 160 ')+' --lora-scaled "..\EHKOAI-Recap.gguf:0.55"'
        $budget=1
    }
    if($context.StartsWith('Game: ') -and $context.Contains('. Mechanics: ')){
        # The game adapter takes a complete brief. Do not append verbatim chat requirements.
        $prompt=$context
        $si.Arguments=$si.Arguments -replace ' -n \d+ ',' -n 64 '
        if($gameAdapterReady){$si.Arguments+=' --lora-scaled "..\EHKOAI-Game.gguf:1.0"'}
    }
    $randomStatus=$key -match '^[012]\|random\|'
    if($randomStatus){$prompt="$context Two clean jokes, one per line. Example: Why hire a broom? It sweeps elections!"}
    $prompt=Add-EhkoThemes $prompt -RandomStatus:$randomStatus
    if($script:activeHoliday -and !$pair){
        $si.Arguments=$si.Arguments -replace ' -n (40|64|72) ',' -n 88 '
    }
    $p=[Diagnostics.Process]::new()
    $p.StartInfo=$si
    $parent=[Diagnostics.Process]::GetCurrentProcess()
    try {
        $orig=$parent.ProcessorAffinity
        $oldPriority=$parent.PriorityClass
        try {
            $parent.ProcessorAffinity=[intptr]$pin
            $parent.PriorityClass='Idle'
            if(!$p.Start()){throw 'No worker'}
        } finally {
            $parent.ProcessorAffinity=$orig
            $parent.PriorityClass=$oldPriority
            $parent.Dispose()
        }
        $p.ProcessorAffinity=[intptr]$pin
        $p.PriorityClass='Idle'
        if($p.ProcessorAffinity.ToInt64() -ne $pin -or $p.PriorityClass -ne 'Idle'){throw 'Worker limits unavailable'}
        $stream=[EhkoOutput]::new()
        $stdout=$stream.ReadAsync($p.StandardOutput)
        $stderr=$p.StandardError.ReadToEndAsync()
        $p.StandardInput.WriteLine($prompt)
        $p.StandardInput.Close()
        $script:batch=@{nextLoadCheck=[datetime]::UtcNow.AddMilliseconds(400);budget=$budget;pair=$pair;kickSubject=[bool]$pair;proc=$p;reader=$stream;seen=0;wake=$false;output=$stdout;errors=$stderr;key=$key;started=[datetime]::UtcNow;title=$originalHeadline}
    } catch {
        try{if(!$p.HasExited){$p.Kill()}}catch{}
        $p.Dispose()
        throw 'Worker unavailable'
    }
}
function Stop-EhkoBatch {
    if ($script:batch) {
        if($script:batch.cloud){$script:batch.cloud.Cancel();$script:batch=$null;return}
        $p=$script:batch.proc
        if($batch.pair){
            $script:pairResult=if($batch.ready){'accepted'}elseif(!$p.HasExited){'interrupted'}elseif($p.ExitCode){'exit'+$p.ExitCode}else{'filtered'}
        }
        $rest=[datetime]::UtcNow.AddSeconds(5)
        if($script:nextRun -lt $rest){$script:nextRun=$rest}
        try {if (!$p.HasExited) {$p.Kill();[void]$p.WaitForExit(2000)}} catch {}
        $p.Dispose()
        $script:batch=$null
    }
}
function Get-EhkoLines([string]$raw,[string]$title) {
    $lines=@()
    $cleanTitle=($title.ToLowerInvariant() -replace '[^a-z0-9 ]','').Trim()
    if($raw -notmatch '\[end of text\]') {
        # Some llama-completion builds exit normally without printing an end marker.
        # Preserve newline-terminated lines and complete final sentences only.
        if($raw -notmatch '[\r\n][ \t]*\z' -and $raw -notmatch '[.!?]["\u201d''\u2019]?[ \t]*\z'){
            $raw=$raw -replace '[^\r\n]+\z',''
        }
    }
    foreach ($piece in ($raw -split '[\r\n]+')) {
        $line=($piece -replace '\[end of text\]','' -replace '^\s*>?\s*(?:[-*]|\d+[.)])?\s*','' -replace '[\u2018\u2019]',"'" -replace '[\u2013\u2014]',' - ' -replace '[\u201c\u201d]','').Trim().Trim('"')
        # Normalize common list wrappers before applying the same safety checks.
        if($batch -and $batch.key -like 'recap|*'){
            $line=($line -replace '^(?:[•* -]+)?(?:joke|reaction|status)(?:\s+[12])?\s*:\s*','' -replace '^•\s*','' -replace '\s*[:;]\s+', ' - ' -replace '…','...').Trim().Trim('"')
        }
        if($line.Length -lt 16 -or $line.Length -gt 92 -or $line -match $avoid -or $line -notmatch "^[a-zA-Z][a-zA-Z ',.!?()-]+$" -or $line -match '(?i)^(here are|sure|okay|follow|try |join |go |check out|visit |watch my|sign |get |call |look up|please|use |stop |start |subscribe|you should|do not|type |say |text |add )|\b(?:I am a bot|AI model)\b') {continue}
        if(($line -split ' ').Count -lt 4){continue}
        if ($cleanTitle.Length -ge 8 -and ($line.ToLowerInvariant() -replace '[^a-z0-9 ]','').Contains($cleanTitle)){continue}
        if ($line -notin $lines -and $line -notin $recent){$lines+=$line}
    }
    return $lines
}
function Read-EhkoTopic([string]$label,[string]$terms){
    $label=($label -replace '[*_]','').Trim()
    if($label -notmatch '^[a-zA-Z]+(?: [a-zA-Z]+){1,3}$' -or $label.Length -gt 32 -or $label -match $avoid){return ''}
    $words=$label.ToLowerInvariant().Split(' ')
    $allowed=$terms.Replace(',',' ').Split(' ')
    if(!(" "+$label.ToLowerInvariant()+" ").Contains(" "+$terms.Split(',')[0]+" ")){return ''}
    $modifiers='the of on and in vs versus a for with or great big tiny epic ultimate wild classic unexpected mystery debate dilemma showdown drama wars fever chaos crisis club party rush hour magic energy vibes theory moment madness mayhem saga adventures adventure quest obsession battle challenge confusion hype surprise panic calm nostalgia comeback chronicles frenzy dreams time talk tactics debate discussion season puzzle hype watch mania trouble strategy strategies legend legends secrets rivalry rescue parade disaster trials blues overload revolution edition effect life power mission day night break test mode squad patrol express chronicles conundrum paradox tension tales stories story storm twist edition championship tournament masterpiece comedy special chronicles revival experience experiment obsession factory festival fiasco'.Split(' ')
    foreach($word in $words){if($word -notin $allowed -and $word -notin $modifiers){return ''}}
    return $label
}
function Read-EhkoMood([string]$text){
    $clean=($text -replace '[*_]','' -replace '[,-]',' ' -replace '\s+',' ').Trim(' ','.').ToLowerInvariant()
    if($clean -notmatch '^[a-z]+(?: [a-z]+){0,2}$'){return ''}
    $safe='debating with flair playful lively electric light lighthearted hearted relaxed cheerful funny witty sarcastic snarky curious dramatic chaotic confused silly cozy joyful excited amused nostalgic serious competitive friendly tense chaotic amazed wholesome amused skeptical chill tired confused surprised fascinated creative passionate spicy mischievous divided delighted upbeat anxious anticipation debate banter chaos fun tension excitement panic hype enthusiasm vibes laughter humor energy suspense disbelief wonder confusion curiosity nostalgia joy triumph optimism comedy mischief mayhem hilarity relief admiration competitive mildly slightly delightfully cautiously wildly barely controlled cheerful happy warm nervous heated intense dry absurd'.Split(' ')
    foreach($part in $clean.Split(' ')){if($part -notin $safe){return ''}}
    return $clean
}
function Update-EhkoBatch {
    if (!$batch){return}
    if($batch.cloud){Update-GroqFree;return}
    $p=$batch.proc
    $cutoff=$false
    if (!$p.HasExited) {
        # Adjacent worker polls can see zero elapsed CPU ticks at a wait boundary.
        $now=[datetime]::UtcNow
        if($now -ge $batch.nextLoadCheck){
            $batch.nextLoadCheck=$now.AddMilliseconds(400)
            if (Test-EhkoPause '' ([EhkoCpu]::Load()) ([EhkoCpu]::FreeMB())) { Stop-EhkoBatch;return }
        }
        $limit=if($batch.key -match '^[012]\|random\|'){36}elseif($batch.key -match '^(recap\||[012]\|stream)'){45}else{24}
        if (([datetime]::UtcNow-$batch.started).TotalSeconds -le $limit){
            $complete=$batch.reader.Complete
            if($complete.Length -gt $batch.seen){
                $batch.seen=$complete.Length
                Save-EhkoLines $complete -Partial
                if($batch.ready -ge 3 -or ($batch.budget -and $batch.ready -ge $batch.budget)){Stop-EhkoBatch}
            }
            return
        }
        try{
            $p.Kill()
            if(!$p.WaitForExit(500) -or !$batch.output.Wait(250)){Stop-EhkoBatch;return}
            $cutoff=$true
        }catch{Stop-EhkoBatch;return}
    }
    try{
        if($cutoff -or $p.ExitCode -eq 0){
            Save-EhkoLines $batch.output.Result
        }
    } finally {Stop-EhkoBatch}
}
function Confirm-EhkoJoke([string]$line){
    if(!$line -or !$script:pendingSlot){return}
    $queue=$cache[$script:pendingSlot]
    if($queue -and $queue.Count -and $queue.Peek().TrimStart() -ceq $line){[void]$queue.Dequeue()}
    $recent.Enqueue($line)
    if($recent.Count -gt 50){[void]$recent.Dequeue()}
    $script:pendingSlot=''
}
# Only use terms from the screened summary. Match whole words and simple inflections.
function Get-EhkoGamePattern([string]$facts,[string]$name=''){
    if(!$facts){return ''}
    $words=@()
    # Include familiar names for mechanics that summaries describe indirectly.
    $aliases=switch($name){
        'Chess' {'pawn bishop knight queen rook castling'}
        'Minecraft' {'creeper pickaxe diamond zombie'}
        'Rocket League' {'goal boost ball'}
        'Stardew Valley' {'parsnip harvest seed watering'}
        'Escape from Tarkov' {'extract raid gear'}
        'Elden Ring' {'grace tarnished'}
    }
    foreach($term in (($facts+' '+$aliases).ToLowerInvariant() -split '[^a-z]+')){
        if(($term.Length -lt 4 -and $term -notin 'car','ore','mob','aim','bow','gem') -or $term -match '^(game|games|features|include|through|with|against|from|that|before|their|they|players?|teams?|last|changing|challenges|bigger|other|competing|using|into|live|watching|public|online|world|single|multiplayer|areas|and|where|this|have|your|opposing|four|while|reach|specific|repeated|action|adventure|simulation)$'){continue}
        $stem=$term -replace '(?<!s)s$',''
        if($term -match 'ies$'){$stem=$term -replace 'ies$','y'}
        elseif($term -eq 'dwarves'){$stem='dwarf'}
        elseif($term -match 'sses$'){$stem=$term -replace 'es$',''}
        if($stem.Length -ge 7){$stem=$stem -replace 'ing$',''}
        if($stem -eq 'mining'){$stem='mine'}
        if($term -notin $words){$words+=$term}
        if($stem.Length -ge 3 -and $stem -notin $words){$words+=$stem}
    }
    if($words.Count){return '\b(?:'+($words -join '|')+')(?:s|es|ed|ing)?\b'}
    return ''
}
# Live cues may select a mechanic, but never introduce an unrelated subject.
function Get-GameBrief($name,$facts,$chat,$caption){
    $pattern=Get-EhkoGamePattern $facts $name
    $choices=@()
    $listed=if($facts -match 'Game features include ([^.]+)'){$Matches[1] -split ', | and '}
    $selectedChat=$selectedCaption=''
    $excluded=@()
    foreach($kind in 'chat','caption'){
        $inputText=if($kind -eq 'chat'){$chat}else{$caption}
        if(!$pattern -or !$inputText -or $inputText -eq 'none'){continue}
        foreach($token in ([string]$inputText).ToLowerInvariant().Split(' ')){
            if($token -notmatch '^[a-z]{3,18}$' -or $token -match $avoid){continue}
            if($token -notmatch $pattern){
                if($token.Length -ge 4 -and $token -notmatch '^(this|that|what|with|more|better|about|another|other|have|from|your|their|they|some|when|where|just|game|today|time|very|only|first|last|next|still|than|none|again|like|into|make|does|even|over|after|before|never|want|need|good|every|much|will|play)$'){$excluded+=$token}
                continue
            }
            $full=$listed|Where-Object {$_ -match ('\b'+$token+'\b') -and $_ -match '^[a-z-]+( [a-z-]+){0,2}$'}|Select-Object -First 1
            if($full){$token=$full}
            if($token -notin $choices){$choices+=$token}
            if($kind -eq 'chat'){$selectedChat=$token}else{$selectedCaption=$token}
            break
        }
    }
    $terms=@()
    if($listed){
        $terms=@($listed | Where-Object {$_ -match '^[a-z-]+( [a-z-]+){0,2}$'})
    }
    # Concrete nouns in the built-in summaries and longer descriptions.
    if($terms.Count -lt 2){$terms+=@([regex]::Matches($facts.ToLowerInvariant(),'\b(?:pieces|traps|king|multipliers|prestige|circles|blocks|tools|mobs|runes|bosses|loot|storm|lanes|objectives|nexus|economy|bomb|agents|spike|heists|escapes|gear|raids|dungeons|extraction|equipment|base|generators|survivors|killer|cars|soccer|saves|ring|crops|villagers|waves|enemies|cards|runs|abilities|defenses)\b')|ForEach-Object {$_.Value})}
    $ordered=@($terms | Sort-Object -Unique)
    $ranked=foreach($term in $ordered){
        $rank=if($term -match '^(management|simulation|strategy|building|multiplayer|single-player|combat|upgrades|tactical|exploration|survival|adventure|action|open.world|sports|fantasy)$'){2}elseif($term -match 's$'){0}else{1}
        [pscustomobject]@{term=$term;rank=$rank}
    }
    foreach($item in ($ranked|Sort-Object rank,term)){
        if($choices.Count -ge 2){break}
        $term=$item.term
        if(@($choices|Where-Object {$term.Contains($_) -or $_.Contains($term)}).Count){continue}
        $choices+=$term
    }
    $targets=@(foreach($choice in $choices){
        $stem=Get-EhkoGamePattern $choice
        if($stem){$stem}else{'\b'+[regex]::Escape($choice)+'\b'}
    })
    $brief="Game: $name. Mechanics: $facts"
    if($choices.Count -ge 2){
        $brief+=" Write two dry jokes about how $($choices[0]) and $($choices[1]) interact. Use both terms in each punchline."
    }else{
        $focus=if($choices){" about $($choices[0])"}else{' about the game'}
        $brief+=" Write two dry jokes$focus. Show a funny consequence of a specific mechanic."
    }
    $brief+=' No game title, quotes or invented events. Family friendly. One per line, 6-12 words.'
    $reject=if($excluded.Count){'\b(?:'+($excluded -join '|')+')s?\b'}
    return @{text=$brief;exclude=$reject;targets=$targets;terms=$choices;chat=$selectedChat;caption=$selectedCaption;pattern=$pattern}
}
function Test-EhkoGameConflict([string]$line,[string]$pattern){
    if(!$pattern){return $false}
    # Reject explicit claims that an identified feature is absent. Keep first-person jokes.
    $denial='\b(?:there (?:are|is) no|(?:game|caves?|levels?|map|world) (?:has no|have no|does not (?:have|include)|never features?))\s+'
    return ($line -match ($denial+$pattern) -or $line -match ('\bno\s+'+$pattern+'\s+(?:exist|spawn|appear|go|occur)\b'))
}
function Test-RandomPunchline([string]$line){
    if($line.Length -gt 60 -or $line -notmatch '^.{5,}?[?!.] +[a-z].{2,}[.!]$'){return $false}
    if($line -match 'broom|sweeps elections|four-word|three-word|^example|^punchline|^question|[?].*[?]'){return $false}
    $normalized=$line -replace '[^a-z]',''
    if($script:referenceLines -and $referenceLines[$normalized]){return $false}
    $parts=$line -split '[?!.] +',2
    return ($parts[0].Split(' ').Count -ge 2 -and $parts[1].Split(' ').Count -ge 2)
}
function Save-EhkoLines([string]$raw,[switch]$Partial){
            $slot=if($batch.slot){$batch.slot}else{$batch.key}
            if($batch.key -match '^recap\|\d+\|([a-z, ]+)(?:\|game:[^|]+)?(?:\|cc:[a-z ]+)?$'){
                $terms=$Matches[1]
                $script:moodLabels.Remove($slot)
                if($raw -match '(?im)^[ >\t*]*mood[ *]*:[ \t]*([^\r\n]+)'){
                    $moodLabel=Read-EhkoMood $Matches[1]
                    if($moodLabel){
                        if($moodLabels.Count -ge 24){$moodLabels.Remove(@($moodLabels.Keys)[0])}
                        $moodLabels[$slot]=$moodLabel
                    }
                    $raw=$raw -replace '(?im)^[ >\t*]*mood[ *]*:[^\r\n]*',''
                }
                $script:topicLabels.Remove($slot)
                if($raw -match '(?im)^[ >\t*]*theme[ *]*:[ \t]*([^\r\n]+)'){
                    $label=Read-EhkoTopic $Matches[1] $terms
                    if($label){
                        if($topicLabels.Count -ge 24){$topicLabels.Remove(@($topicLabels.Keys)[0])}
                        $topicLabels[$slot]=$label
                    }
                    $raw=$raw -replace '(?im)^[ >\t*]*theme[ *]*:[^\r\n]*',''
                }
            }
            if(($slot.StartsWith('delivery|kick.') -or $slot.Contains('|channel:kick.')) -and !$batch.accepted){
                $kickExpiry[$slot]=[datetime]::UtcNow.AddMinutes(2)
            }
            if($batch.key -match '^[012]\|random\|'){
                # Local models may put the punchline on its own line.
                $raw=($raw -replace '\*','') -replace '\?[ \t]*\r?\n[ \t]*(?=[A-Za-z])','? '
            }
            $lines=@(Get-EhkoLines $raw $batch.title)
            if($batch.key -match '^[012]\|random\|'){
                $lines=@($lines|Where-Object {Test-RandomPunchline $_})
            }
            if($script:activeHoliday){
                $label=[regex]::Escape($script:activeHoliday.Label)
                if($script:activeHoliday.Id -eq "newyear"){$label="new year"}
                $themePattern='\b(?:'+$label+'|'+$script:activeHoliday.Words+')s?\b'
                $lines=@($lines -match $themePattern)
            }
            if($batch.pair){$lines=@($lines | Where-Object {Test-EhkoGroundedLine $_ $batch.pair})}
            if($batch.key -match '\|sub:([a-z ]+)$'){
                $cue=$Matches[1]
                $tokens=@($cue.Split(' ')|Where-Object {$_.Length -ge 3})
                if($tokens.Count){
                    $pattern='\b('+($tokens -join '|')+')'
                    $lines=@($lines -match $pattern)+@($lines -notmatch $pattern)
                }
            }
            if($batch.gameFirst){
                # Only complete game reactions. Avoid repeating prompt labels or a forced title.
                $lines=@($lines | Where-Object {
                    $_ -match '[.!?]$' -and ($_ -split '\s+').Count -ge 5 -and
                    $_ -notmatch '\b(?:live clues?|verbatim|captions?|game title|punchline|mechanics|family friendly|none)\b' -and
                    (!$batch.exclude -or $_ -notmatch $batch.exclude) -and
                    !(Test-EhkoGameConflict $_ $batch.gamePattern) -and
                    (!$batch.gameName -or $_ -notmatch ('\b'+[regex]::Escape($batch.gameName)+'\b'))
                })
            }
            if($batch.gamePattern){
                # Wait for the rest of a streaming batch before settling for a generic line.
                $specific=@($lines -match $batch.gamePattern)
                if($specific.Count){$lines=$specific}
                elseif($Partial -or $batch.ready -or $batch.gameFirst){return}
            }
            if($batch.gameFirst -and ($batch.targets.Count -or $batch.gamePattern)){
                # Rank complete alternatives together, including cloud and streamed responses.
                $ranked=foreach($line in $lines){
                    $hits=0
                    foreach($target in $batch.targets){if($line -match $target){$hits++}}
                    if(!$hits -and !$batch.gamePattern){continue}
                    $score=3*$hits
                    if($batch.gamePattern){
                        $matchesInLine=[regex]::Matches($line,$batch.gamePattern,'IgnoreCase')
                        $score+=[math]::Min(3,@($matchesInLine|ForEach-Object {$_.Value}|Sort-Object -Unique).Count)
                    }
                    if($line -match '\b(but|until|because|unless|before|after|without|than|while|except|so|still|instead|even)\b'){$score++}
                    if($line -match '^My .{1,30} needs? (better|more|another)\b'){$score--}
                    [pscustomobject]@{line=$line;score=$score;order=$lines.IndexOf($line)}
                }
                $lines=@($ranked|Sort-Object @{Expression='score';Descending=$true},order|ForEach-Object {$_.line})
                if($Partial -and $lines.Count -lt 2 -and !$batch.ready){return}
            }
            Write-Output ("Batch accepted lines: " + $lines.Count)
            if ($lines.Count) {
                if(!$batch.accepted){$batch.accepted=@{}}
                foreach($empty in @($cache.Keys)){if(!$cache[$empty].Count){$cache.Remove($empty)}}
                $limit=if($batch.cloud){$groqCacheLimit}else{Get-EhkoCacheLimit}
                $free=$limit-(Get-EhkoQueued)
                if($free -le 0){return}
                if(!$cache.ContainsKey($slot)){$cache[$slot]=[Collections.Generic.Queue[string]]::new()}
                foreach($item in $lines){
                    if($free -le 0 -or ($batch.budget -and $batch.accepted.Count -ge $batch.budget) -or (!$batch.cloud -and $batch.accepted.Count -ge 3)){break}
                    if($batch.accepted.ContainsKey($item) -or $item -in $cache[$slot]){continue}
                    # A leading tab marks YouTube captions or a Kick prompt subject. Screened jokes cannot contain tabs.
                    if(("`t"+$item) -in $cache[$slot]){continue}
                    if($batch.pair){
                        $script:pairAccepted++
                        # Two tabs distinguish verified adapter output from a Groq subject.
                        $cache[$slot].Enqueue("`t`t"+$item)
                    }elseif($slot.StartsWith('yt|')){
                        if($batch.key -match '\|sub:'){$cache[$slot].Enqueue("`t"+$item)}
                        else{$cache[$slot].Enqueue($item)}
                    }elseif($slot.StartsWith('delivery|kick.') -and $batch.kickSubject){
                        $cache[$slot].Enqueue("`t"+$item)
                    }else{$cache[$slot].Enqueue($item)}
                    $batch.accepted[$item]=$true
                    $free--
                    $batch.wake=$true
                }
                $batch.ready=$batch.accepted.Count
            }
}
# Match words, not fragments such as "catch", "category" or "catering".
$script:catWords='\b(?:cats?|kittens?|kitty|kitties|felines?|meow(?:s|ed|ing)?|purr(?:s|ed|ing)?|catnip|hairballs?|litter boxes|litter box|purrfect(?:ly)?)\b'
$script:dogWords='\b(?:dogs?|doggos?|doggy|doggies|pups?|puppy|puppies|pooch(?:es)?|woof(?:s|ed|ing)?)\b'
function New-RandomJokePrompt {
    $subjects='alarm clocks','missing socks','pizza delivery','sleepy robots','office plants','laundry','squeaky chairs','a stubborn toaster','snack breaks','garden gnomes','elevators','slow printers','parking spaces','a lost remote','calendar reminders','a tired wizard','paper airplanes','pancakes','shopping carts','a misplaced umbrella'
    $topic=Get-Random -InputObject $subjects
    return "Write standalone jokes about $topic. Max 60 characters each. Four-word setup? Three-word punchline! Use a double meaning. No labels."
}
function Select-EhkoPhrase([string]$pool,[string]$previous,[int]$recapCode=-1,[string]$Clues='',[string]$Game='',[string]$Caption='',[string]$DeliveryChannel='',[switch]$RefillOnly,[switch]$PrepareOnly,$Topics=$null) {
    $cue=$script:chromeTopic
    if($Topics){
        if([datetime]::UtcNow -ge $Topics.until -or ($Topics.caption -and (!$cue -or $Topics.source -cne $chromeSource))){return ''}
        $cue=$Topics.caption
        $matchedLive=$Topics.feeds
    }
    $script:gameInput=$null
    $script:pendingSlot=''
    $script:usedAdapter=$false
    $script:kickSubject=''
    foreach($expired in @($kickExpiry.Keys)){
        if([datetime]::UtcNow -ge $kickExpiry[$expired]){$cache.Remove($expired);$kickExpiry.Remove($expired)}
    }
    $script:source=''
    $picked=''
    $script:ytCue=''
    $script:waitingForGame=$false
    $script:generatedTopic=''
    $script:generatedMood=''
    if($aiReady -and $pool -notin 'hold','wander'){
        try {
            $key="$script:specificity|$pool|$script:spotTopic|$titleHint"
            $creatorHint=''
            $ytTerms=''
            if($script:youtubePlaying -and $recapCode -lt 0){
                $key=Get-EhkoVideoKey $youtubePlaying $cue
                if($specificity -eq 2 -and $youtubePlaying.Count -ge 5 -and $youtubePlaying[4]){
                    if(('GameContext' -as [type]) -and ('YouTubeInput' -as [type]) -and $youtubePlaying[4] -notmatch $avoid -and [YouTubeInput]::SafeChannel($youtubePlaying[4])){
                        $themes=[GameContext]::Creator($youtubePlaying[4])
                        if($null -eq $themes){$script:waitingForGame=$true;return ''}
                        if($themes){$creatorHint=" Channel themes include $themes. Prefer wordplay about a matching theme when it fits the current video. Never substitute an unrelated theme."}
                    }
                }
                if($options.ChromeCC -and $specificity -gt 0 -and $script:chromeTopic -and $youtubePlaying[5] -and $chromeSource -ceq ('yt:'+$youtubePlaying[5])){
                    $ytTerms=$cue
                }
            }
            if($recapCode -ge 0){$key="recap|$recapCode"}
            if($recapCode -ge 0 -and $specificity -eq 0){$key="recap|vague|"+[EhkoRecap]::MoodIndex($recapCode)+'|'+(($recapCode -shr 8) -band 3)}
            elseif($recapCode -ge 0 -and $Clues -match '^[a-z]{3,18}( [a-z]{3,18}){0,2}(,[a-z]{3,18}( [a-z]{3,18}){0,2}){0,3}$'){$key+="|$Clues"}
            $usePair=!$matchedLive -and $adapterReady -and $recapCode -ge 0 -and $specificity -gt 0 -and $DeliveryChannel -and $Clues -and $Caption
            $background=$gameName=''
            $playing=($script:fullscreenGame -and $specificity -gt 0 -and $pool -in 'play','idle' -and $recapCode -lt 0)
            if($playing){
                $gameName=$script:fullscreenGame.Name
                $background=$script:fullscreenGame.Summary
                $key+="|playing:$gameName"
            }
            $category=if($Game -and $pool -like 'stream*'){$Game}elseif($matchedLive.game){$matchedLive.game}
            if(!$playing -and $specificity -gt 0 -and $category -and $category -notmatch $avoid){
                $gameName=[EhkoRecap]::SafeGame($category)
                if($gameName){
                    if(!$youtubePlaying){$key+="|game:$gameName"}
                    if('GameContext' -as [type]){
                        $background=[GameContext]::Get($gameName)
                        if($null -eq $background){$script:waitingForGame=$true;return ''}
                    }
                }
            }
            $isGame=$gameName -and ($playing -or $gameName -notin @('Just Chatting','IRL','Art','Music','Food & Drink','Makers & Crafting','Science & Technology','Software and Game Development','Special Events','Travel & Outdoors','Sports','Fitness & Health','Talk Shows & Podcasts','ASMR'))
            $gameFirst=$isGame -and $background
            $speech=''
            $kickStream=$script:recapPage.Kick -and $recapPage.Channel -like 'kick.*'
            if($kickStream -and $recapCode -lt 0){$key+="|channel:"+$recapPage.Channel}
            if($options.ChromeCC -and $specificity -gt 0 -and $Caption -and $pool -like 'stream*' -and
               $Caption -ceq $cue -and $script:chromeSource -ceq $recapPage.Channel -and
               $Caption -cmatch '^[a-z ]{3,40}$' -and $Caption -notmatch $avoid){
                $speech=$Caption
                $key+="|cc:$speech"
            }
            if($gameFirst){
                $hint=if($Clues -match '^[a-z]{3,18}( [a-z]{3,18}){0,2}$' -and $Clues -notmatch $avoid){$Clues}else{''}
                if($matchedLive.combined){
                    $discussion=@([regex]::Matches($matchedLive.context,'(?:Twitch|Kick|YouTube) chat: ([^.]+)')|ForEach-Object {$_.Groups[1].Value}|Where-Object {$_ -notmatch $avoid})
                    $hint=(@($hint)+$discussion) -join ' '
                }
                $cue=if($speech){$speech}else{$ytTerms}
                $script:gameInput=Get-GameBrief $gameName $background $hint $cue
                if(!$gameInput.caption){$ytTerms=$speech=''}
            }
            $pair=$null
            if(!$gameFirst -and $usePair -and $speech){$pair=Get-EhkoRecapAdapterPrompt $recapCode $Clues.Split(',')[0] $speech}
            $liveContext=''
            if($DeliveryChannel -and $specificity -gt 0 -and $recapCode -ge 0){
                $signals=[EhkoRecap]::Pulse($DeliveryChannel)
                if($signals){
                    if($signals[2] -and $signals[2] -notmatch $avoid){$liveContext+=" Title theme: "+$signals[2]+"."}
                    if($signals[1]){$liveContext+=" Recent event: "+$signals[1]+"."}
                    if([int]$signals[3] -ge 70){$liveContext+=' Energetic chat.'}
                    if($pair -and $liveContext){$pair.prompt+=$liveContext}
                }
            }
            if($options.ChromeCC -and $script:chromeTopic -and $speech -and !$DeliveryChannel -and !$kickStream){$key+='|channel:'+$recapPage.Channel}
            $modelKey=$key
            if($ytTerms){$modelKey+="|sub:"+$ytTerms.Split(',')[0]}
            if($DeliveryChannel -and $recapCode -ge 0){
                # Only the leading subject enters this prompt. Mood and style can drift during inference.
                $anchor=if($specificity -gt 0 -and $Clues){$Clues.Split(',')[0]}else{''}
                $stable=$recapCode -band 64543
                if($specificity -eq 0){$stable='vague|'+[EhkoRecap]::MoodIndex($recapCode)}
                elseif(!$anchor -and ($recapCode -band 31) -ge 14){$stable=$recapCode -band 130303}
                $key="delivery|$DeliveryChannel|$specificity|$stable|$anchor|$Game|$speech"
                # A transient pulse can inform a new joke without invalidating queued reactions.
                if($liveContext -and !$Topics){$key+='|context:'+$liveContext}
                if($pair){$key+='|trained'}
                if($gameFirst){$key+='|mechanics'}
                if($kickStream -and $batch.pair -and $batch.slot -ne $key){Stop-EhkoBatch}
            }
            if($matchedLive){$key+='|matched:'+$matchedLive.key}
            $isVideo=$recapCode -lt 0 -and ($youtubePlaying -or $script:watchPage -or $pool -like 'video*')
            $catRelevant=$dogRelevant=$false
            if($isVideo -and $specificity -gt 0){
                $videoTitle=if($youtubePlaying){$youtubePlaying[2]}else{$titleHint+' '+$script:spotExcerpt}
                $catRelevant=$videoTitle -match $script:catWords -or $ytTerms -match $script:catWords
                $dogRelevant=$videoTitle -match $script:dogWords -or $ytTerms -match $script:dogWords
            }
            if($PrepareOnly -and $cache[$key] -and $cache[$key].Count){return ''}
            if(!$RefillOnly -and $cache[$key] -and $cache[$key].Count){
                while ($cache[$key].Count){
                    # Recheck both local and cloud suggestions against current playback.
                    if($isVideo -and ((!$catRelevant -and $cache[$key].Peek() -match $script:catWords) -or
                                      (!$dogRelevant -and $cache[$key].Peek() -match $script:dogWords))){
                        [void]$cache[$key].Dequeue()
                        continue
                    }
                    if($DeliveryChannel -and $recapCode -ge 0){
                        $entry=$cache[$key].Peek()
                        $joke=$entry.TrimStart()
                        $preview=[EhkoRecap]::Compose($DeliveryChannel,$specificity,$recapCode,$Game,$joke)
                        if($joke -in $recent -or $preview -eq $previous -or !$preview.EndsWith($joke,[StringComparison]::Ordinal)){
                            [void]$cache[$key].Dequeue()
                            continue
                        }
                        $script:pendingSlot=$key
                        $script:usedAdapter=$entry.StartsWith("`t`t")
                        $script:kickSubject=if($entry.StartsWith("`t")){$anchor}else{''}
                        $script:generatedMood=$moodLabels[$key]
                        $script:source='local'
                        return $joke
                    }
                    if($key.StartsWith('yt|')){
                        $entry=$cache[$key].Peek()
                        $joke=$entry.TrimStart()
                        if($joke -eq $previous -or $joke -in $recent){[void]$cache[$key].Dequeue();continue}
                        $script:pendingSlot=$key
                        $script:ytCue=$entry.StartsWith("`t")
                        $script:source='local'
                        return $joke
                    }
                    $joke=$cache[$key].Dequeue()
                    if($joke -ne $previous -and $joke -notin $recent){
                        $recent.Enqueue($joke)
                        if($recent.Count -gt 50){[void]$recent.Dequeue()}
                        $script:source='local'
                        if($recapCode -ge 0){$script:generatedTopic=$topicLabels[$key];$script:generatedMood=$moodLabels[$key]}
                        if($batch -or $cache[$key].Count -gt (Get-EhkoRefillLevel) -or $recapCode -ge 0){return $joke}
                        $picked=$joke
                        break
                    }
                }
            }
            $budget=if($PrepareOnly){1}else{(Get-EhkoCacheLimit)}
            if($key.StartsWith('yt|')){
                $budget=Get-EhkoVideoBudget $youtubePlaying $cache[$key].Count $intervalSeconds ([bool]$RefillOnly)
                if(!$budget){return ''}
            }
            $now=[datetime]::UtcNow
            if(!$batch -and $now -ge $nextRun -and $now -ge $cooldowns[$key] -and (Test-EhkoRefill $key) -and !(Test-EhkoPause $pool ([EhkoCpu]::Load()) ([EhkoCpu]::FreeMB()))) {
                $script:nextRun=$now.AddSeconds(18)
                if ($cooldowns.Count -gt 64){$cooldowns.Clear()}
                $cooldowns[$key]=$script:nextRun
                $description=switch -Regex ($pool){
                    '^video-' {'watching a video about '+$pool.Substring(6);break}
                    '^stream-' {'watching a live stream about '+$pool.Substring(7);break}
                    '^video$' {'watching a video';break}
                    '^stream$' {'watching a live stream';break}
                    '^idle$' {'playing an idle game with spinning circles, prestige resets and absurdly large numbers';break}
                    '^play$' {'playing a video game, collecting loot and trying to finish one more round';break}
                    '^code$' {'writing code';break}
                    '^make$' {'working on a creative project';break}
                    '^social$' {'catching up in chat';break}
                    '^rhythm$' {'listening to music';break}
                    '^docs$' {'reading technical documentation';break}
                    '^article$' {'reading an article';break}
                    '^tutorial$' {'following a tutorial';break}
                    default {'at the computer'}
                }
                if($script:specificity -eq 0){
                    $description+=". Keep it generic. No topics, game titles, places or names."
                }elseif($ytTerms){
                    $description="Watching YouTube. Video topic: "+$(if($script:spotTopic){$script:spotTopic}elseif($titleHint){$titleHint}else{$pool.Replace('video-','')})
                }elseif($script:specificity -eq 2 -and $script:spotTopic -and !($background -and $script:spotTopic -eq $gameName)){
                    $description+=". Each joke must mention $script:spotTopic."
                }elseif($titleHint){$description+=". Topic clues: $titleHint"}
                if($recapCode -ge 0){
                    $description=[EhkoRecap]::Context($recapCode)
                    if($specificity -eq 0){
                        $description="Watching a live stream. Mood: "+[EhkoRecap]::Mood([EhkoRecap]::MoodIndex($recapCode))+". Humor: "+[EhkoRecap]::Style(($recapCode -shr 8) -band 3)+". No topics or game details."
                    }
                }
                if($playing){
                    $description="Playing $gameName. Make a dry joke about a game mechanic. Do not invent current events or progress."
                    if($specificity -eq 2){$description+=" Mention $gameName."}
                }
                if($speech){
                    $description+=" Streamer caption topic: $speech. Never quote speech."
                    if($recapCode -ge 0){$description+=" Connect this with the audience reaction in one punchline."}
                }
                if($ytTerms){
                    $description+=" Include "+$ytTerms.Split(',')[0]+" in each joke. Never quote speech."
                }
                $summary=Get-GroqSummary $pool $recapCode $Clues $Game $speech $ytTerms
                if($liveContext){
                    $description+=$liveContext
                    if($summary){$summary+=$liveContext}
                }
                if($creatorHint){
                    $description+=$creatorHint
                    if($summary){$summary+=$creatorHint}
                }
                if($isVideo){
                    $focus=if(!$matchedLive -and !$ytTerms -and !$spotTopic -and !$titleHint -and $pool -in 'video','stream'){
                        ' The subject is unknown. Joke only about watching, pausing, replaying or autoplay. Never guess what appears in the video.'
                    }else{
                        ' Keep every joke about the current video. Do not invent unrelated pets or characters.'
                    }
                    $description+=$focus
                    if($summary){$summary+=$focus}
                }
                if($matchedLive){
                    $extra=' '+$matchedLive.context+' React to the shared live discussion. Avoid repeating the game name or listing platforms.'
                    $description+=$extra
                    if($summary){$summary+=$extra}
                }
                if($playing){$summary=$description}
                if($pool -eq 'random'){
                    $summary=$description=New-RandomJokePrompt
                }elseif($gameFirst){
                    $description=$gameInput.text
                    $summary=$description.Replace('Write two dry jokes','Write dry jokes')
                }elseif($isGame){
                    $titleRule="The main topic is $gameName. Use a recognizable game detail if known. Never invent progress. "
                    $description=$titleRule+$description
                    if($summary){$summary=$titleRule+$summary}
                    if($pair){$pair.prompt=$titleRule+$pair.prompt}
                }elseif($background){
                    $lead="Game background: $gameName. $background Base EACH punchline on one concrete detail above. Name the mechanic or object. Never invent progress."
                    if(!$playing){$lead+=" Use live clues for the setup. Skip the game name."}
                    $description="$lead $description"
                    if($summary){$summary="$lead $summary"}
                    if($pair){$pair.prompt="$lead "+$pair.prompt}
                }
                if($pair){
                    Start-EhkoBatch $description $modelKey $budget $pair
                    if($batch){$batch.slot=$key;$script:pairStarts++;$script:pairResult='started'}
                }elseif($PrepareOnly -or ($gameFirst -and $usePair -and $speech -and $gameAdapterReady) -or !(Start-GroqFree $summary $description $modelKey $key $budget)){
                    Start-EhkoBatch $description $modelKey $budget
                    if($batch){$batch.slot=$key}
                }elseif($kickStream -and $anchor -and $summary.Contains("Main subject: $anchor.")){
                    $batch.kickSubject=$true
                }
                if($batch -and $gameFirst){
                    $batch.gamePattern=$gameInput.pattern
                    $batch.targets=$gameInput.targets
                    $batch.exclude=$gameInput.exclude
                    $batch.gameFirst=[bool]$gameFirst
                    $batch.gameName=$gameName
                    if($kickStream){$batch.kickSubject=[bool]($gameInput.chat -and $anchor -and $anchor -match $gameInput.pattern)}
                }
            }
        }catch{Stop-EhkoBatch}
    }
    return $picked
}
