$ErrorActionPreference='Stop'
Add-Type -Path ./Bridge.cs
# Exercise scheduling with a local capture instead of contacting the production service.
$source=Get-Content ./Bridge.cs -Raw
$start=$source.IndexOf('public static class ActiveInstall')
$end=$source.IndexOf('        ThreadPool.QueueUserWorkItem',$start)
$mock=$source.Substring($start,$end-$start)+' captured.Add(id); } public static System.Collections.Generic.List<string> captured=new System.Collections.Generic.List<string>(); public static void Due(){next=0;} }'
Add-Type -TypeDefinition ('using System;'+$mock.Replace('class ActiveInstall','class FirstRun')+$mock.Replace('class ActiveInstall','class SecondRun'))
[FirstRun]::Tick()
[FirstRun]::Tick()
if([FirstRun]::captured.Count -ne 1){throw 'check-in cadence'}
[FirstRun]::Due()
[FirstRun]::Tick()
[SecondRun]::Tick()
$id=[FirstRun]::captured[0]
if($id -cnotmatch '^[a-f0-9]{32}$' -or $id -cne [FirstRun]::captured[1] -or $id -ceq [SecondRun]::captured[0]){throw 'session identifier lifetime'}
if(!$source.Contains('https://www.manicformania.com/api/active') -or !$source.Contains('req.AllowAutoRedirect=false') -or !$source.Contains('next=now+90000') -or $source.Contains('active-install.optin')){throw 'check-in transport'}
'Passed automatic check-ins, throttling, session rotation and HTTPS endpoint'
