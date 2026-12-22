$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
$key='recap|11|dodge|game:Example|cc:a boss fight'
$context=[EhkoRecap]::Context(11)+' Streamer caption topic: a boss fight. Never quote speech.'
$pair=Get-EhkoRecapAdapterPrompt 11 'dodge' 'a boss fight'
if(!$pair -or $pair.subject -ne 'dodge' -or $pair.caption -ne 'a boss fight'){throw 'Missing prompt fields'}
foreach($invalid in '','password','untrusted|term','a very long unsupported topic'){
    if(Get-EhkoRecapAdapterPrompt 11 $invalid 'a boss fight'){throw 'Unexpected adaptation'}
}
$specificity=0
if(Get-EhkoRecapAdapterPrompt 11 'dodge' 'a boss fight'){throw 'Vague mode'}
$specificity=1
foreach($slot in 'delivery|kick.demo|1','delivery|demo|1'){
    $batch=@{key=$key;slot=$slot;pair=$pair;kickSubject=$true}
    Save-EhkoLines ("Dodge without a clue.`nA boss fight finally ended with a dodge.`nDodge advice for a boss fight`nEach response includes dodge and a boss fight verbatim.`nA boss fight needs a dodge password.`nDodge advice for a boss fight.`n")
    if($cache[$slot].Count -ne 1 -or $cache[$slot].Peek().Trim() -ne 'Dodge advice for a boss fight.'){throw 'Topic or safety filtering'}
}
'Recap adapter prompt isolation, topic grounding and filtering passed'
