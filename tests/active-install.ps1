$ErrorActionPreference='Stop'
Add-Type -Path ./Bridge.cs
$folder=Join-Path (Resolve-Path work).Path ("active-test-"+[guid]::NewGuid().ToString("N"))
[EhkoSettings]::FileName=Join-Path $folder settings.ini
$file=Join-Path $folder active-install.optin
if([ActiveInstall]::Enabled){throw "default enabled"}
[ActiveInstall]::Tick()
if(Test-Path $file){throw "default created ID"}
try {
    [ActiveInstall]::Set($true)
    $id=Get-Content -Raw $file
    if(![ActiveInstall]::Enabled -or $id -cnotmatch '^[0-9a-f]{32}$'){throw 'missing ID'}
    [ActiveInstall]::Set($true)
    if((Get-Content -Raw $file) -cne $id){throw 'duplicate ID'}
    [ActiveInstall]::Set($false)
    if([ActiveInstall]::Enabled -or (Test-Path $file)){throw 'failed opt out'}
    [ActiveInstall]::Set($true)
    if((Get-Content -Raw $file) -ceq $id){throw 'reused old ID'}
    Set-Content $file 'invalid'
    if([ActiveInstall]::Enabled){throw 'invalid consent'}
}finally{[ActiveInstall]::Set($false)}
'Passed default off, opt-in, deduplication, opt-out, invalid consent and ID replacement'
