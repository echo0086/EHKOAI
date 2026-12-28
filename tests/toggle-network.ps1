$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=(New-Item -ItemType Directory -Path ("work/quota-"+[guid]::NewGuid())).FullName
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
Add-Type @"
public class EhkoGroqRequest {
    public static int Calls;
    public static string Payload;
    public int Code=200,Remaining=99,Retry,Limit=100;
    public class Response { public bool IsCompleted=true;public string Result; }
    public Response Result=new Response();
    public EhkoGroqRequest(string key,string body){Calls++;Payload=body;}
    public void Cancel(){}
}
public class EhkoCpu{public static int Load(){return 0;}public static long FreeMB(){return 20000;}}
"@
function Start-EhkoBatch($context,$key){$script:localCalls++;$script:batch=@{key=$key}}
function Check($condition,$msg){if(!$condition){throw $msg};"passed $msg"}
$localCalls=0;$aiReady=$true;$specificity=2
$originalHeadline='Private Title';$script:spotTopic='Private Title'
$null=New-Item -ItemType Directory $groqDir
$fake='gsk_'+[guid]::NewGuid().ToString('N')
[IO.File]::WriteAllText($groqKeyFile, [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::Unicode.GetBytes($fake),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
$options=@{};Check (!(Start-GroqFree x x x x) -and ![EhkoGroqRequest]::Calls) noRequestsWithoutSetting
$options=@{Groq=$false};Check (!(Start-GroqFree x x x x) -and ![EhkoGroqRequest]::Calls) noRequestsWhenDisabled;$options.Groq=$true;$options.Personality='pirate';$activeHoliday=[EhkoHoliday]::Resolve('newyear',[datetime]::Today);$null=Select-EhkoPhrase stream '' 11 -Clues 'final boss fight' -DeliveryChannel 'privatestreamer' -Game 'Chess'
Check ($batch.cloud -and [EhkoGroqRequest]::Payload -match 'final boss fight' -and [EhkoGroqRequest]::Payload -notmatch 'Private|gsk_') 'sanitized prompt'
Check ([EhkoGroqRequest]::Payload -match 'nautical' -and [EhkoGroqRequest]::Payload -match 'countdown') 'Groq holiday prompt'
Check ($batch.budget -eq 3 -and [EhkoGroqRequest]::Payload -match 'Write 3 distinct') 'request up to three'
$slot=$batch.slot
$lines=@('alpha','beta','gamma','delta','epsilon','theta','sigma','omega','mu','tau')|ForEach-Object {"Midnight final boss fight demands a $_ refund."}
$batch.cloud.Result.Result=@{choices=@(@{message=@{content=($lines -join [environment]::NewLine)}})}|ConvertTo-Json -Depth 6
Update-EhkoBatch|Out-Null
Check ($cache[$slot].Count -eq 3 -and !(Start-GroqFree x x x x) -and [EhkoGroqRequest]::Calls -eq 1) 'ignore extra results and avoid requests while full'
$j=Select-EhkoPhrase stream '' 11 -Clues 'final boss fight' -DeliveryChannel 'privatestreamer' -Game 'Chess'
Check ($j -eq $lines[0]) 'queue'
Confirm-EhkoJoke $j
$null=Start-GroqFree 'Coding' 'local context' 'code' 'slot'
Check ($batch.budget -eq 1) 'request remaining slot only'
$batch.cloud.Code=429;$batch.cloud.Remaining=0
Update-EhkoBatch
Check ($localCalls -eq 1 -and $batch.slot -eq 'slot') '429 local takeover'
$batch=$null;$groqWait=0
Check (!(Start-GroqFree x x x x)) 'persisted cooldown'
$groqWait=0
$times=@(1..100|ForEach-Object {[datetime]::UtcNow.AddMinutes(-$_).Ticks}) 
Write-GroqUsage $times 0
Check (!(Start-GroqFree x x x x) -and [EhkoGroqRequest]::Calls -eq 2) '100 request cap'
$groqWait=0
Write-GroqUsage @([datetime]::UtcNow.AddDays(-2).Ticks) 0
Check (Start-GroqFree x x x x) 'automatic recovery'
$batch.cloud.Code=503
Update-EhkoBatch
Check ($localCalls -eq 2) 'network failure'
Check ((Get-Content $groqUsage -Raw) -notmatch 'gsk_|boss|Chess') 'usage file privacy'
$groqWait=0;$cache.Clear();$batch=$null
Write-GroqUsage @([datetime]::UtcNow.AddDays(-2).Ticks) 0
$options.RatedJokes=$true
$brief=New-RandomJokePrompt
Check (Start-GroqFree $brief $brief '2|random||' '2|random||') 'random Groq request'
Check ([EhkoGroqRequest]::Payload -match 'original standalone jokes' -and [EhkoGroqRequest]::Payload -match '60 characters' -and [EhkoGroqRequest]::Payload -match 'nautical') 'rated short Groq jokes'




