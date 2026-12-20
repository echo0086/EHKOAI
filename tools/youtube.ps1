$ErrorActionPreference='Stop'
& "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:exe /platform:x64 /optimize+ /codepage:65001 /resource:YouTube\topics.js,topics.js /out:EHKOAI.YouTubeCC.exe /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Web.Extensions.dll Bridge.cs YouTubeHost.cs
if($LASTEXITCODE){throw 'Chrome host build failed'}

