$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview | Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
function Check($ok,$what){if(!$ok){throw $what}}
$file=[IO.File]::ReadAllText((Resolve-Path ./DiscordPhrases.ps1))
$block=$file.Substring($file.IndexOf('            $preferAI='))
$block=$block.Substring(0,$block.IndexOf('            if ((Sync-EhkoSettings)'))
$step=[scriptblock]::Create($block.Replace('                continue','                return'))
function Wait-ForControl([double]$seconds,[switch]$WakeOnAI){$script:waited=$seconds}
function Select-Phrase { $script:libraryCalls++;return 'library line' }
$options=@{AI=$true};$aiModuleLoaded=$true;$aiReady=$false;$gameBlocked=$false
$source='library';$specificity=2;$pool='stream';$theme=-1;$last='';$sentCount=1
$libraryCalls=0
foreach($seconds in 0,3,45,59.99,60,61){
    $grace=@{Elapsed=@{TotalSeconds=$seconds}}
    $waited=0
    . $step
    if($seconds -lt 60){Check ($waited -gt 0 -and !$libraryCalls) 'early library'}
    else{Check (!$waited -and $phrase -eq 'library line') 'missing fallback'}
}
$options.AI=$false;$grace=$null;$waited=0
. $step
Check ($phrase -eq 'library line' -and !$waited) 'AI off'
$options.AI=$true;$gameBlocked=$true
. $step
Check (!$waited -and $phrase -eq 'library line') 'game pause'
$gameBlocked=$false;$aiReady=$true;$nextRun=[datetime]::MaxValue
$cache['2|stream||']=[Collections.Generic.Queue[string]]::new([string[]]@('AI line first'))
. $step
Check (!$waited -and $source -eq 'local' -and $phrase -eq 'AI line first') 'AI priority'
$theme=[EhkoRecap]::Code(11,3,1)
$recapPage=@{Channel='mockstream'};$twitchGame='Elden Ring'
$cache["delivery|mockstream|2|11||Minecraft|"]=[Collections.Generic.Queue[string]]::new([string[]]@("Wrong game."))
$grace=@{Elapsed=@{TotalSeconds=30}}
. $step
Check ($waited -gt 0 -and $source -eq 'recap') 'recap early'
$waited=0
$cache["delivery|mockstream|2|11||Elden Ring|"]=[Collections.Generic.Queue[string]]::new([string[]]@('My pulse just set a personal best.'))
. $step
Check (!$waited -and $source -eq 'recapAI' -and $phrase.Contains('My pulse')) 'recap AI'
if($script:pendingSlot){Confirm-EhkoJoke $joke}
$grace.Elapsed.TotalSeconds=60
. $step
Check (!$waited -and $source -eq 'recap' -and $phrase.Contains('Elden Ring')) 'recap deadline'
'AI-first, 0-59.99s hold, 60s fallback, AI-off, game pause, and Twitch paths passed'




