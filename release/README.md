# EHKOAI release signing

## GitHub releases

Update the version in Panel.cs, release/Setup.cs, release/setup.manifest and release/build.ps1 together. From the repository root, run `.\restore.ps1`, `.\test.ps1`, `.\build.ps1` and `.\release\build.ps1 -Online -Unsigned` for an unsigned download. For a signed build, use the signing options below with `-Online` and omit `-Unsigned`.

Publish the verified setup as **EHKOAI-Setup.exe** in a stable release tagged `vMAJOR.MINOR.PATCH` matching the executable. GitHub supplies the asset digest. Mark it as latest after the upload completes. Keep the filename stable for both the README and the dashboard. The full offline setup exceeds GitHub's per-asset size limit.

The regular build requires an identity and the Windows SDK x64 SignTool. It packages the current EHKOAI.exe from the adjacent EHKOAI folder. Rebuild that executable after changing the dashboard source. Run the commands below in PowerShell from this folder.

## Microsoft Artifact Signing

Follow [Microsoft's integration guide](https://learn.microsoft.com/en-us/azure/trusted-signing/how-to-signing-integrations) to set up a public trust profile, authenticate with access to sign, and install SignTool and the matching x64 client library. Keep metadata outside the distribution folder. Supply the exact certificate subject, including organization and location fields, from the validated profile.

~~~powershell
.\build.ps1 -SignTool 'C:\SDK\x64\signtool.exe' -Dlib 'C:\Signing\x64\Azure.CodeSigning.Dlib.dll' -Metadata 'C:\Signing\metadata.json' -Publisher 'REPLACE WITH EXACT SUBJECT'
~~~

For automatic builds, set EHKOAI_SIGNTOOL, EHKOAI_SIGN_DLIB, EHKOAI_SIGN_METADATA and EHKOAI_SIGN_SUBJECT in the build environment. Then run .\build.ps1. Use only trusted Microsoft tools and a public trust certificate profile.

## Windows certificate store

Alternatively use a publicly trusted code-signing certificate in CurrentUser\My with access to its private key. Set EHKOAI_SIGNTOOL and EHKOAI_SIGN_THUMBPRINT, leaving the cloud provider variables unset, or pass them directly.

~~~powershell
.\build.ps1 -SignTool 'C:\SDK\x64\signtool.exe' -Thumbprint 'REPLACE WITH 40 HEX CHARACTERS'
~~~

The thumbprint identifies the certificate. Signatures and RFC 3161 timestamps use SHA-256. No private key should be copied into the project.

## Verification and output

The build signs staged copies of EHKOAI.exe and the three PowerShell scripts before computing package hashes. It signs the completed installer and verifies signatures, expected publisher or certificate, timestamps, extraction and payload hashes before publishing EHKOAI-Setup-Signed.exe in the parent folder. It preserves third-party files as supplied. They are covered by the installer signature and individual hashes but may lack their own signatures.

Use .\build.ps1 -Probe for a full offline extraction test without publishing or signing. Use -Unsigned only for a separate local test build. Neither command replaces a signed release. Check build exit status before distributing anything. A previous successful release may still exist after a failed build.

Before public distribution, test on a separate clean Windows PC with default trust settings. A locally trusted enterprise certificate may not be trusted on other PCs. SmartScreen reputation can vary even for valid signatures.
