$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
. ./LocalAI.ps1
Add-Type -Path ./Bridge.cs
Add-Type -Path ./EhkoCpu.cs
$src=Get-Content -Raw ./ChatSummary.cs
Add-Type -TypeDefinition ($src+@"
public class FreshChatTest{
    public static bool Run(){
        long now=0; var c=new ChatSummary(()=>now);
        int t,m,d,e; string h;
        for(int i=0;i<12;i++)c.Add("chess opening");
        c.Describe(out t,out m,out d,out e,out h,null,true);
        if(!h.Contains("chess"))return false;
        now=31L*System.Diagnostics.Stopwatch.Frequency;
        c.Describe(out t,out m,out d,out e,out h,null,true);
        if(h!="")return false;
        now=61L*System.Diagnostics.Stopwatch.Frequency;
        c.Describe(out t,out m,out d,out e,out h,null,true);
        if(t!=-1||h!="")return false;
        c.Describe(out t,out m,out d,out e,out h);
        return h.Contains("chess");
    }
}
"@)
if(![FreshChatTest]::Run()){throw 'Stale chat'}
function Test-EhkoPause {return $false}
function Start-GroqFree {$script:cloudCalls++;return $false}
function Start-EhkoBatch($context,$key,$budget,$pair){$script:batch=@{key=$key;pair=$pair;kickSubject=[bool]$pair;budget=1}}
$cloudCalls=0;$adapterReady=$aiReady=$true;$specificity=2
$options=@{Groq=$true;AI=$true;ChromeCC=$true};$chromeTopic='a boss fight';$chromeSource='kick.test'
$recapPage=@{Kick=$true;Channel='kick.test';Topic='a boss fight'}
function Pick {Select-EhkoPhrase stream '' 65946 -Clues 'dodge' -Game 'Just Chatting' -Caption 'a boss fight' -DeliveryChannel 'kick.test'}
$null=Pick
if(!$batch.pair -or $cloudCalls -or $batch.slot -notlike '*|trained'){throw 'Trained route bypassed'}
$line='A boss fight deserves a dodge tutorial.'
Save-EhkoLines ($line+[Environment]::NewLine)
$slot=$batch.slot;$batch=$null
if((Pick) -cne $line -or !$usedAdapter -or $kickSubject -ne 'dodge'){throw 'Missing adapter provenance'}
$kickExpiry[$slot]=[datetime]::UtcNow.AddSeconds(-1)
if((Pick) -or $usedAdapter -or $cache[$slot]){throw 'Stale queue'}
$batch=@{key='2|stream|game|channel:kick.test|cc:forge';title=''}
Save-EhkoLines ("The forge needs a coffee break."+[Environment]::NewLine)
if(!$kickExpiry.ContainsKey($batch.key)){throw 'Caption-only queue has no expiry'}
$kickExpiry[$batch.key]=[datetime]::UtcNow.AddSeconds(-1)
$captionKey=$batch.key;$batch=$null
$null=Pick
if($cache[$captionKey]){throw 'Expired caption-only queue survived'}
'Passed Kick freshness, Chrome input, local priority, queue expiry and trained attribution'
