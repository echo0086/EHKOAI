$ErrorActionPreference='Stop'
$wpf="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\WPF"
Add-Type -Path .\Bridge.cs,.\CaptionTopics.cs,.\ChromeCaption.cs -ReferencedAssemblies System.dll,System.Core.dll,"$wpf\UIAutomationClient.dll","$wpf\UIAutomationTypes.dll","$wpf\WindowsBase.dll" -ErrorAction Stop
[ChromeCaption]::LoadCatalog((Resolve-Path ./YouTube/topics.js).Path)
if([ChromeCaption]::CatalogMatch('A game!') -ne 'game' -or [ChromeCaption]::CatalogMatch('zzzzzyyyyy')){throw 'Catalog only'}
foreach($test in @(
    @('kick.demo','https://kick.com/demo',$true),
    @('demo','https://www.twitch.tv/demo/',$true),
    @('demo','https://www.twitch.tv/other',$false),
    @('demo','https://kick.com/demo',$false),
    @('kick.demo','https://kick.com.evil.invalid/demo',$false),
    @('kick.demo','https://kick.com/demo/clips',$false),
    @('yt:ABCDEFGHIJK','https://www.youtube.com/watch?v=ABCDEFGHIJK&t=12',$true),
    @('yt:ABCDEFGHIJK','https://www.youtube.com/watch?v=ABCDEFGHIJK&v=aaaaaaaaaaa',$false),
    @('yt:ABCDEFGHIJK','https://www.youtube.com/watch?v=abcdefghijk',$false)
)){
    if([ChromeCaption]::Matches($test[0],$test[1]) -ne $test[2]){throw 'Caption source isolation'}
}
[ChromeCaption]::Clear()
if([ChromeCaption]::Verify('demo','game')){throw 'Missing bubble'}
[EhkoSettings]::FileName=Join-Path (Resolve-Path ./work).Path "caption-test-$PID.ini"
foreach($legacy in 'primary|True|False|False|True|30','primary|True|False|False|True|30|False'){
    [IO.File]::WriteAllText([EhkoSettings]::FileName,$legacy)
    $opt=[EhkoSettings]::Load()
    if($opt.ChromeCC -or $opt.Code -cne $legacy){throw 'Default consent'}
    $opt.ChromeCC=$true;$opt.Save();$copy=[EhkoSettings]::Load()
    if(!$copy.ChromeCC -or $copy.Groq -ne $opt.Groq){throw 'Toggle persistence'}
    $copy.ChromeCC=$false
    if($copy.Code -cne $legacy){throw 'Settings round trip'}
}
'Passed Chrome Live Caption opt-in, catalog and source checks'
foreach($label in 'Stream - Audio playing','Stream - Audio playing - High memory usage - 894 MB','Stream - Audio playing - High memory usage - 1.2 GB'){
    if(![ChromeCaption]::Audible($label)){throw 'Missed Chrome audio badge'}
}
foreach($label in 'Stream - High memory usage - 894 MB','Stream - Audio muted','Audio playing','Stream - Audio playing a song'){
    if([ChromeCaption]::Audible($label)){throw 'False audio badge'}
}
# Synthetic bubble observations never interact with real Chrome windows.
$flags=[Reflection.BindingFlags]'NonPublic,Static'
$observe=[ChromeCaption].GetMethod('Observe',$flags)
$topic=[ChromeCaption].GetField('topic',$flags)
function Test-CaptionSample([int]$window,[int]$bubble,$text,[long]$time,[bool]$expect){
    $null=$observe.Invoke($null,[object[]]@([intptr]$window,[intptr]$bubble,$text,'Connected',$time))
    if([bool]$topic.GetValue($null) -ne $expect){throw "Unexpected topic state at $time"}
}
Test-CaptionSample 1 2 'boss fight' 10000 $false
Test-CaptionSample 1 2 'boss fight again' 11000 $true
Test-CaptionSample 1 2 '' 12000 $true
Test-CaptionSample 1 2 'boss fight again' 13000 $true
Test-CaptionSample 1 2 '' 19000 $false
Test-CaptionSample 1 2 'boss fight' 20000 $false
Test-CaptionSample 1 2 'boss fight again' 21000 $true
Test-CaptionSample 1 3 'boss fight' 22000 $false
Test-CaptionSample 1 3 'boss fight again' 23000 $true
Test-CaptionSample 4 3 'boss fight' 24000 $false
Test-CaptionSample 4 3 'boss fight again' 25000 $true
Test-CaptionSample 0 0 $null 26000 $false
[ChromeCaption]::Clear()
'Passed Chrome memory badges, brief blanks, stale input, window and bubble changes'
