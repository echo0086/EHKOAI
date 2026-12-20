function Initialize-Signer {
    if($Thumbprint){
        if($Dlib -or $Metadata){throw 'Select one signing provider only.'}
        if($Thumbprint -notmatch '^[a-f0-9]{40}$'){throw 'Expected a certificate thumbprint from CurrentUser\My.'}
        $cert=Get-Item -LiteralPath "Cert:\CurrentUser\My\$Thumbprint"
        if(!$cert.HasPrivateKey -or !$cert.Verify() -or $cert.Subject -eq $cert.Issuer -or
           @($cert.Extensions | Where-Object {$_.Oid.Value -eq '2.5.29.37'} | ForEach-Object {$_.EnhancedKeyUsages} | ForEach-Object {$_.Value}) -notcontains '1.3.6.1.5.5.7.3.3'){
            throw 'A trusted, current code-signing certificate and its private key are required.'
        }
    }elseif(!$Metadata -or !$Dlib -or !$Publisher){
        throw 'No signing identity configured. Set a certificate thumbprint or Artifact Signing metadata, Dlib and publisher subject. No release published.'
    }else{
        $config=Get-Content -LiteralPath $Metadata -Raw | ConvertFrom-Json
        if(!$config.CodeSigningAccountName -or !$config.CertificateProfileName -or
            $config.Endpoint -notmatch '^https://[a-z0-9-]+\.codesigning\.azure\.net/?$'){
            throw 'Expected an Azure public cloud Artifact Signing profile.'
        }
        Assert-MicrosoftFile $Dlib
    }
    if(!$SignTool){
        $cmd=Get-Command signtool.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if($cmd){$script:SignTool=$cmd.Source}
    }
    if(!$SignTool){throw 'Provide the full Windows SDK x64 SignTool path with -SignTool.'}
    Assert-MicrosoftFile $SignTool
}
function Assert-MicrosoftFile([string]$Path){
    $sig=Get-AuthenticodeSignature -LiteralPath $Path
    if($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '(^|, )O=Microsoft Corporation(,|$)'){
        throw "Microsoft signature verification failed for $Path"
    }
}
function Assert-ReleaseSignature([string]$Path){
    $sig=Get-AuthenticodeSignature -LiteralPath $Path
    if($sig.Status -ne 'Valid' -or !$sig.TimeStamperCertificate){throw "Invalid or untimestamped signature on $Path"}
    if($Thumbprint){
        if($sig.SignerCertificate.Thumbprint -ne $Thumbprint){throw "Unexpected signing certificate on $Path"}
    }elseif(!$Publisher -or $sig.SignerCertificate.Subject -ne $Publisher){throw "Unexpected publisher on $Path"}
    & $SignTool verify /pa /all /tw $Path
    if($LASTEXITCODE -ne 0){throw "SignTool verification failed on $Path"}
}
function Invoke-ReleaseSigning([string]$Path){
    $options=@('sign','/fd','SHA256','/tr','http://timestamp.acs.microsoft.com','/td','SHA256')
    if($Thumbprint){$options+=@('/s','My','/sha1',$Thumbprint)}
    else{$options+=@('/dlib',$Dlib,'/dmdf',$Metadata)}
    & $SignTool @options $Path
    if($LASTEXITCODE -ne 0){throw "Signing failed on $Path"}
    Assert-ReleaseSignature $Path
}
