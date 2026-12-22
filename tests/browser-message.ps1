$ErrorActionPreference='Stop'
# Exercise the host's wire format without opening the live browser feeds.
Add-Type -AssemblyName System.Web.Extensions
$types=Add-Type -Path ./YouTubeHost.cs,./Bridge.cs -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll,System.Drawing.dll,System.Windows.Forms.dll -PassThru
$reportType=$types | Where-Object FullName -eq 'YouTubeHost+Report'
$json=[System.Web.Script.Serialization.JavaScriptSerializer]::new()
$report=$json.Deserialize('{"playing":[{"title":"Example","channel":"Creator","id":"abcdefghijk","live":true,"topics":[4,7],"chat":42,"x":10,"y":20}],"kick":[{"title":"example","cue":true,"focus":true,"level":5,"progress":42,"streak":2}]}',$reportType)
$v=$report.playing[0]
$k=$report.kick[0]
if($v.title -cne 'Example' -or $v.channel -cne 'Creator' -or $v.id -cne 'abcdefghijk' -or !$v.live -or $v.chat -ne 42 -or $v.topics -or $v.x -ne 10 -or $v.y -ne 20){throw 'YouTube data lost'}
if($k.cue -or !$k.focus -or $k.level -ne 5 -or $k.progress -ne 42 -or $k.streak -ne 2 -or $k.title -cne 'example'){throw 'Kick data lost'}
if($v.remaining -ne -1 -or $v.level -ne -1 -or $k.live -or $v.cue){throw 'Incorrect missing field defaults'}
'Passed Chrome native message parsing and defaults'
