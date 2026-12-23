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
$options=@{AI=$true};$aiModuleLoaded=$true;$aiReady=$false;$gameBlocked=$false
$source='';$specificity=2;$pool='stream';$theme=-1;$last='';$sentCount=1
$shown='Previous AI status'
function Clear-EhkoActivity {$script:cleared++;$script:shown='';$script:emptySince=$null}
. $step
Check ($waited -gt 0 -and !$phrase -and $emptySince) 'missing AI'
$script:emptySince=[datetime]::UtcNow.AddSeconds(-61)
$options.AI=$false;$waited=0
. $step
Check (!$phrase -and $waited -and !$cleared) 'AI off'
$options.AI=$true;$gameBlocked=$true;$waited=0
$script:emptySince=[datetime]::UtcNow.AddSeconds(-301)
. $step
Check ($waited -and !$phrase -and $cleared -eq 1) 'game pause and expiry'
$gameBlocked=$false;$aiReady=$true;$nextRun=[datetime]::MaxValue;$waited=0
$cache['2|stream||']=[Collections.Generic.Queue[string]]::new([string[]]@('AI line first'))
. $step
Check (!$waited -and $source -eq 'local' -and $phrase -eq 'AI line first') 'AI priority'
$theme=[EhkoRecap]::Code(11,3,1)
$recapPage=@{Channel='mockstream'};$twitchGame='Elden Ring'
$cache["delivery|mockstream|2|11||Minecraft|"]=[Collections.Generic.Queue[string]]::new([string[]]@("Wrong game."))
. $step
Check ($waited -gt 0 -and !$phrase) 'recap early'
$waited=0
$cache["delivery|mockstream|2|11||Elden Ring|"]=[Collections.Generic.Queue[string]]::new([string[]]@('My pulse just set a personal best.'))
. $step
Check (!$waited -and $source -eq 'recapAI' -and $phrase.Contains('My pulse')) 'recap AI'
if($script:pendingSlot){Confirm-EhkoJoke $joke}
. $step
Check ($waited -gt 0 -and !$phrase) 'recap depleted'
foreach($mode in 0,1,2){
    foreach($invalid in '', '  ', ('x'*129)){
        Check (![EhkoRecap]::Compose('mockstream',$mode,$theme,'Chess',$invalid)) 'invalid AI text'
    }
}
'AI-only delivery, expiry, AI off, game pause and empty recaps passed'
