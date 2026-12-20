$ErrorActionPreference='Stop'
. ./LocalAI.ps1
$good='The power hammer just needs a better temper.'
foreach($x in @("> $good  `r`n`r`n`r`n","> $good","$good`nCut off in the middle","$good [end of text]")){
 $a=@(Get-EhkoLines $x '')
 if($a.Count -ne 1 -or $a[0] -cne $good){throw "missing $x"}
}
foreach($x in @('Cut off in the middle','Subscribe for my private account.','Here is a link https://example.org.','Bad title copied exactly.')){
 if(@(Get-EhkoLines $x 'Bad title copied exactly').Count){throw 'bad output accepted'}
}
'Complete, truncated, unsafe and copied title checks passed'


