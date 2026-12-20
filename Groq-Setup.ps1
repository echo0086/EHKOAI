$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Security
[Windows.Forms.Application]::EnableVisualStyles()
$folder=Join-Path $env:LOCALAPPDATA 'EHKOAI'
$file=Join-Path $folder 'groq-free.dpapi'
$form=New-Object Windows.Forms.Form
$form.Text='EHKOAI   /   Cloud AI'
$form.StartPosition='CenterScreen'
$form.ClientSize=New-Object Drawing.Size(532,384)
$form.FormBorderStyle='FixedDialog'
$form.MaximizeBox=$false
$form.Font=New-Object Drawing.Font('Segoe UI',10)
function Add-Row($type,$text,$x,$y,$width,$height){
    $c=New-Object ("Windows.Forms."+$type)
    $c.Text=$text
    $c.SetBounds($x,$y,$width,$height)
    $form.Controls.Add($c)
    return $c
}
$title=Add-Row Label 'Groq Free  /  GPT-OSS 120B' 22 18 485 34
$title.Font=New-Object Drawing.Font('Segoe UI Semibold',15)
$null=Add-Row Label 'Send activity categories, game names and screened topics to Groq. Raw chat, captions and full window titles stay on this PC. Local AI takes over at the free limit or if Groq is unavailable.' 24 62 480 72
$link=Add-Row LinkLabel 'Create a key at console.groq.com/keys' 24 143 480 26
$link.Add_LinkClicked({[void][Diagnostics.Process]::Start('https://console.groq.com/keys')})
$box=Add-Row TextBox '' 24 173 480 32
$box.UseSystemPasswordChar=$true
$box.MaxLength=512
$ok=Add-Row CheckBox 'I verified this key belongs to a Free plan with no paid billing.' 24 209 485 36
$note=Add-Row Label 'Windows encrypts the key for your account. Never paste it into chat.' 24 252 485 55
$save=Add-Row Button 'Verify and enable' 325 319 179 41
$off=Add-Row Button 'Use local only' 24 319 140 41
$off.Add_Click({
    if([IO.File]::Exists($file)){[IO.File]::Delete($file)}
    $form.Close()
})
function Convert-GroqEntry([string]$value){
    $value=($value -replace '[\u200B-\u200F\u2060\uFEFF]','').Trim()
    $value=($value -replace '^(?:Bearer\s+|(?:export\s+)?GROQ_API_KEY\s*=\s*)','').Trim()
    $value=$value.Trim([char[]]@(34,39,96,8220,8221)).Trim()
    if($value -cmatch '\Agsk_[a-zA-Z0-9_-]{20,160}\z'){return $value}
    return ''
}
function Get-GroqIssue([string]$stage,[int]$code){
    if($stage -in 'protect','folder','write','verify','decrypt','compare','publish'){return "Groq accepted the key. Windows failed at $stage ($code). Local AI is still available."}
    if($stage -eq 'model'){return 'Groq accepted the key, but GPT-OSS 120B is unavailable for this organization. Check model access.'}
    if($stage -eq 'read'){return 'Groq responded, but EHKOAI could not read the model list. Please retry.'}
    switch($code){
        401 {return 'Groq rejected the key (401). Create a new key and paste the complete value from Groq.'}
        403 {return 'Groq denied access (403). Check organization permissions and network restrictions.'}
        429 {return 'Groq rate limit reached (429). Wait a few minutes before trying again.'}
        0 {return 'Could not reach Groq. Check your connection or firewall and try again.'}
        default {return "Groq returned HTTP $code. Try again later. Local AI remains available."}
    }
}
$save.Add_Click({
    if(!$ok.Checked){$note.Text='Please confirm your Groq plan first.';return}
    $token=Convert-GroqEntry $box.Text
    if(!$token){$note.Text='Paste the complete key starting with gsk_ using the copy button on Groq. No request was sent.';return}
    $save.Enabled=$false
    $note.Text='Checking model access with Groq...'
    $form.Refresh()
    $stage='connect'
    $code=0
    try{
        $req=[Net.HttpWebRequest]::Create('https://api.groq.com/openai/v1/models')
        $req.AllowAutoRedirect=$false
        $req.Timeout=12000
        $req.UserAgent='EHKOAI/2'
        $req.Headers['Authorization']='Bearer '+$token
        $res=$req.GetResponse()
        try{
            $code=[int]$res.StatusCode
            if($code -ne 200){throw 'unavailable'}
            $stage='read'
            $reader=[IO.StreamReader]::new($res.GetResponseStream())
            try{$models=$reader.ReadToEnd()|ConvertFrom-Json}finally{$reader.Dispose()}
            $stage='model'
            if('openai/gpt-oss-120b' -notin $models.data.id){throw 'unavailable'}
        }finally{$res.Dispose()}
        $stage='protect'
        $buf=[Text.Encoding]::Unicode.GetBytes([string]$token)
        try{
            $cipher=[Security.Cryptography.ProtectedData]::Protect($buf,$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        }finally{[Array]::Clear($buf,0,$buf.Length)}
        $encrypted=[Convert]::ToBase64String($cipher)
        $stage='folder'
        [void][IO.Directory]::CreateDirectory($script:folder)
        $tmp=$script:file+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
        try{
            $stage='write'
            [IO.File]::WriteAllText($tmp,$encrypted)
            $stage='verify'
            $stored=[IO.File]::ReadAllText($tmp)
            if($stored -cne $encrypted){throw 'Write mismatch'}
            $stage='decrypt'
            $clear=[Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($stored),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            try{
                $stage='compare'
                if(![string]::Equals([Text.Encoding]::Unicode.GetString($clear),[string]$token,[StringComparison]::Ordinal)){throw 'Verification failed'}
            }finally{[Array]::Clear($clear,0,$clear.Length)}
            $stage='publish'
            if([IO.File]::Exists($script:file)){[IO.File]::Replace($tmp,$script:file,$script:file+'.previous',$true);[IO.File]::Delete($script:file+'.previous')}
            else{[IO.File]::Move($tmp,$script:file)}
        }finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
        $box.Clear()
        $form.Close()
    }catch{
        $errorObject=$_.Exception
        if($stage -in 'protect','folder','write','verify','decrypt','compare','publish'){$code=$errorObject.GetBaseException().HResult}
        while($errorObject){
            if($errorObject -is [Net.WebException] -and $errorObject.Response){
                $code=[int]$errorObject.Response.StatusCode
                $errorObject.Response.Dispose()
                break
            }
            $errorObject=$errorObject.InnerException
        }
        $note.Text=Get-GroqIssue $stage $code
        $save.Enabled=$true
    }
})
$form.AcceptButton=$save
$form.Add_Shown({$form.Activate();$box.Focus()|Out-Null})
[void]$form.ShowDialog()
$form.Dispose()
