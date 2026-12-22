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
