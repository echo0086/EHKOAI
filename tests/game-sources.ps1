$ErrorActionPreference='Stop'
Add-Type -Path ./GameContext.cs -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll
# Synthetic minimal metadata, using title and mechanics checked against both pages.
$games=@(
 # https://store.steampowered.com/app/2379780/ and https://en.wikipedia.org/wiki/Balatro
 @('Balatro','2379780','poker hands','deck-building game'),
 # https://store.steampowered.com/app/1145360/ and https://en.wikipedia.org/wiki/Hades_(video_game)
 @('Hades','1145360','boons','action role-playing game'),
 # https://store.steampowered.com/app/526870/ and https://en.wikipedia.org/wiki/Satisfactory
 @('Satisfactory','526870','conveyor belts','factory simulation game'),
 # https://store.steampowered.com/app/646570/ and https://en.wikipedia.org/wiki/Slay_the_Spire
 @('Slay the Spire','646570','relics','deck-building game'),
 # https://store.steampowered.com/app/413150/ and https://en.wikipedia.org/wiki/Stardew_Valley
 @('Stardew Valley','413150','crops','farm life simulation video game'),
 # https://store.steampowered.com/app/427520/ and https://en.wikipedia.org/wiki/Factorio
 @('Factorio','427520','transport belts','factory simulation game'),
 # https://store.steampowered.com/app/548430/ and https://en.wikipedia.org/wiki/Deep_Rock_Galactic
 @('Deep Rock Galactic','548430','minerals','cooperative shooter video game'),
 # https://store.steampowered.com/app/620/ and https://en.wikipedia.org/wiki/Portal_2
 @('Portal 2','620','lasers','puzzle-platform game')
)
foreach($game in $games){
 $name,$id,$detail,$genre=$game
 $data=@{steam_appid=[int]$id;type='game';name=$name;short_description='PRIVATE_MARKER'}
 $steam=@{$id=@{success=$true;data=$data}}|ConvertTo-Json -Depth 5
 $wiki=@{type='standard';title=$name;extract="A $genre. PRIVATE_MARKER"}|ConvertTo-Json
 foreach($text in ([GameContext]::SteamSummary($id,$steam)[1]),([GameContext]::Extract($name,$wiki)),([GameContext]::Get($name))){
  if(!$text -or $text -notmatch $detail -or $text -match 'PRIVATE_MARKER'){throw "Wrong detail for $name"}
 }
 if([GameContext]::Extract($name,$wiki.Replace('standard','disambiguation'))){throw 'Ambiguous page accepted'}
 if([GameContext]::Extract($name,$wiki.Replace($genre,'book'))){throw 'Unrelated article accepted'}
 if([GameContext]::SteamSummary('99999',$steam)){throw 'Incorrect app id accepted'}
}
. ./DiscordPhrases.ps1 -Preview | Out-Null
. ./LocalAI.ps1
$pattern=Get-EhkoGamePattern ([GameContext]::Get('Deep Rock Galactic'))
if(!(Test-EhkoGameConflict 'The caves have no swarms.' $pattern) -or !(Test-EhkoGameConflict 'Caves are quiet where no swarms go.' $pattern)){throw 'Denied a verified mechanic'}
if(Test-EhkoGameConflict 'My mining plan has no chance against swarms.' $pattern){throw 'Rejected player joke'}
if('factory' -notmatch (Get-EhkoGamePattern 'factories') -or 'boss' -notmatch (Get-EhkoGamePattern 'bosses')){throw 'Missing singular'}
'Passed eight game profiles, source identity and ambiguity checks'
