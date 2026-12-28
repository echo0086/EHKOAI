param([switch]$Online,[switch]$Probe,[switch]$Unsigned,
    [string]$Thumbprint=$env:EHKOAI_SIGN_THUMBPRINT,
    [string]$SignTool=$env:EHKOAI_SIGNTOOL,
    [string]$Dlib=$env:EHKOAI_SIGN_DLIB,
    [string]$Metadata=$env:EHKOAI_SIGN_METADATA,
    [string]$Publisher=$env:EHKOAI_SIGN_SUBJECT)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$base=(Resolve-Path "$PSScriptRoot\..").Path
$run=Join-Path $PSScriptRoot ('..\work\packaging\test-'+[guid]::NewGuid().ToString('N'))
$signedBuild=!$Unsigned -and !$Probe
. "$PSScriptRoot\Signing.ps1"
if($signedBuild){Initialize-Signer}
New-Item -ItemType Directory -Path $run | Out-Null
Write-Host "Build folder $run"
$target=Join-Path $run 'EHKOAI-Setup.exe'
$model='Qwen3-4B-Instruct-2507-Q4_K_M.gguf'
$files=@('DiscordPhrases.ps1','Control.ps1','LocalAI.ps1','Groq.ps1','Groq-Setup.ps1','Bridge.cs','EhkoCpu.cs','GameContext.cs','CaptionTopics.cs','ChromeCaption.cs','CaptionPlayer.cs','Player.html','WebView2Loader.dll','Microsoft.Web.WebView2.Core.dll','Microsoft.Web.WebView2.Wpf.dll','Panel.xaml','EHKOAI.png','README.md',$model)
$files+=@('EHKOAI.YouTubeCC.exe','ehkoai.youtube.json','YouTubeHost.cs','YouTube\manifest.json','YouTube\player.js','YouTube\kick.js','YouTube\worker.js','YouTube\topics.js','YouTube\chat.js','YouTube\options.html')
if($Online){$files=@($files|Where-Object {$_ -ne $model})}
$adapter=Join-Path $base 'EHKOAI-Recap.gguf'
if(Test-Path -LiteralPath $adapter){
    if((Get-FileHash -LiteralPath $adapter -Algorithm SHA256).Hash -ne '4A78EFFA0F778DCCCFEC45AFF88709F90BA5314550614220658CBF4E5704C76F'){throw 'Unexpected recap adapter'}
    $files+='EHKOAI-Recap.gguf'
}
$gameAdapter=Join-Path $base 'EHKOAI-Game.gguf'
if(Test-Path -LiteralPath $gameAdapter){
    if((Get-FileHash -LiteralPath $gameAdapter -Algorithm SHA256).Hash -ne '1123BF312AFE098F9BF54367DFCB67BB9A45BAB2EB32B9AEBCC8A5A2ECB42015'){throw 'Unexpected game adapter'}
    $files+='EHKOAI-Game.gguf'
}
$files+=@('jokes\top-1000.json','jokes\README.md','jokes\LICENSE.txt')
$files+=@('Updater.cs','EHKOAI.exe','DesktopOptions.cs','TwitchClient.cs','ChatSummary.cs','Recap.cs','KickTab.cs')
$appVersion=(Get-Item -LiteralPath (Join-Path $base 'EHKOAI.exe')).VersionInfo.FileVersion
if($appVersion -ne '2.5.9.0'){throw "Expected EHKOAI 2.5.9.0, found $appVersion"}
$files+=@(Get-ChildItem -LiteralPath $base -File | Where-Object {($_.Name -match '^Panel\.cs$|^EHKOAI\.exe\.config$|\.md$|^(LICENSE|NOTICE)') -and $_.Name -ne 'README.md' -and $_.Name -notmatch 'backup|settings|\.log$'} | ForEach-Object {$_.Name})
foreach($folder in @('runtime','licenses')){
    $entries=@(Get-ChildItem -LiteralPath (Join-Path $base $folder) -Recurse -File | Where-Object {$_.Name -notmatch '(?i)backup|settings|\.log$|\.tmp$|\.bak$'})
    if(!$entries.Count){throw "Missing files in $folder"}
    $files+=@($entries | ForEach-Object {$_.FullName.Substring($base.Length+1)})
}
$stage=@{}
if($signedBuild){
    foreach($file in 'EHKOAI.exe','DiscordPhrases.ps1','Control.ps1','LocalAI.ps1','Groq.ps1','Groq-Setup.ps1'){
        $stage[$file]=Join-Path $run $file
        Copy-Item -LiteralPath (Join-Path $base $file) -Destination $stage[$file]
        Invoke-ReleaseSigning $stage[$file]
    }
}
$manifest=foreach($file in $files){
    if($file -notmatch '^[A-Za-z0-9_ ()+.,\-\\]+$' -or $file.Contains('..')){ throw "Unexpected path $file" }
    $source=if($stage.ContainsKey($file)){$stage[$file]}else{Join-Path $base $file}
    $hash=(Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    if($file -eq $model -and $hash -ne '3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597'){throw 'Model did not match expected hash'}
    [pscustomobject]@{Name=$file;Size=(Get-Item -LiteralPath $source).Length;Hash=$hash}
}
$manifest | Export-Csv (Join-Path $run 'manifest.csv')
$lines=$manifest | ForEach-Object {'new Entry(@"'+$_.Name+'",'+$_.Size+'L,"'+$_.Hash+'"),'}
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$argsList=@('/nologo','/optimize+','/platform:x64','/target:winexe',"/win32manifest:$PSScriptRoot\setup.manifest",'/r:System.Windows.Forms.dll','/r:System.Drawing.dll',"/out:$target")
Add-Type -AssemblyName System.Drawing
$iconPath=Join-Path $run Setup.ico
$ico=[Drawing.Icon]::ExtractAssociatedIcon((Join-Path $base EHKOAI.exe))
$st=[IO.File]::Create($iconPath)
try{$ico.Save($st)}finally{$st.Dispose();$ico.Dispose()}
$argsList+="/win32icon:$iconPath"
$stub=0L
$meta=Join-Path $run Data.cs
foreach($pass in 1..4){
    @('internal static partial class Setup { internal const long StubSize='+$stub+'L; internal static readonly Entry[] Files=new Entry[]{'
    $lines
    '};}') | Set-Content $meta -Encoding ASCII
    & $csc @argsList "$PSScriptRoot\Setup.cs" $meta
    if($LASTEXITCODE){throw 'Installer compilation failed'}
    $newSize=(Get-Item $target).Length
    if($stub -eq $newSize){break}
    if($pass -eq 4){ throw 'Unstable setup stub size' }
    $stub=$newSize
}
Write-Host "Compiled stub $stub, packaging $($manifest.Count) files"
$out=[IO.File]::Open($target,[IO.FileMode]::Append,[IO.FileAccess]::Write)
try{
    foreach($item in $manifest){
        $source=if($stage.ContainsKey($item.Name)){$stage[$item.Name]}else{Join-Path $base $item.Name}
        $in=[IO.File]::OpenRead($source)
        try{$in.CopyTo($out,1048576)}finally{$in.Dispose()}
    }
}finally{$out.Dispose()}
if($signedBuild){Invoke-ReleaseSigning $target}
$dest=Join-Path $run 'verify'
Write-Host 'Testing offline extraction'
$process=Start-Process -FilePath $target -ArgumentList ('--extract-only "'+$dest+'"') -WindowStyle Hidden -RedirectStandardError (Join-Path $run error.txt) -PassThru -Wait
if($process.ExitCode -ne 0){throw "Verification exit $($process.ExitCode)"}
if(@(Get-ChildItem -LiteralPath $dest -Recurse -File).Count -ne $manifest.Count){throw 'Payload count mismatch'}
foreach($item in $manifest){
    $extracted=(Join-Path $dest $item.Name)
    if((Get-FileHash -LiteralPath $extracted).Hash -ne $item.Hash){ throw "Payload mismatch $($item.Name)" }
}
if(!$Probe){
    if($signedBuild){
        foreach($file in $stage.Keys){Assert-ReleaseSignature (Join-Path $dest $file)}
        Assert-ReleaseSignature $target
    }
    $name=if($signedBuild){'EHKOAI-Setup-Signed.exe'}else{'EHKOAI-Setup-Unsigned.exe'}
    $publish=Join-Path $base $name
    $previous=Join-Path $run Previous-Setup.exe
    if((Get-Item -LiteralPath $target).VersionInfo.FileVersion -ne '2.5.9.0'){throw 'Setup has the wrong version'}
    $expected=(Get-FileHash $target).Hash
    if([IO.File]::Exists($publish)){
        $old=Get-Item -LiteralPath $publish
        if($old.VersionInfo.ProductName -ne 'EHKOAI' -or ($old.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Destination is not an EHKOAI installer'}
        [IO.File]::Replace($target,$publish,$previous)
    } else {
        [IO.File]::Move($target,$publish)
    }
    if($expected -ne (Get-FileHash $publish).Hash){
        if([IO.File]::Exists($previous)){[IO.File]::Replace($previous,$publish,$target)}
        throw 'Published hash mismatch'
    }
    $target=$publish
}
Get-Item $target | Select-Object Name,Length
Get-FileHash $target | Format-List Algorithm,Hash
Write-Host 'PASS - extracted and verified all bundled files without installing or launching EHKOAI'




