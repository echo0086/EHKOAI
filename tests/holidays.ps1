$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
$dir=New-Item -ItemType Directory -Path ('work/holiday-'+[guid]::NewGuid())
[EhkoSettings]::FileName=Join-Path $dir.FullName 'settings.ini'
foreach($day in @(
    @('2026-12-25','christmas'),@('2026-12-26','newyear'),@('2027-01-01','newyear'),
    @('2027-01-02','mlk'),@('2027-03-28','easter'),@('2027-03-29','mothers'),
    @('2027-05-31','memorial'),@('2027-06-20','fathers'),@('2027-09-06','labor'),
    @('2027-11-25','thanksgiving'),@('2027-11-26','christmas'),@('2028-06-18','fathers'),
    @('2028-06-19','juneteenth'),@('2028-06-20','fourth')
)){
    if([EhkoHoliday]::Resolve('auto',[datetime]$day[0]).Id -ne $day[1]){throw "Calendar failed for $day"}
}
foreach($choice in [EhkoHoliday]::Choices){
    $settings=[EhkoSettings]::new()
    $settings.Holiday=$choice.Id;$settings.Groq=$false;$settings.ChromeCC=$true;$settings.Rolling=$false
    $settings.Save()
    if([EhkoSettings]::Load().Code -cne $settings.Code){throw 'Settings mismatch'}
}
[IO.File]::WriteAllText([EhkoSettings]::FileName,'primary|True|False|False|True|30')
if([EhkoSettings]::Load().Holiday -ne 'off'){throw 'Legacy settings'}
if(![EhkoSettings]::Load().RandomJokes){throw 'Default idle mode'}
$settings.RandomJokes=$false;$settings.Personality='shuffle';$settings.Save()
if([EhkoSettings]::Load().Code -cne $settings.Code){throw 'Idle switch persistence'}
[IO.File]::WriteAllText([EhkoSettings]::FileName,'primary|True|False|False|True|30|True|True|True|INVALID')
$rejected=$false
try{$null=[EhkoSettings]::Load()}catch{$rejected=$true}
if(!$rejected){throw 'Invalid holiday'}
$activeHoliday=[EhkoHoliday]::Resolve('newyear',[datetime]'2027-05-31')
if((Add-EhkoThemes 'test') -notmatch 'countdown'){throw 'Theme missing'}
foreach($cloud in $false,$true){
    $batch=@{key='play';title='';gameFirst=$true;gamePattern='conveyor';cloud=$cloud}
    $cache.Clear()
    $null=Save-EhkoLines ("My conveyor belt needs a raise."+[Environment]::NewLine+"My countdown starts on a conveyor belt."+[Environment]::NewLine+"Midnight should come with a refund.")
    if($cache.play.Count -ne 1 -or $cache.play.Peek() -notmatch 'countdown'){throw 'Theme or activity filter failed'}
}
$activeHoliday=$null
if((Add-EhkoThemes 'plain') -cne 'plain'){throw 'Theme off'}
'Passed holiday calendar, manual selection, persistence and AI filters'
# Trigger a date rollover without touching the Windows clock or live settings.
$source=Get-Content ./Control.ps1 -Raw
$start=$source.IndexOf('function Sync-EhkoSettings')
$body=$source.Substring($start,$source.IndexOf('function Test-MonitoredPage')-$start)
$body=$body.Replace('[datetime]::Today','$testDay').Replace('[EhkoBridge]::StopRequested()','$false').Replace('[PhraseWindow]::Selected=$options.Display','')
function Sync-EhkoSpecificity {return $false}
. ([scriptblock]::Create($body))
$settings.Holiday='auto';$settings.Save()
$options=[EhkoSettings]::new();$aiModuleLoaded=$true;$batch=$null;$configStamp=-1
$testDay=[datetime]'2026-12-31'
if(!(Sync-EhkoSettings) -or $activeHoliday.Id -ne 'newyear'){throw 'Auto not applied'}
$cache.test=[Collections.Generic.Queue[string]]::new()
$cache.test.Enqueue('Countdown to midnight.')
$testDay=$testDay.AddDays(1)
if((Sync-EhkoSettings) -or !$cache.test.Count){throw 'Early theme change'}
$testDay=$testDay.AddDays(1)
if(!(Sync-EhkoSettings) -or $activeHoliday.Id -ne 'mlk' -or $cache.Count){throw 'Stale holiday queue'}
'Passed automatic rollover and queue reset'
$settings.Personality='pirate';$settings.Save()
$cache.test=[Collections.Generic.Queue[string]]::new()
$cache.test.Enqueue('Old style')
$configStamp=-1
if(!(Sync-EhkoSettings) -or $cache.Count -or $options.Personality -ne 'pirate'){throw 'Old personality queue'}
$activeHoliday=[EhkoHoliday]::Resolve('newyear',$testDay)
foreach($voice in [EhkoStyle]::Choices){
    $options.Personality=$voice.Id;$options.Save()
    if([EhkoSettings]::Load().Personality -ne $voice.Id){throw 'Voice persistence'}
    $prompt=Add-EhkoThemes 'Write two dry jokes about fishing.'
    if($prompt -notmatch 'countdown' -or $prompt -notmatch 'fishing'){throw 'Lost activity or holiday'}
    if($voice.Id -notin 'shuffle','default' -and !$prompt.Contains($voice.Instruction)){throw 'Missing personality'}
}
$options.Personality='shuffle'
1..15|ForEach-Object {
    $previousVoice=$lastVoice
    $null=Add-EhkoThemes 'Write a joke'
    if(!$lastVoice -or $lastVoice -eq $previousVoice){throw 'Repeated shuffled voice'}
}
'Passed style selection, combined holiday prompts and shuffle'
