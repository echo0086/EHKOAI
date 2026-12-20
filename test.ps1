$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
[void](New-Item -ItemType Directory -Force work)
foreach($test in Get-ChildItem ./tests -Filter '*.ps1'){
    & powershell.exe -NoProfile -File $test.FullName
    if($LASTEXITCODE){throw "Test failed: $($test.Name)"}
}
