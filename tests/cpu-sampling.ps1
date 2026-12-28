$ErrorActionPreference='Stop'
. ./LocalAI.ps1
Add-Type 'public class EhkoCpu { public static int polls; public static int Load(){return ++polls==1?0:100;} public static long FreeMB(){return 16000;} }'
function Stop-EhkoBatch {$script:batch=$null}
$batch=@{proc=@{HasExited=$false};reader=@{Complete=''};started=[datetime]::UtcNow;key='random';nextLoadCheck=[datetime]::MinValue}
Update-EhkoBatch
Update-EhkoBatch
if(!$batch -or [EhkoCpu]::polls -ne 1){throw 'Duplicate CPU sample'}
$batch.nextLoadCheck=[datetime]::MinValue
Update-EhkoBatch
if($batch -or [EhkoCpu]::polls -ne 2){throw 'High load ignored'}
'Passed local CPU polling and busy guard'
