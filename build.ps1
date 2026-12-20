param([switch]$Installer)
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
[void](New-Item -ItemType Directory -Force work)
& ./tools/panel.ps1
& ./tools/youtube.ps1

if($Installer){& ./release/build.ps1 -Unsigned}

