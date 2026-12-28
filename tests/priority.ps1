$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
Add-Type -Path ./Bridge.cs
$folder=New-Item -Type Directory -Path ("work/priority-"+[guid]::NewGuid())
[EhkoSettings]::FileName=Join-Path $folder.FullName settings.ini
$options=[EhkoSettings]::new()
$options.Holiday='auto';$options.Personality='shuffle'
function Get-PreferredPool($kind){
    if($available -notcontains $kind){
        $script:recapPage=@{Channel='stale'}
        $script:spotExcerpt='stale'
        return 'hold'
    }
    return $pools[[string]$kind]
}
$pools=@{G='play';K='stream-kick';T='stream-twitch';Y='video';R='random'}
function Test-Order($prefix,$remaining){
    if($remaining){
        foreach($c in $remaining.ToCharArray()){Test-Order ($prefix+$c) ($remaining.Replace([string]$c,''))}
        return
    }
    $options.Priority=$prefix
    $options.Save()
    if([EhkoSettings]::Load().Code -cne $options.Code){throw 'Order persistence'}
    foreach($skip in 0..4){
        $available=$prefix.Substring($skip).ToCharArray()
        $options.RandomJokes=$available -contains 'R'
        $result=Get-StatusPool
        if($result -ne $pools[[string]$available[0]] -or $recapPage -or $spotExcerpt){throw "Invalid choice $prefix $skip $result"}
    }
    $script:count++
}
$count=0
Test-Order '' 'GKTYR'
if($count -ne 120){throw 'Incomplete ordering'}
$options.Priority='RGKTY';$options.RandomJokes=$true;$available='GKTY'.ToCharArray()
foreach($flag in 'Paused','AI','RandomJokes'){
    $options.$flag=!$options.$flag
    if((Get-StatusPool) -eq 'random'){throw "Blocked jokes $flag"}
    $options.$flag=!$options.$flag
}
[IO.File]::WriteAllText([EhkoSettings]::FileName,$options.Code.Replace('RGKTY','RGKTT'))
try{$null=[EhkoSettings]::Load();throw 'Invalid priority accepted'}catch [IO.InvalidDataException]{}
'Passed all 120 priority orders, skipping unavailable and disabled sources, persistence and validation'
