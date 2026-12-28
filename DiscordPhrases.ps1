param([string]$AppId, [switch]$Preview, [switch]$CheckFirstUpdate)
$ErrorActionPreference = 'Stop'
$script:specificity=1
$script:spotTopic=''
$script:spotTerms=@{}
$script:spotExcerpt=''
function Set-EhkoExcerpt([string]$headline,[switch]$Twitch){
    $script:spotExcerpt=''
    if($script:specificity -ne 2 -or !$headline -or !$script:avoid){return}
    $headline=($headline -split '(?i)\s+[-\u2013\u2014]\s+(?:YouTube|Twitch)\b')[0].Trim()
    if($headline -match $script:avoid -or $headline -match '(?i)[@#\\/]|\w\.\w|18\s*\+|after dark|hot tub|mature content|nudity|erotic|sexual'){return}
    if(!$script:excerptWords){
        $script:excerptWords=@{}
        $vocab=($termIndex.Keys -join ' ')+' '+($streamGames.Keys -join ' ')+' power hammer forging handmade restoring rusty miniature building giant ancient tiny abandoned castle survival hardcore challenge speedrun speedruns ranked climbing solo queue final boss fight first playthrough world record speedrunning minecraft bladesmithing blacksmithing damascus steel sword swords dragon carving wooden automatic farm underwater base restoration custom mechanical keyboard beginner guide'
        foreach($word in ($vocab.ToLowerInvariant() -split '[^a-z]+')){
            if($word.Length -ge 3 -and $word -notmatch '^(the|and|for|are|you|your|who|our|his|her|how|why|from|can|not|with|this|that|what|into|watch|live|stream|video|youtube|twitch|official|new|make|made|own|join|name|real|chat|today|best|ever|weapon|gun|knife|crash)$'){
                $script:excerptWords[$word]=$true
            }
        }
    }
    # Only consecutive catalog words. Never bridge a handle, punctuation or an unknown name.
    $best=0
    foreach($part in ($headline -split '[^a-zA-Z ]+')){
        $words=$part.Trim() -split ' +'
        for($i=0;$i -lt $words.Count;$i++){
            for($n=1;$n -le 4 -and $i+$n -le $words.Count;$n++){
                $w=$words[$i+$n-1]
                if(!$script:excerptWords[$w]){break}
                $piece=[string]::Join(' ',$words,$i,$n)
                if($piece.Length -gt 36){break}
                if($piece -eq $headline){continue}
                if($n -eq 1 -and !$termIndex.ContainsKey($piece) -and !$streamGames.Contains($piece)){
                    if(!$Twitch -or $piece.Length -lt 5 -or $piece -match '^(about|after|before|other|their|where|which|while|again|doing|going|first|every|still|never|these|there|those|maybe|today|night|trying|something|things|really|getting|playing|watching)$'){continue}
                }
                $score=10*$n
                if($termIndex.ContainsKey($piece)){$score+=3}
                if($score -gt $best){$best=$score;$script:spotExcerpt=$piece}
            }
        }
    }
}
function Sync-EhkoSpecificity {
    $path=Join-Path $env:LOCALAPPDATA 'EHKOAI\specificity.txt'
    $level=1
    if ([IO.File]::Exists($path)) {
        try {
            $value=[IO.File]::ReadAllText($path).Trim()
            if ($value -in '0','1','2') { $level=[int]$value }
        } catch { $level=0 }
    }
    if ($level -eq $script:specificity) {return $false}
    $script:specificity=$level
    $script:spotExcerpt=''
    $script:titleHint=''
    $script:originalHeadline=''
    $script:spotTopic=''
    $script:spotTerms=@{}
    if($aiModuleLoaded){
        Stop-EhkoBatch
        $cache.Clear()
        $cooldowns.Clear()
        $recent.Clear()
        $script:nextRun=[DateTime]::MinValue
    }
    return $true
}
function Resolve-EhkoPool([string]$pool){
    $script:spotTopic=''
    if($pool -in 'hold','wander','panel'){return $pool}
    if($script:specificity -eq 0){
        $script:titleHint=''
        $script:originalHeadline=''
        if($pool -like 'stream-*'){return 'stream'}
        if($pool -like 'video-*'){return 'video'}
        if($pool -eq 'idle'){return 'play'}
    }elseif($script:specificity -eq 2){
        if($pool -match '^(video|stream)-(.+)$'){
            $label=$Matches[2]
            if($videoTopics.ContainsKey($label) -or $streamGames.Contains($label)){
                $script:spotTopic=$label
                if($script:spotTerms.ContainsKey($label)){ $script:spotTopic=$script:spotTerms[$label].term }
            }
        }elseif($pool -eq 'idle'){ $script:spotTopic='Revolution Idle' }
        elseif($pool -in 'docs','tutorial','article' -and $script:readingLabel){
            $script:spotTopic=$script:readingLabel
            if($script:spotTerms.ContainsKey($script:readingLabel)){$script:spotTopic=$script:spotTerms[$script:readingLabel].term}
        }
    }
    if($script:specificity -eq 2 -and $script:spotExcerpt -and $pool -match '^(video|stream)(-|$)'){
        $script:spotTopic=$script:spotExcerpt
    }
    return $pool
}
function Test-StreamEvent($pulse,[long]$last,[long]$prior,[long]$now){
    if(!$pulse -or !$pulse[1] -or !$last){return $false}
    $at=[long]$pulse[0]
    return ($at -gt $last -and $now -ge $at -and $now-$at -lt 450000000 -and $now-$last -ge 200000000 -and $now-$prior -ge 900000000)
}
function Format-EhkoPhrase([string]$line){
    if($script:specificity -eq 2 -and $script:youtubePlaying -and $script:youtubePlaying.Count -ge 5){
        $author=[YouTubeInput]::SafeChannel($script:youtubePlaying[4])
        if($author -and $author -notmatch $avoid){
            $room=128-$line.Length-3
            if($room -ge 5){
                if($author.Length -gt $room){$author=$author.Substring(0,$room-1).TrimEnd()+'…'}
                $prefix="$author | "
                $topic=$script:spotTopic
                if($topic -and $line -notmatch [regex]::Escape($topic) -and ($prefix.Length+$topic.Length+$line.Length+3) -le 128){
                    return "$prefix$topic — $line"
                }
                return "$prefix$line"
            }
        }
    }
    if($script:specificity -ne 2 -or !$script:spotTopic){return $line}
    if($line -match ('\b'+[regex]::Escape($script:spotTopic)+'\b')){return $line}
    $formatted=if($script:spotExcerpt -and $script:spotTopic -eq $script:spotExcerpt){'"'+$script:spotExcerpt+'" - '+$line}else{"$script:spotTopic - $line"}
    if($formatted.Length -gt 128){return $line}
    return $formatted
}
function Get-Pool([string]$processName) {
    switch -Regex ($processName) {
        '^(code|codex|cursor|devenv|notepad\+\+|rider64|idea64)$' { return 'code' }
        '^revolution[ _-]?idle$' { return 'idle' }
        '^(chrome|msedge|firefox|brave|opera|vivaldi|arc|zen|waterfox|librewolf|thorium|chromium|browser|duckduckgo|floorp|whale)$' { return 'wander' }
        '^(notepad|winword|excel|powerpnt|blender|photoshop|illustrator|krita|figma|unity|godot|obs64|resolve|fl64)$' { return 'make' }
        '^(robloxplayerbeta|minecraft|cs2|eldenring|terraria|stardew valley|fortniteclient-win64-shipping|rocketleague|balatro|overwatch|valorant-win64-shipping|gta5)$' { return 'play' }
        '^(spotify|musicbee|itunes|applemusic|foobar2000|tidal|vlc)$' { return 'rhythm' }
        '^(discord(ptb|canary)?|slack|telegram|whatsapp|signal|teams|ms-teams|zoom)$' { return 'social' }
        default { return 'other' }
    }
}
# Only these fixed labels can appear in Discord. Never insert a page title.
$videoTopics = @{}
$videoTopics['gaming'] = @'
minecraft
terraria
elden ring
revolution idle
fortnite
gameplay
gaming
speedrun
speedrunning
roblox
stardew valley
playthrough
lets play
let s play
walkthrough
boss fight
final boss
respawn
modpack
esports
valorant
overwatch
cs2
counter strike
apex legends
call of duty
warzone
league of legends
dota
rocket league
helldivers
balatro
factorio
satisfactory
skyrim
gta
grand theft auto
pokemon
zelda
mario kart
super mario
smash bros
baldur s gate
dark souls
bloodborne
diablo
world of warcraft
runescape
fallout
red dead redemption
starfield
cyberpunk 2077
halo infinite
destiny 2
animal crossing
clash royale
rainbow six
palworld
warframe
among us
hades 2
hollow knight
silksong
monster hunter
resident evil
final fantasy
ranked gameplay
ranked matches
loot drops
raid boss
battle royale
console games
video games
pc games
indie games
rpg
mmorpg
roguelike
game walkthrough
moba
game review
game mods
game guide
game trailer
game mechanics
game update
patch notes
new game plus
no hit run
speedrunner
pvp
pve
hardcore survival
creative mode
survival mode
steam deck
ps5
xbox games
nintendo switch
twitch clips
'@ -split '\r?\n'
$videoTopics['blacksmithing'] = @'
blacksmith
blacksmithing
black smith
black smithing
bladesmith
bladesmithing
blade smith
blade smithing
knifesmith
swordsmith
swordsmithing
smithy
farrier
farriery
forging
hand forged
hand forging
forge welding
forge weld
forge welded
forge a knife
forge a sword
forge an axe
forge a blade
forge tongs
knife forging
blade forging
sword forging
damascus steel
damascus knife
damascus billet
pattern welding
pattern welded
canister damascus
twist damascus
feather damascus
ladder damascus
san mai
go mai
wrought iron
power hammer
trip hammer
treadle hammer
cross peen
straight peen
rounding hammer
forging hammer
forging press
hydraulic forging
coal forge
gas forge
propane forge
charcoal forge
coke forge
forge burner
forge build
forge scale
forge fire
iron smelting
anvil
anvil stand
anvil horn
anvil face
hardy hole
pritchel hole
hardy tools
hot cut hardy
swage block
fullering
hot punching
drifting an eye
scroll jig
twisting wrench
wolf jaw tongs
v bit tongs
bolt tongs
blacksmith tools
forged in fire
forged iron
forged steel
forged knife
forged axe
forged hammer
forged hook
hammer and anvil
forged blade
knife making
knifemaking
knife maker
knife bevels
blade grinding
blade steel
quench oil
quenching steel
tempering steel
heat treating steel
hamon
tamahagane
wootz
crucible steel
'@ -split '\r?\n'
$videoTopics['woodworking'] = @'
woodwork
woodworking
woodworker
woodshop
woodturning
wood turning
woodcarving
wood carving
carpentry
joinery
dovetails
dovetail joint
tenon
mortise
mortice
half lap
box joint
finger joint
wood joints
cabinetmaking
cabinet making
furniture making
table saw
tracksaw
track saw
band saw
bandsaw
router table
wood router
hand plane
block plane
bench plane
smoothing plane
spokeshave
wood chisel
hand saw
panel saw
jigsaw cuts
scroll saw
miter saw
mitre saw
jointer
thickness planer
wood planer
wood lathe
lathe turning
bowl turning
pen turning
wood glue
wood finish
wood stain
wood veneer
plywood
hardwood
lumber mill
sawmill
live edge
end grain
edge grain
grain direction
wood grain
butcher block
cutting board
river table
epoxy table
coffee table build
wooden table
workbench build
wooden box
wooden chair
walnut slab
oak slab
wood scraps
scrap wood
pallet wood
wood projects
wood craft
wood tools
woodworking tools
dado
rabbet
resaw
kerf
biscuit joiner
pocket holes
dowel jig
crosscut sled
rip fence
router bits
shop jigs
clamping jig
wood sanding
wood polish
wood oil
wood inlay
marquetry
whittling
wood sculpture
wood milling
wooden toys
'@ -split '\r?\n'
$videoTopics['metalworking'] = @'
metalworking
metal work
metal fabrication
machining
machinist
welding
welder
metal casting
metal lathe
sheet metal
foundry
cnc machining
cnc mill
milling machine
manual mill
bridgeport mill
lathe work
engine lathe
mini lathe
turning steel
metal turning
lathe tool
lathe chuck
tailstock
boring bar
thread cutting
knurling
parting tool
cutting fluid
end mill
face mill
carbide inserts
tool steel
precision grinding
surface grinder
angle grinder
drill press
reaming
tapping threads
machine shop
toolmaking
metal shaping
metal spinning
press brake
sheet bending
english wheel
bead roller
tig
mig welding
stick welding
arc welding
flux core
plasma cutter
plasma cutting
oxy acetylene
brazing
weld bead
aluminum welding
stainless welding
spot welding
aluminium casting
aluminum casting
sand casting
lost wax casting
lost foam casting
bronze casting
brass casting
molten aluminum
molten metal
casting mold
metal melting
metal polishing
metal grinding
metal cutting
metal bending
metal forming
steel fabrication
aluminum fabrication
steel tubing
metalwork
metal art
metal sculpture
metal shop
metal tools
metal project
metalworking tools
scrap metal
aluminium machining
wire edm
electroplating
anodizing
powder coating
laser cutting steel
cnc lathe
metal stamping
metal drilling
metal engraving
metal recycling
aluminum milling
metal etching
'@ -split '\r?\n'
$videoTopics['3D printing'] = @'
3d print
3d printer
3d printing
3d printed
3dprinting
3dprinter
resin printer
resin printing
resin print
filament printing
filament printer
filament dryer
pla filament
petg
tpu filament
abs filament
carbon filament
filament spool
multicolor printing
multi material printing
print in place
print bed
bed leveling
bed levelling
bed adhesion
bed mesh
heated bed
first layer
layer shift
layer height
layer lines
infill
gyroid infill
tree supports
print supports
print orientation
nozzle clog
nozzle size
nozzle swap
hotend
hot end
extruder
extrusion multiplier
retraction settings
pressure advance
input shaping
flow calibration
stringing test
temperature tower
benchy
calibration cube
print farm
print speed
print quality
printer mods
printer enclosure
build plate
pei plate
bambu lab
bambulab
bambu a1
bambu p1s
bambu x1c
prusa
prusaslicer
orcaslicer
orca slicer
cura slicer
ultimaker
creality
ender 3
ender 5
voron
anycubic
elegoo mars
elegoo saturn
klipper
octoprint
thingiverse
printables
makerworld
stl files
stl model
3mf
fdm
sla printing
msla
additive manufacturing
rapid prototyping
resin curing
resin vat
resin supports
printer calibration
slicer settings
filament types
print failure
flexible filament
filament recycling
filament sensor
printer upgrades
'@ -split '\r?\n'
$videoTopics['leathercraft'] = @'
leathercraft
leatherworking
leather work
leatherwork
leather crafting
leather tooling
leather carving
leather stamping
leather dye
leather finishing
leather cutting
leather stitching
leather sewing
leather skiving
skiving knife
pricking iron
stitching pony
saddle stitch
burnishing edges
edge beveler
edge paint
veg tan
vegetable tanned
chrome tanned
full grain leather
top grain leather
cowhide
saddlery
saddle making
wet forming leather
leather burnishing
leather patterns
leather goods
leather artisan
leather projects
leather maker
leather shop
leather workshop
leather tools
leather care
leather repair
leather restoration
leather embossing
leather tanning
leather conditioner
leather scraps
leather punches
leather awl
leather rivets
leather lace
leather hardware
leather glue
leather splitter
leather edge
leather thickness
leather hide
leather sewing machine
leather templates
leather molding
leather design
leather goods making
leather bag
hand stitched leather bag
handmade leather bag
custom leather bag
tooled leather bag
leather belt
hand stitched leather belt
handmade leather belt
custom leather belt
tooled leather belt
leather pouch
hand stitched leather pouch
handmade leather pouch
custom leather pouch
tooled leather pouch
leather satchel
hand stitched leather satchel
handmade leather satchel
custom leather satchel
tooled leather satchel
leather holster
hand stitched leather holster
handmade leather holster
custom leather holster
tooled leather holster
leather sheath
hand stitched leather sheath
handmade leather sheath
custom leather sheath
tooled leather sheath
leather journal
hand stitched leather journal
handmade leather journal
custom leather journal
tooled leather journal
leather watch strap
leather strap
leather camera strap
handmade leather
'@ -split '\r?\n'
$videoTopics['pottery'] = @'
pottery
ceramics
ceramic art
potter
potters wheel
potter s wheel
pottery wheel
wheel throwing
throwing clay
clay throwing
handbuilding
hand building pottery
slab building
coil pottery
pinch pot
clay sculpture
ceramic sculpture
stoneware
earthenware
porcelain clay
clay body
ceramic glaze
glazing pottery
glaze firing
glaze recipe
kiln
kiln firing
bisque firing
raku
sgraffito
underglaze
slip casting
slip trailing
clay wedging
wedging clay
centering clay
trimming pottery
throwing a bowl
throwing a mug
throwing a vase
clay carving
clay recycling
pottery studio
pottery class
pottery tools
pottery glazing
pottery making
pottery lesson
pottery techniques
pottery fails
clay slab
clay pot
ceramic workshop
ceramic design
ceramic painting
clay art
ceramicist
pottery process
clay modeling
clay modelling
ceramic mug
handmade ceramic mug
glazed ceramic mug
clay mug
wheel thrown mug
ceramic bowl
handmade ceramic bowl
glazed ceramic bowl
clay bowl
wheel thrown bowl
ceramic cup
handmade ceramic cup
glazed ceramic cup
clay cup
wheel thrown cup
ceramic plate
handmade ceramic plate
glazed ceramic plate
clay plate
wheel thrown plate
ceramic vase
handmade ceramic vase
glazed ceramic vase
clay vase
wheel thrown vase
ceramic pitcher
handmade ceramic pitcher
glazed ceramic pitcher
clay pitcher
wheel thrown pitcher
ceramic planter
handmade ceramic planter
glazed ceramic planter
clay planter
wheel thrown planter
ceramic teapot
handmade ceramic teapot
glazed ceramic teapot
clay teapot
wheel thrown teapot
'@ -split '\r?\n'
$videoTopics['car repair'] = @'
car repair
auto repair
mechanic
engine rebuild
transmission repair
brake replacement
restoring a car
car maintenance
oil change
brake pads
brake rotors
caliper replacement
brake fluid
bleeding brakes
check engine
obd2
obd ii
engine codes
misfire
head gasket
timing belt
timing chain
spark plugs
alternator replacement
starter replacement
car battery
clutch replacement
coolant leak
radiator replacement
engine swap
engine teardown
transmission rebuild
transmission fluid
wheel bearing
ball joint
tie rod
control arm
cv axle
car suspension
strut replacement
shock replacement
power steering
exhaust leak
fuel pump
fuel injector
car diagnostics
car restoration
automotive repair
auto body repair
paintless dent
dent repair
rust repair
car detailing
engine repair
car troubleshooting
car wont start
car won t start
car fix
fixing a car
automotive diagnostics
replacing a starter
how to replace a starter
changing a starter
how to change a starter
installing a starter
replacing an alternator
how to replace an alternator
changing an alternator
how to change an alternator
installing an alternator
replacing a radiator
how to replace a radiator
changing a radiator
how to change a radiator
installing a radiator
replacing a head gasket
how to replace a head gasket
changing a head gasket
how to change a head gasket
installing a head gasket
replacing brake pads
how to replace brake pads
changing brake pads
how to change brake pads
installing brake pads
replacing a fuel pump
how to replace a fuel pump
changing a fuel pump
how to change a fuel pump
installing a fuel pump
replacing spark plugs
how to replace spark plugs
changing spark plugs
how to change spark plugs
installing spark plugs
replacing a clutch
how to replace a clutch
changing a clutch
how to change a clutch
installing a clutch
'@ -split '\r?\n'
$videoTopics['electronics'] = @'
electronics
arduino
raspberry pi
soldering
microcontroller
circuit board
pcb
resistor
capacitor
transistor
diode
mosfet
op amp
oscilloscope
multimeter
breadboard
schematic
esp32
esp8266
stm32
rp2040
raspberry pi pico
fpga
logic analyzer
integrated circuit
solder paste
solder mask
desoldering
reflow soldering
pcb design
kicad
electronic components
electrical circuit
analog circuit
digital circuit
logic gates
voltage regulator
voltage divider
buck converter
boost converter
dc converter
power supply circuit
rectifier
led circuit
amplifier circuit
audio amplifier
signal generator
555 timer
ohms law
ohm s law
potentiometer
electromagnet
embedded electronics
uart
i2c
electronics repair
electronics project
electronics lab
printed circuit
semiconductor
arduino project
esp32 project
raspberry pi project
microcontroller project
pcb project
arduino tutorial
esp32 tutorial
raspberry pi tutorial
microcontroller tutorial
pcb tutorial
arduino programming
esp32 programming
raspberry pi programming
microcontroller programming
pcb programming
arduino guide
esp32 guide
raspberry pi guide
microcontroller guide
pcb guide
arduino setup
esp32 setup
raspberry pi setup
microcontroller setup
pcb setup
arduino basics
esp32 basics
raspberry pi basics
microcontroller basics
pcb basics
arduino design
esp32 design
raspberry pi design
microcontroller design
arduino prototyping
esp32 prototyping
raspberry pi prototyping
microcontroller prototyping
pcb prototyping
arduino for beginners
'@ -split '\r?\n'
$videoTopics['PC building'] = @'
pc build
pc building
build a pc
building a pc
building my pc
build my pc
gaming pc
custom pc
desktop build
gaming rig
pc assembly
computer build
build a computer
pc upgrade
pc parts
pc case
pc cooling
pc airflow
pc setup
cable management
water cooling
liquid cooling
custom loop
aio cooler
cpu cooler
thermal paste
thermal pad
motherboard
power supply unit
atx case
mini itx
micro atx
sff pc
small form factor pc
case fans
installing ram
ram upgrade
gpu upgrade
cpu upgrade
installing gpu
installing cpu
pcpartpicker
pc builder
pc components
pc hardware
pc benchmark
budget pc
workstation build
pc modding
custom cables
dual channel ram
bios update
pc troubleshooting
pc specs
pc builds
building a gaming computer
gaming desktop
sleeper pc
pc tower
pc rebuild
gaming pc build
custom pc build
mini itx pc build
budget pc build
desktop pc build
gaming pc parts
custom pc parts
mini itx pc parts
budget pc parts
desktop pc parts
gaming pc assembly
custom pc assembly
mini itx pc assembly
budget pc assembly
desktop pc assembly
gaming pc upgrades
custom pc upgrades
mini itx pc upgrades
budget pc upgrades
desktop pc upgrades
gaming pc setup
custom pc setup
mini itx pc setup
budget pc setup
desktop pc setup
gaming pc cooling
custom pc cooling
mini itx pc cooling
budget pc cooling
desktop pc cooling
gaming pc airflow
custom pc airflow
mini itx pc airflow
budget pc airflow
desktop pc airflow
gaming pc cases
custom pc cases
mini itx pc cases
budget pc cases
desktop pc cases
'@ -split '\r?\n'
$videoTopics['programming'] = @'
programming
coding
javascript
typescript
powershell
python tutorial
web development
software development
programmer
software engineer
python programming
python code
java tutorial
rust programming
react js
node js
html
css
sql
database design
debugging
refactoring
git tutorial
github actions
docker tutorial
kubernetes tutorial
algorithms
data structures
leetcode
api design
rest api
web developer
frontend
backend
full stack
object oriented
unit testing
linux shell
bash scripting
game development
visual studio
vscode
code review
writing code
coding challenge
app development
android development
ios development
web app
next js
django
flask tutorial
vue js
golang
source code
regex
regular expressions
computer science
compiler design
functional programming
rust tutorial
javascript tutorial
typescript tutorial
ruby tutorial
golang tutorial
sql tutorial
react tutorial
kotlin tutorial
php tutorial
python course
rust course
java course
javascript course
typescript course
ruby course
golang course
sql course
react course
kotlin course
php course
python for beginners
rust for beginners
java for beginners
javascript for beginners
typescript for beginners
ruby for beginners
golang for beginners
sql for beginners
react for beginners
kotlin for beginners
php for beginners
java programming
javascript programming
typescript programming
ruby programming
golang programming
sql programming
react programming
kotlin programming
php programming
'@ -split '\r?\n'
$videoTopics['artificial intelligence'] = @'
artificial intelligence
machine learning
neural network
large language model
generative ai
chatgpt
openai
llm
deep learning
reinforcement learning
stable diffusion
midjourney
comfyui
language models
prompt engineering
ai agent
ai agents
ai model
ai tools
ai tutorial
ai video
ai art
ai image
ai generated
ai music
ai coding
ai news
ai automation
ai assistant
computer vision
deep neural
transformer model
training data
model training
fine tuning
generative models
diffusion models
natural language processing
claude code
anthropic
google gemini
gpt 4
gpt 5
gpt 6
deepseek
hugging face
pytorch
tensorflow
ollama
llama model
local ai
rag pipeline
vector database
embedding model
ai chatbot
backpropagation
autonomous agents
model inference
ai animation
multimodal ai
ai course
machine learning course
deep learning course
generative ai course
llm course
machine learning tutorial
deep learning tutorial
generative ai tutorial
llm tutorial
ai explained
machine learning explained
deep learning explained
generative ai explained
llm explained
machine learning news
deep learning news
generative ai news
llm news
machine learning tools
deep learning tools
generative ai tools
llm tools
ai models
machine learning models
deep learning models
generative ai models
llm models
ai applications
machine learning applications
deep learning applications
generative ai applications
llm applications
ai training
machine learning training
deep learning training
generative ai training
llm training
ai projects
machine learning projects
deep learning projects
'@ -split '\r?\n'
$videoTopics['baking'] = @'
baking
sourdough
bread making
cake decorating
pastry
baker
bakery
bake a cake
homemade bread
bread dough
sourdough starter
bread flour
bread recipe
baking bread
yeast dough
proofing dough
kneading
dough rise
buttercream
frosting
icing cake
layer cake
chocolate cake
cheesecake
cupcakes
brownies
cookies
cinnamon rolls
muffins
croissants
baguette
brioche
focaccia
banana bread
pie crust
puff pastry
shortbread
macarons
meringue
ganache
royal icing
fondant
laminated dough
pastry chef
chocolate chip cookies
baking tips
cake recipe
cookie recipe
bread baking
loaf pan
oven spring
artisan bread
bake with me
no knead
bread scoring
bundt cake
sponge cake
fruit tart
cake design
flaky pastry
brownie recipe
muffin recipe
cupcake recipe
donut recipe
biscuit recipe
croissant recipe
cheesecake recipe
sourdough recipe
cake baking
cookie baking
brownie baking
muffin baking
cupcake baking
donut baking
biscuit baking
croissant baking
cheesecake baking
sourdough baking
bread decorating
cookie decorating
brownie decorating
muffin decorating
cupcake decorating
donut decorating
biscuit decorating
croissant decorating
cheesecake decorating
sourdough decorating
cake from scratch
bread from scratch
cookie from scratch
brownie from scratch
muffin from scratch
cupcake from scratch
donut from scratch
biscuit from scratch
croissant from scratch
cheesecake from scratch
sourdough from scratch
cake recipe for beginners
'@ -split '\r?\n'
$videoTopics['cooking'] = @'
cooking
recipe
grilling
barbecue
bbq
meal prep
chef
kitchen hacks
food prep
dinner ideas
breakfast ideas
lunch ideas
how to cook
street food
comfort food
home cooking
cook with me
one pot
cast iron skillet
air fryer
slow cooker
instant pot
stir fry
smoked brisket
steak
pasta
pizza
burger
ramen
tacos
curry
sushi
risotto
dumplings
fried rice
homemade sauce
chicken wings
mashed potatoes
grilled chicken
seafood
meatballs
soup recipe
vegetarian meals
vegan meals
knife skills
food challenge
restaurant style
cookbook
dinner party
food hacks
marinade
smoker grill
sous vide
roast chicken
cooking tips
chopping onions
grilled cheese
noodles
meal ideas
food science
chicken recipe
pork recipe
beef recipe
pasta recipe
salmon recipe
shrimp recipe
vegetable recipe
steak recipe
potato recipe
rice recipe
seafood recipe
chicken dinner
pork dinner
beef dinner
pasta dinner
salmon dinner
shrimp dinner
vegetable dinner
steak dinner
potato dinner
rice dinner
seafood dinner
chicken stir fry
pork stir fry
beef stir fry
pasta stir fry
salmon stir fry
shrimp stir fry
vegetable stir fry
steak stir fry
potato stir fry
rice stir fry
seafood stir fry
chicken curry
pork curry
beef curry
pasta curry
salmon curry
shrimp curry
vegetable curry
'@ -split '\r?\n'
$videoTopics['gardening'] = @'
gardening
vegetable garden
growing tomatoes
composting
hydroponics
gardener
raised beds
raised garden
seed starting
seedlings
seed saving
planting seeds
houseplants
potting soil
potting mix
plant care
pruning
plant propagation
repotting
grow lights
greenhouse
permaculture
mulching
compost pile
organic garden
container garden
backyard garden
flower garden
herb garden
indoor garden
irrigation system
drip irrigation
garden tour
garden tips
soil health
soil mix
fertilizer
orchard
fruit trees
vegetable patch
companion planting
weeding
plant cuttings
lawn care
landscaping
flower beds
regenerative gardening
no dig garden
zone gardening
garden harvest
edible garden
seed germination
pest control garden
pollinator garden
vegetable seeds
growing food
homegrown
gardening tools
garden design
plant nursery
how to grow tomatoes
planting tomatoes
harvesting tomatoes
pruning tomatoes
growing peppers
how to grow peppers
planting peppers
harvesting peppers
pruning peppers
growing roses
how to grow roses
planting roses
harvesting roses
pruning roses
growing cucumbers
how to grow cucumbers
planting cucumbers
harvesting cucumbers
pruning cucumbers
growing squash
how to grow squash
planting squash
harvesting squash
pruning squash
growing grapes
how to grow grapes
planting grapes
harvesting grapes
pruning grapes
growing strawberries
how to grow strawberries
planting strawberries
harvesting strawberries
pruning strawberries
growing blueberries
how to grow blueberries
planting blueberries
harvesting blueberries
pruning blueberries
growing fruit trees
'@ -split '\r?\n'
$videoTopics['camping'] = @'
camping
backpacking
bushcraft
campsite
campfire
campground
tent setup
tent review
hammock camping
car camping
wild camping
dispersed camping
solo camping
truck camping
van camping
hot tent
overnight hike
backcountry
hiking gear
thru hiking
ultralight backpacking
trail hiking
camp gear
camp stove
camp cooking
camp setup
camp kitchen
tarp shelter
wilderness shelter
survival shelter
forest shelter
off grid cabin
sleeping bag
sleeping pad
bivy
backpacking gear
backpacking trip
camping trip
wilderness survival
glamping
overlanding
campervan
camper trailer
rv camping
trail gear
camp life
outdoor adventure
tent camping
hammock shelter
camp in the woods
leave no trace
fire starting
building a shelter
wilderness camping
hiking trail
campout
trekking poles
trail meals
camping equipment
overnight adventure
winter camping
summer camping
rainy camping
snow camping
stealth camping
backcountry camping
ultralight camping
desert camping
winter camping trip
summer camping trip
rainy camping trip
solo camping trip
snow camping trip
wild camping trip
stealth camping trip
truck camping trip
backcountry camping trip
ultralight camping trip
desert camping trip
winter camping gear
summer camping gear
rainy camping gear
solo camping gear
snow camping gear
wild camping gear
stealth camping gear
truck camping gear
backcountry camping gear
ultralight camping gear
desert camping gear
winter camp setup
summer camp setup
rainy camp setup
solo camp setup
snow camp setup
wild camp setup
stealth camp setup
truck camp setup
backcountry camp setup
ultralight camp setup
'@ -split '\r?\n'
$videoTopics['fishing'] = @'
fishing
fly tying
bass angling
angler
angling
fish finder
fishfinder
catch and release
catch and cook
catching fish
baitcaster
baitcasting
spinning reel
fly rod
fishing rod
tackle box
live bait
soft plastics
topwater
crankbait
spinnerbait
jerkbait
swimbait
chatterbait
fly casting
fly fishing
ice fishing
kayak fishing
bass fishing
trout fishing
deep sea fishing
surf fishing
bank fishing
shore fishing
carp fishing
catfishing
fishing lure
fishing knot
fishing line
fishing tips
bass tournament
fishing challenge
fishing trip
fishing gear
lure making
trolling motor
fish on
monster fish
big catch
fly reel
fishing reel
tackle review
hook set
bait and tackle
drop shot rig
texas rig
largemouth bass
smallmouth bass
rod and reel
fish caught
salmon fishing
pike fishing
walleye fishing
channel catfish
crappie fishing
bass fishing tips
trout fishing tips
salmon fishing tips
pike fishing tips
carp fishing tips
walleye fishing tips
catfish fishing tips
crappie fishing tips
fly fishing tips
ice fishing tips
kayak fishing tips
shore fishing tips
bass fishing gear
trout fishing gear
salmon fishing gear
pike fishing gear
carp fishing gear
walleye fishing gear
catfish fishing gear
crappie fishing gear
fly fishing gear
ice fishing gear
kayak fishing gear
shore fishing gear
bass fishing techniques
trout fishing techniques
salmon fishing techniques
pike fishing techniques
carp fishing techniques
walleye fishing techniques
catfish fishing techniques
crappie fishing techniques
fly fishing techniques
ice fishing techniques
kayak fishing techniques
'@ -split '\r?\n'
$videoTopics['photography'] = @'
photography
portrait lighting
photo editing
lightroom
photographer
photoshoot
photo shoot
street photography
landscape photography
portrait photography
wedding photography
wildlife photography
macro photography
astrophotography
photo composition
shutter speed
aperture
depth of field
focal length
exposure triangle
bokeh
camera settings
camera lens
lens review
mirrorless
dslr
prime lens
telephoto
wide angle
long exposure
photo walk
film camera
film photography
35mm film
darkroom
photo retouching
photoshop tutorial
camera gear
studio lighting
flash photography
raw photos
color grading photos
luminar
capture one
camera review
canon eos
nikon z
sony alpha
fujifilm x
leica camera
photo tips
photography tips
photo challenge
photojournalism
photo prints
camera bag
product photos
lighting setup
image editing
posing tips
travel photography
night photography
sports photography
product photography
food photography
street photography tips
wildlife photography tips
portrait photography tips
landscape photography tips
macro photography tips
wedding photography tips
travel photography tips
night photography tips
sports photography tips
film photography tips
product photography tips
food photography tips
street photography tutorial
wildlife photography tutorial
portrait photography tutorial
landscape photography tutorial
macro photography tutorial
wedding photography tutorial
travel photography tutorial
night photography tutorial
sports photography tutorial
film photography tutorial
product photography tutorial
food photography tutorial
street photography gear
wildlife photography gear
portrait photography gear
landscape photography gear
macro photography gear
wedding photography gear
travel photography gear
night photography gear
sports photography gear
film photography gear
product photography gear
'@ -split '\r?\n'
$videoTopics['painting'] = @'
watercolor
watercolour
oil painting
acrylic painting
miniature painting
painting tutorial
paint along
paint with me
canvas painting
brushwork
palette knife
paint mixing
color mixing
gouache
wet on wet
landscape painting
portrait painting
plein air
oil paint
acrylic paint
watercolor painting
paint pouring
abstract painting
digital painting
art tutorial
bob ross
happy little trees
paintbrush
paint palette
painting techniques
speed painting
speedpaint
underpainting
glazing technique
impasto
acrylic pouring
fluid art
brush strokes
painting process
painting miniatures
warhammer painting
model painting
art supplies
artist studio
painting timelapse
painting demo
paint by numbers
airbrushing
art challenge
mural painting
still life painting
oil on canvas
color theory
acrylic landscape
painting clouds
painting trees
painting portraits
paint flowers
painterly
art journal
acrylic painting tutorial
oil painting tutorial
watercolor painting tutorial
gouache painting tutorial
watercolour painting tutorial
oil landscape
watercolor landscape
gouache landscape
watercolour landscape
acrylic portrait
oil portrait
watercolor portrait
gouache portrait
watercolour portrait
acrylic painting tips
oil painting tips
watercolor painting tips
gouache painting tips
watercolour painting tips
acrylic painting for beginners
oil painting for beginners
watercolor painting for beginners
gouache painting for beginners
watercolour painting for beginners
acrylic painting demo
oil painting demo
watercolor painting demo
gouache painting demo
watercolour painting demo
acrylic painting techniques
oil painting techniques
watercolor painting techniques
gouache painting techniques
watercolour painting techniques
acrylic painting lesson
oil painting lesson
watercolor painting lesson
gouache painting lesson
watercolour painting lesson
acrylic floral painting
'@ -split '\r?\n'
$videoTopics['music production'] = @'
music production
beat making
fl studio
ableton
mixing vocals
beatmaking
beatmaker
music producer
producer tips
producing music
make a beat
making a beat
daw
logic pro
pro tools
cubase
reaper daw
garageband
studio one
midi controller
midi keyboard
vst
sample pack
sound design
synthesizer
synth patch
vocal chain
vocal mixing
mastering audio
audio mixing
audio production
home studio
recording studio
drum programming
drum machine
drum kit samples
sidechain
equalizer settings
audio compression
autotune
auto tune
recording vocals
mixing tips
mastering tips
music software
track breakdown
beat breakdown
lofi beat
trap beat
hip hop beat
bassline
sampling music
serum synth
audio interface
studio monitors
song production
remaking a beat
producing a song
music mixing
music mastering
fl studio tutorial
ableton live tutorial
logic pro tutorial
pro tools tutorial
garageband tutorial
fl studio tips
ableton live tips
logic pro tips
pro tools tips
garageband tips
fl studio plugins
ableton live plugins
logic pro plugins
pro tools plugins
garageband plugins
fl studio mixing
ableton live mixing
logic pro mixing
pro tools mixing
garageband mixing
fl studio workflow
ableton live workflow
logic pro workflow
pro tools workflow
garageband workflow
fl studio mastering
ableton live mastering
logic pro mastering
pro tools mastering
garageband mastering
fl studio beat making
ableton live beat making
logic pro beat making
pro tools beat making
garageband beat making
fl studio shortcuts
ableton live shortcuts
logic pro shortcuts
pro tools shortcuts
garageband shortcuts
'@ -split '\r?\n'
$videoTopics['astronomy'] = @'
astronomy
astrophysics
black hole
solar system
space telescope
astronomer
cosmology
universe
galaxy
galaxies
milky way
supernova
neutron star
white dwarf
exoplanet
quasar
pulsar
nebula
dark matter
dark energy
big bang
cosmic microwave background
event horizon
gravity waves
gravitational waves
light years
star formation
planetary science
planet earth
planet mars
saturn rings
jupiter moons
lunar eclipse
solar eclipse
meteor shower
asteroid
comet
night sky
stargazing
hubble
james webb
jwst
telescope
nasa
deep space
outer space
space exploration
cosmos
constellations
star cluster
red giant
alien planet
celestial
planetarium
space station
moon landing
moon phases
solar flare
solar wind
interstellar space
observing mars
mars rover
the moons of mars
photographing mars
exploring mars
mission to mars
journey to mars
surface of mars
facts about mars
observing jupiter
great red spot
the moons of jupiter
photographing jupiter
exploring jupiter
mission to jupiter
journey to jupiter
surface of jupiter
facts about jupiter
observing saturn
rings of saturn
the moons of saturn
photographing saturn
exploring saturn
mission to saturn
journey to saturn
surface of saturn
facts about saturn
observing uranus
ice giants
the moons of uranus
photographing uranus
exploring uranus
mission to uranus
journey to uranus
surface of uranus
facts about uranus
observing neptune
oort cloud
the moons of neptune
photographing neptune
'@ -split '\r?\n'
$videoTopics['history'] = @'
history
ancient rome
ancient egypt
medieval europe
archaeology
historical
historian
ancient greece
roman empire
roman republic
middle ages
medieval times
ancient civilization
ancient civilizations
archaeological
bronze age
iron age
stone age
ice age
world war
ww1
ww2
wwi
wwii
cold war
civil war
american revolution
french revolution
industrial revolution
renaissance
byzantine
ottoman empire
british empire
mongol empire
vikings
pharaohs
napoleon
cleopatra
julius caesar
alexander the great
ancient china
ancient japan
samurai era
feudal japan
tudor
ancient ruins
buried treasure
lost civilization
archaeologist
ancient world
historic events
documentary history
ancient technology
battle of
fall of rome
medieval knights
medieval castles
ancient artifacts
empire documentary
prehistory
medieval rome
history of rome
rise of rome
medieval egypt
history of egypt
rise of egypt
fall of egypt
medieval greece
history of greece
rise of greece
fall of greece
ancient persia
medieval persia
history of persia
rise of persia
fall of persia
medieval china
history of china
rise of china
fall of china
medieval japan
history of japan
rise of japan
fall of japan
ancient india
medieval india
history of india
rise of india
fall of india
ancient england
medieval england
history of england
rise of england
fall of england
ancient france
medieval france
history of france
rise of france
fall of france
ancient spain
'@ -split '\r?\n'
$videoTopics['restoration'] = @'
restoration
restoring
rust removal
rusty tools
restored
refurbishment
refurbishing
antique repair
antique tools
old tools
rusty knife
rusty axe
rusty hammer
rusty vise
rusted tools
removing rust
remove rust
derusting
evapo rust
sandblasting
media blasting
dry ice blasting
laser cleaning
electrolysis rust
polishing metal
brass polishing
antique rescue
furniture refinishing
refinishing wood
repairing antiques
vintage repair
old machine
vintage tools
vintage machinery
antique clock
antique furniture
abandoned machines
antique machinery
old rusty
fully restored
tool refurbishment
restoration project
paint stripping
paint removal
patina removal
salvage repair
repurposing antiques
tool rescue
antique vise
restorer
restoring antiques
restoring tools
restoration process
restoration timelapse
repair and restore
restore a rusty
restore an old
fixing old
restoration video
rusty restoration
antique tool restoration
vintage tool restoration
rusty tool restoration
abandoned tool restoration
old tool restoration
antique clock restoration
vintage clock restoration
rusty clock restoration
abandoned clock restoration
old clock restoration
antique radio restoration
vintage radio restoration
rusty radio restoration
abandoned radio restoration
old radio restoration
antique watch restoration
vintage watch restoration
rusty watch restoration
abandoned watch restoration
old watch restoration
antique knife restoration
vintage knife restoration
rusty knife restoration
abandoned knife restoration
old knife restoration
antique axe restoration
vintage axe restoration
rusty axe restoration
abandoned axe restoration
old axe restoration
antique hammer restoration
vintage hammer restoration
rusty hammer restoration
abandoned hammer restoration
old hammer restoration
antique bike restoration
vintage bike restoration
rusty bike restoration
abandoned bike restoration
old bike restoration
'@ -split '\r?\n'
$videoTopics['engineering'] = @'
engineering
mechanical design
hydraulics
turbine
gearbox
engineer
mechanical advantage
fluid dynamics
thermodynamics
fluid mechanics
robotics
mechatronics
finite element
structural analysis
aerodynamics
mechanism
gear ratio
planetary gear
gear train
stress analysis
load bearing
material science
cad design
solidworks
fusion 360
autocad
control systems
prototype
prototyping
hydraulic press
hydraulic system
pneumatics
electric motor
steam engine
combustion engine
jet engine
wind turbine
bridge design
bridge failure
structural failure
engineering marvel
design process
machine design
mechanical systems
torque converter
mechanical linkage
mechanical computer
industrial design
compressor design
thermal management
heat exchanger
robot arm
robot design
mechanical principles
efficiency explained
how engines work
how machines work
mechanical model
mechanical power
complex machines
mechanical engineering
civil engineering
electrical engineering
aerospace engineering
structural engineering
automotive engineering
industrial engineering
biomedical engineering
chemical engineering
marine engineering
mechanical engineering explained
civil engineering explained
electrical engineering explained
aerospace engineering explained
structural engineering explained
automotive engineering explained
industrial engineering explained
biomedical engineering explained
chemical engineering explained
marine engineering explained
mechanical engineering projects
civil engineering projects
electrical engineering projects
aerospace engineering projects
structural engineering projects
automotive engineering projects
industrial engineering projects
biomedical engineering projects
chemical engineering projects
marine engineering projects
mechanical engineering design
civil engineering design
electrical engineering design
aerospace engineering design
structural engineering design
automotive engineering design
industrial engineering design
biomedical engineering design
chemical engineering design
marine engineering design
'@ -split '\r?\n'
$videoTopics['construction'] = @'
construction
building a house
building a shed
building a cabin
framing a house
house build
home build
house framing
roof framing
concrete pour
pouring concrete
foundation work
footings
rebar
bricklaying
masonry
excavator
bulldozer
backhoe
tower crane
heavy equipment
heavy machinery
jobsite
building site
building materials
concrete slab
building foundation
roof trusses
roofing
concrete mixer
timber framing
timber frame
framing walls
building walls
retaining wall
building a garage
building a barn
pole barn
skyscraper
road building
asphalt paving
bridge building
building process
building a home
earthmoving
demolition
structural steel
steel beams
site preparation
excavation
formwork
block laying
scaffolding
building codes
building plans
building techniques
building project
contractor
new build
building a deck
house construction
cabin construction
garage construction
bridge construction
tunnel construction
dam construction
road construction
highway construction
skyscraper construction
building construction
house construction process
cabin construction process
garage construction process
bridge construction process
tunnel construction process
dam construction process
road construction process
highway construction process
skyscraper construction process
building construction process
house construction timelapse
cabin construction timelapse
garage construction timelapse
bridge construction timelapse
tunnel construction timelapse
dam construction timelapse
road construction timelapse
highway construction timelapse
skyscraper construction timelapse
building construction timelapse
house construction techniques
cabin construction techniques
garage construction techniques
bridge construction techniques
tunnel construction techniques
dam construction techniques
road construction techniques
highway construction techniques
skyscraper construction techniques
building construction techniques
'@ -split '\r?\n'
$videoTopics['motorcycles'] = @'
motorcycle
motorbike
motocross
dirt bike
superbike
moto gp
motogp
motovlog
moto vlog
harley davidson
harley
sportbike
supermoto
enduro
motorcyclist
biker
adventure bike
dual sport
cafe racer
chopper bike
custom bike
bike build
motorbike ride
motorcycle ride
road glide
street glide
sportster
ducati
kawasaki ninja
yamaha r1
yamaha r6
yamaha mt
honda cbr
suzuki gsxr
gsxr
hayabusa
triumph bonneville
indian scout
royal enfield
panigale
ninja zx
ktm duke
bmw s1000rr
s1000rr
motorcycle helmet
moto gear
touring bike
bike life
moto racing
isle of man tt
ride a bike
ride a motorcycle
motorcycle camping
pit bike
trail bike
bike review
street bike
motorcycle trip
motorcycle racing
motorcycle gear
harley davidson motorcycles
ducati motorcycles
triumph motorcycles
honda motorcycles
yamaha motorcycles
ktm motorcycles
kawasaki motorcycles
suzuki motorcycles
bmw motorcycles
royal enfield motorcycles
harley davidson motorcycle review
ducati motorcycle review
triumph motorcycle review
honda motorcycle review
yamaha motorcycle review
ktm motorcycle review
kawasaki motorcycle review
suzuki motorcycle review
bmw motorcycle review
royal enfield motorcycle review
harley davidson motorbike
ducati motorbike
triumph motorbike
honda motorbike
yamaha motorbike
ktm motorbike
kawasaki motorbike
suzuki motorbike
bmw motorbike
royal enfield motorbike
harley davidson adventure bike
ducati adventure bike
triumph adventure bike
honda adventure bike
yamaha adventure bike
ktm adventure bike
kawasaki adventure bike
suzuki adventure bike
bmw adventure bike
royal enfield adventure bike
'@ -split '\r?\n'
$videoTopics['cars'] = @'
car
supercars
automotive
supercar
muscle car
drag racing
formula 1
formula one
f1
automobile
hypercar
race car
track day
drifting
car review
test drive
car show
car meet
exotic cars
jdm
drift car
turbocharged
horsepower
dyno
quarter mile
drag race
sports car
classic cars
modified cars
electric vehicle
ev review
car comparison
nascar
rally car
hot rod
lowrider
pickup truck
off roading
4x4
ford mustang
corvette
camaro
dodge challenger
toyota supra
nissan gtr
porsche
lamborghini
ferrari
bugatti
mclaren
koenigsegg
tesla model
bmw m3
mercedes amg
audi rs
honda civic
mazda miata
ford f150
car enthusiast
car build
ford car review
toyota car review
honda car review
bmw car review
audi car review
mazda car review
porsche car review
mercedes car review
tesla car review
chevrolet car review
hyundai car review
ford test drive
toyota test drive
honda test drive
bmw test drive
audi test drive
mazda test drive
porsche test drive
mercedes test drive
tesla test drive
chevrolet test drive
hyundai test drive
ford suv
toyota suv
honda suv
bmw suv
audi suv
mazda suv
porsche suv
mercedes suv
tesla suv
chevrolet suv
hyundai suv
ford sedan
toyota sedan
honda sedan
bmw sedan
audi sedan
mazda sedan
porsche sedan
'@ -split '\r?\n'
$videoTopics['aviation'] = @'
aviation
airplane
aircraft
airliner
helicopter
aeroplane
pilot
cockpit
air traffic control
airline
airport
boeing
airbus
cessna
flight simulator
flight sim
msfs
airshow
plane spotting
planespotting
runway
takeoff
emergency landing
flight attendant
fighter jet
business jet
commercial flight
flight training
flight lessons
autopilot
airplane landing
glider
avionics
air freight
cargo plane
air travel
jetliner
flight deck
flight review
flight school
flying a plane
air force
flight test
turboprop
biplane
seaplane
atc
a320
a380
747
737
787
dreamliner
jet fighter
aircraft carrier
aerial refueling
plane crash
flying lesson
flight dynamics
air crash
boeing 737 takeoff
boeing 747 takeoff
boeing 777 takeoff
boeing 787 takeoff
airbus a320 takeoff
airbus a380 takeoff
airbus a350 takeoff
cessna 172 takeoff
fighter jet takeoff
helicopter takeoff
boeing 737 landing
boeing 747 landing
boeing 777 landing
boeing 787 landing
airbus a320 landing
airbus a380 landing
airbus a350 landing
cessna 172 landing
fighter jet landing
helicopter landing
boeing 737 cockpit
boeing 747 cockpit
boeing 777 cockpit
boeing 787 cockpit
airbus a320 cockpit
airbus a380 cockpit
airbus a350 cockpit
cessna 172 cockpit
fighter jet cockpit
helicopter cockpit
boeing 737 flight
boeing 747 flight
boeing 777 flight
boeing 787 flight
airbus a320 flight
airbus a380 flight
airbus a350 flight
cessna 172 flight
fighter jet flight
helicopter flight
'@ -split '\r?\n'
$videoTopics['wildlife'] = @'
wildlife
wild animals
nature documentary
animal rescue
animal kingdom
animals
zoology
safari
national geographic
bbc earth
planet earth documentary
animal behavior
wildlife documentary
predator and prey
birdwatching
trail camera
african savanna
rainforest
ocean life
marine life
coral reef
deep sea creatures
animal facts
endangered species
wildlife conservation
wildlife rescue
wildlife encounters
wildlife camera
animal habitat
animal documentary
zoo animals
vet rescue
animal planet
wildlife film
animal world
animal encounters
nature footage
animal sounds
bird calls
birds of prey
animal shelter
animal species
wild birds
animal babies
animal family
wildlife sanctuary
animal tracking
animal care
animal life
nature reserve
animal migration
wild cats
wild dogs
underwater life
wildlife sightings
animal instincts
big cats
bird watching
animal videos
lion documentary
tiger documentary
elephant documentary
leopard documentary
cheetah documentary
giraffe documentary
dolphin documentary
whale documentary
wolf documentary
eagle documentary
owl documentary
fox documentary
bear documentary
gorilla documentary
chimpanzee documentary
penguin documentary
rhino documentary
kangaroo documentary
crocodile documentary
octopus documentary
otter documentary
snow leopard documentary
great white shark documentary
grizzly bear documentary
polar bear documentary
red panda documentary
lion facts
tiger facts
elephant facts
leopard facts
cheetah facts
giraffe facts
dolphin facts
whale facts
wolf facts
eagle facts
owl facts
in the wild
polar bear
grizzly bear
snow leopard
'@ -split '\r?\n'
$videoTopics['science'] = @'
physics
biology
chemistry
science experiment
quantum mechanics
scientist
scientific method
science explained
quantum physics
particle physics
particle accelerator
periodic table
chemical reaction
chemical elements
organic chemistry
biochemistry
microbiology
molecular biology
cell biology
genetics
dna
rna
evolution
relativity
electromagnetism
gravity
magnetism
nuclear physics
atoms
molecules
scientific research
laboratory
lab experiment
microscope
microscopy
scientific discovery
neuroscience
geology
volcanology
geophysics
earth science
meteorology
climate science
photosynthesis
cell division
quantum computing
light speed
speed of light
photon
electron
proton
neutron
fluid physics
experimental science
science facts
science fair
scientific theory
materials science
mathematics
chemistry experiment
biology experiment
physics experiment
quantum physics experiment
particle physics experiment
neuroscience experiment
genetics experiment
geology experiment
biochemistry experiment
chemistry lecture
biology lecture
physics lecture
quantum physics lecture
particle physics lecture
neuroscience lecture
genetics lecture
geology lecture
biochemistry lecture
science lecture
chemistry explained
biology explained
physics explained
quantum physics explained
particle physics explained
neuroscience explained
genetics explained
geology explained
biochemistry explained
chemistry lesson
biology lesson
physics lesson
quantum physics lesson
particle physics lesson
neuroscience lesson
genetics lesson
geology lesson
biochemistry lesson
science lesson
chemistry documentary
biology documentary
physics documentary
'@ -split '\r?\n'
$videoTopics['music'] = @'
official music video
official audio
lyrics
lyric video
live performance
guitar
piano
remix
music video
live concert
cover song
acoustic cover
guitar cover
piano cover
drum cover
live session
album review
official visualizer
official lyric
full album
playlist
soundtrack
instrumental
orchestra
symphony
acoustic version
live music
concert
violin
saxophone
bass guitar
drummer
drums
vocals
singing
singer
songwriter
composer
music theory
chords
guitar solo
piano tutorial
vocal cover
opera music
choir
music mix
lofi mix
lo fi beats
official mv
official video
unplugged
music reaction
song reaction
band live
live in concert
ballad
karaoke
official song
music playlist
music festival
rock music
pop music
jazz music
classical music
country music
hip hop music
electronic music
house music
metal music
folk music
reggae music
rock playlist
pop playlist
jazz playlist
classical playlist
country playlist
hip hop playlist
electronic playlist
house playlist
metal playlist
folk playlist
reggae playlist
rock songs
pop songs
jazz songs
classical songs
country songs
hip hop songs
electronic songs
house songs
metal songs
folk songs
reggae songs
rock mix
pop mix
jazz mix
classical mix
country mix
hip hop mix
electronic mix
'@ -split '\r?\n'
$videoTopics['comedy'] = @'
comedy
comedian
funny moments
bloopers
stand up
standup
funny videos
funniest
sketch comedy
sitcom
parody
satire
prank
roast battle
improv
improvisation
crowd work
laugh challenge
try not to laugh
memes
meme compilation
funny clips
hilarious
comic relief
punchline
comedy special
late night show
snl
saturday night live
jokes
dad jokes
funny fails
comedy skit
funny animals
funny cats
funny dogs
funny compilation
funny shorts
funny reactions
practical jokes
comedy club
laugh out loud
funny scenes
comedy show
stand up special
skits
funny stuff
awkward moments
funny interview
gag reel
outtakes
comedic
comics on stage
comedy roast
humor
humour
sarcasm
funny memes
best fails
fail compilation
hilarious compilation
comedy compilation
stand up compilation
funniest compilation
hilarious clips
comedy clips
stand up clips
funniest clips
hilarious moments
comedy moments
stand up moments
funniest moments
hilarious shorts
comedy shorts
stand up shorts
funniest shorts
funny sketches
hilarious sketches
comedy sketches
stand up sketches
funniest sketches
funny skits
hilarious skits
comedy skits
stand up skits
funniest skits
funny show
hilarious show
stand up show
funniest show
funny highlights
hilarious highlights
comedy highlights
stand up highlights
funniest highlights
funny performances
hilarious performances
comedy performances
stand up comedy
comedy sketch
'@ -split '\r?\n'
$videoTopics['film'] = @'
movie review
movie trailer
official trailer
film analysis
cinematography
cinema
movies
filmmaking
filmmaker
screenwriting
screenplay
director
film review
film festival
short film
feature film
box office
movie recap
film recap
ending explained
film essay
movie scene
deleted scene
behind the scenes
movie clips
movie reaction
film reaction
teaser trailer
official teaser
film trailer
trailer breakdown
trailer reaction
movie breakdown
cinematic universe
netflix series
tv series
episode review
season finale
series review
visual effects
vfx
special effects
film editing
cinematic shots
movie theory
movie details
movie explained
movie analysis
cinematographer
film school
hollywood
oscar winner
film critic
movie marathon
film score
cinematic lighting
film production
movie news
film history
movie rankings
cinema review
hollywood review
netflix review
cinema trailer
hollywood trailer
netflix trailer
cinema recap
hollywood recap
netflix recap
cinema analysis
hollywood analysis
netflix analysis
film breakdown
cinema breakdown
hollywood breakdown
netflix breakdown
film explained
cinema explained
hollywood explained
netflix explained
film clips
cinema clips
hollywood clips
netflix clips
movie scenes
film scenes
cinema scenes
hollywood scenes
netflix scenes
movie documentary
film documentary
cinema documentary
hollywood documentary
netflix documentary
movie retrospective
film retrospective
cinema retrospective
hollywood retrospective
netflix retrospective
cinematic storytelling
'@ -split '\r?\n'
$videoTopics['sports'] = @'
basketball
football
soccer
baseball
hockey
nba
nfl
mlb
nhl
tennis
golf
volleyball
cricket
rugby
badminton
boxing
mma
ufc
wrestling
olympics
athletics
champions league
premier league
world cup
super bowl
world series
stanley cup
playoffs
touchdown
slam dunk
home run
penalty shootout
goalkeeper
match highlights
game highlights
sports highlights
match recap
full match
postgame
halftime
league finals
championship
quarterback
sports news
athlete
track and field
gymnastics
table tennis
softball
lacrosse
swimming race
marathon race
cycling race
tour de france
snowboarding
skateboarding
ice skating
figure skating
ski racing
championship game
nba highlights
nfl highlights
mlb highlights
nhl highlights
football highlights
soccer highlights
hockey highlights
tennis highlights
cricket highlights
basketball highlights
baseball highlights
nba playoffs
nfl playoffs
mlb playoffs
nhl playoffs
football playoffs
soccer playoffs
hockey playoffs
tennis playoffs
cricket playoffs
basketball playoffs
baseball playoffs
nba finals
nfl finals
mlb finals
nhl finals
football finals
soccer finals
hockey finals
tennis finals
cricket finals
basketball finals
baseball finals
nba recap
nfl recap
mlb recap
nhl recap
football recap
soccer recap
hockey recap
'@ -split '\r?\n'
$videoTopics['technology'] = @'
tech review
smartphone
laptop
graphics card
gpu
nvidia
android
iphone
tablet
ipad
macbook
smartwatch
smart home
gadgets
tech news
tech tips
technology
tech products
tech gadgets
unboxing
apple watch
apple vision
samsung galaxy
google pixel
oneplus
windows 11
macos
linux distro
operating system
computer hardware
cpu
processor
amd ryzen
intel core
geforce
radeon
rtx
ssd
hard drive
monitor review
keyboard review
mechanical keyboard
mouse review
earbuds
headphones
bluetooth
wireless charging
usb c
wifi router
virtual reality
augmented reality
vr headset
meta quest
smart tv
oled
display technology
phone review
flagship phone
tech comparison
consumer electronics
smartphone review
android phone review
laptop review
iphone review
tablet review
ipad review
smartwatch review
macbook review
headphones review
earbuds review
smartphone unboxing
android phone unboxing
laptop unboxing
iphone unboxing
tablet unboxing
ipad unboxing
smartwatch unboxing
macbook unboxing
headphones unboxing
earbuds unboxing
smartphone comparison
android phone comparison
laptop comparison
iphone comparison
tablet comparison
ipad comparison
smartwatch comparison
macbook comparison
headphones comparison
earbuds comparison
smartphone test
android phone test
laptop test
iphone test
tablet test
ipad test
smartwatch test
macbook test
headphones test
earbuds test
'@ -split '\r?\n'
$videoTopics['travel'] = @'
travel vlog
travel guide
road trip
walking tour
tourism
tourist
travel tips
traveling
travelling
travel video
travel hacks
travel itinerary
things to do in
places to visit
best places to
city tour
city guide
hotel review
hotel tour
cruise ship
vacation
beach resort
trip report
first time visiting
solo travel
budget travel
luxury travel
train journey
train travel
scenic drive
driving tour
travel documentary
tourist attractions
destination guide
world tour
around the world
travel diary
travel day
weekend getaway
travel experience
travel adventure
travel destinations
travel planning
travel cost
where to stay
visiting japan
visiting europe
exploring tokyo
exploring london
exploring paris
travel abroad
island hopping
backpacking europe
airport lounge
hotel room tour
cruise vlog
things to see in
tour guide
food tour
japan travel guide
italy travel guide
france travel guide
greece travel guide
spain travel guide
thailand travel guide
australia travel guide
iceland travel guide
switzerland travel guide
mexico travel guide
canada travel guide
japan travel vlog
italy travel vlog
france travel vlog
greece travel vlog
spain travel vlog
thailand travel vlog
australia travel vlog
iceland travel vlog
switzerland travel vlog
mexico travel vlog
canada travel vlog
japan travel tips
italy travel tips
france travel tips
greece travel tips
spain travel tips
thailand travel tips
australia travel tips
iceland travel tips
switzerland travel tips
mexico travel tips
canada travel tips
japan itinerary
italy itinerary
france itinerary
greece itinerary
spain itinerary
thailand itinerary
australia itinerary
iceland itinerary
'@ -split '\r?\n'
$videoTopics['fitness'] = @'
workout
weightlifting
strength training
fitness
exercise
gym routine
bodybuilding
powerlifting
calisthenics
weight training
resistance training
cardio
hiit
pilates
yoga
stretching
mobility training
arm day
leg day
chest day
bench press
deadlift
squat
push ups
pull ups
chin ups
pushups
pullups
dumbbell
kettlebell
barbell
crossfit
personal trainer
muscle growth
build muscle
training routine
gym vlog
gym motivation
marathon training
running tips
home gym
upper body
lower body
core strength
bodyweight
training split
strength coach
gym equipment
training plan
jump rope
body recomposition
bicep curls
training session
glute training
gym exercises
muscle building
training for strength
aerobics
treadmill
weight room
chest workout
leg workout
arm workout
full body workout
upper body workout
core workout
back workout
ab workout
shoulder workout
glute workout
chest exercises
leg exercises
arm exercises
full body exercises
upper body exercises
core exercises
back exercises
ab exercises
shoulder exercises
glute exercises
chest training
leg training
arm training
full body training
upper body training
core training
back training
ab training
shoulder training
chest routine
leg routine
arm routine
full body routine
upper body routine
core routine
back routine
ab routine
shoulder routine
glute routine
chest workout at home
'@ -split '\r?\n'
$videoTopics['animation'] = @'
animation
animated short
stop motion
anime
animator
animated film
animated movie
cartoon
2d animation
3d animation
frame by frame
claymation
animatic
storyboard
character rigging
character design
motion graphics
animated series
animated music video
anime review
anime reaction
anime opening
anime ending
anime edit
manga
anime clips
anime moments
anime fights
anime explained
anime recap
anime trailer
animation meme
animation tutorial
animation process
animation studio
animation breakdown
character animation
walk cycle
blender animation
after effects
toon boom
flipaclip
flipbook
pixel animation
animated story
anime ost
cartoon network
pixar
studio ghibli
one piece anime
naruto
dragon ball
demon slayer
attack on titan
jujutsu kaisen
my hero academia
animated comedy
anime season
cel animation
rotoscoping
stop motion animation
traditional animation
digital animation
hand drawn animation
cartoon animation
computer animation
clay animation
2d animation tutorial
3d animation tutorial
character animation tutorial
blender animation tutorial
stop motion animation tutorial
traditional animation tutorial
digital animation tutorial
hand drawn animation tutorial
cartoon animation tutorial
computer animation tutorial
clay animation tutorial
2d animation techniques
3d animation techniques
character animation techniques
blender animation techniques
stop motion animation techniques
traditional animation techniques
digital animation techniques
hand drawn animation techniques
cartoon animation techniques
computer animation techniques
clay animation techniques
2d animation process
3d animation process
character animation process
blender animation process
stop motion animation process
traditional animation process
digital animation process
hand drawn animation process
cartoon animation process
computer animation process
clay animation process
'@ -split '\r?\n'
$videoTopics['crafts'] = @'
craft
paper quilling
crafting
crochet
knitting
sewing
origami
paper crafts
craft ideas
embroidery
cross stitch
quilting
needlework
macrame
beading
scrapbooking
resin art
polymer clay
needle felting
weaving
handmade gifts
cricut
paper folding
sewing machine
sewing pattern
yarn
amigurumi
knit stitch
crochet hook
fabric crafts
card making
stamping crafts
bookbinding
decoupage
stained glass
soap making
candle making
jewelry making
jewellery making
bracelet making
hand embroidery
hand stitching
patchwork
quilts
ribbon crafts
craft supplies
craft room
craft fair
felt crafts
papercraft
miniature making
dollhouse
watercolor cards
plastic canvas
knitting needles
loom knitting
lace making
craft tutorial
craft project
handmade crafts
crochet tutorial
knitting tutorial
sewing tutorial
origami tutorial
embroidery tutorial
quilting tutorial
macrame tutorial
beading tutorial
cross stitch tutorial
needle felting tutorial
paper craft tutorial
crochet pattern
knitting pattern
origami pattern
embroidery pattern
quilting pattern
macrame pattern
beading pattern
cross stitch pattern
needle felting pattern
paper craft pattern
crochet project
knitting project
sewing project
origami project
embroidery project
quilting project
macrame project
beading project
cross stitch project
needle felting project
paper craft project
crochet for beginners
knitting for beginners
sewing for beginners
origami for beginners
embroidery for beginners
quilting for beginners
macrame for beginners
beading for beginners
'@ -split '\r?\n'
$videoTopics['home improvement'] = @'
home improvement
renovation
remodeling
remodelling
plumbing
drywall
home repair
home makeover
room makeover
house renovation
home renovation
remodel
handyman
tiling
installing tile
painting walls
house painting
interior design
wallpaper installation
hardwood floors
laminate flooring
vinyl flooring
floor installation
baseboards
crown molding
caulking
grouting
insulation
attic insulation
hvac
water heater
faucet repair
toilet repair
shower repair
leaky pipe
drain cleaning
repairing drywall
wall repair
ceiling repair
roof repair
gutter repair
window installation
door installation
deck repair
fence repair
garage makeover
kitchen cabinets
countertop installation
backsplash
bathroom tiles
interior painting
home upgrades
house flipping
fixer upper
home maintenance
home decor
repair a leak
install flooring
painting cabinets
wall paneling
kitchen renovation
bathroom renovation
bedroom renovation
basement renovation
laundry room renovation
living room renovation
garage renovation
attic renovation
kitchen remodel
bathroom remodel
bedroom remodel
basement remodel
laundry room remodel
living room remodel
garage remodel
attic remodel
home remodel
house remodel
kitchen makeover
bathroom makeover
bedroom makeover
basement makeover
laundry room makeover
living room makeover
attic makeover
house makeover
kitchen upgrades
bathroom upgrades
bedroom upgrades
basement upgrades
laundry room upgrades
living room upgrades
garage upgrades
attic upgrades
house upgrades
kitchen design ideas
bathroom design ideas
bedroom design ideas
leaking tap
leaky faucet
'@ -split '\r?\n'
$videoTopics['DIY projects'] = @'
diy
do it yourself
homemade
maker project
weekend project
easy projects
life hacks
upcycling
repurpose
repurposing
creative ideas
clever ideas
build your own
make your own
how to build
how i built
i built a
homemade tools
shop hacks
workshop hacks
garage hacks
tool hacks
tool making
homemade machine
inventions
homemade inventions
brilliant ideas
simple projects
creative projects
practical projects
pvc pipe projects
cardboard projects
recycling ideas
trash to treasure
scrap projects
homemade gadgets
workshop organization
garage storage
tool storage
workbench plans
budget build
building from scratch
made from scratch
handmade projects
homemade device
custom made
tool mods
makerspace
homemade jig
5 minute crafts
build it yourself
cheap projects
maker challenge
makeover project
creative reuse
making a tool
weekend build
simple build
homemade gifts
tools you can make
diy organizer
homemade organizer
upcycled organizer
recycled organizer
cardboard organizer
diy shelf
homemade shelf
upcycled shelf
recycled shelf
cardboard shelf
diy storage
homemade storage
upcycled storage
recycled storage
cardboard storage
diy wall art
homemade wall art
upcycled wall art
recycled wall art
cardboard wall art
diy decor
homemade decor
upcycled decor
recycled decor
cardboard decor
diy crafts
homemade crafts
upcycled crafts
recycled crafts
cardboard crafts
diy projects
homemade projects
upcycled projects
recycled projects
diy lamp
homemade lamp
upcycled lamp
recycled lamp
cardboard lamp
diy planter
'@ -split '\r?\n'
# Local title matching. Only a catalog key leaves this function.
$termIndex = @{}
$maxWords = 1
foreach ($topic in $videoTopics.Keys) {
    foreach ($term in $videoTopics[$topic]) {
        $termIndex[$term] = $topic
        $maxWords = [Math]::Max($maxWords,$term.Split(' ').Length)
    }
}
function Get-VideoPool([string]$title) {
    $clean = ($title.ToLowerInvariant() -replace '[^a-z0-9]+',' ').Trim()
    $parts = $clean.Split(' ')
    $scores = @{}
    $seen = @{}
    for ($i=0; $i -lt $parts.Length; $i++) {
        $limit = [Math]::Min($parts.Length-$i,$maxWords)
        for ($n=$limit; $n -gt 0; $n--) {
            $term = [string]::Join(' ',$parts,$i,$n)
            if (!$termIndex.ContainsKey($term) -and $term.EndsWith('s')) { $term=$term.Substring(0,$term.Length-1) }
            if (!$termIndex.ContainsKey($term)) { continue }
            $topic=$termIndex[$term]
            if (!$seen.ContainsKey($term)) {
                $weight = 3 * $n
                if ($term -in 'diy','homemade','gaming','gameplay','history','car','cars','technology','science','craft','crafts','walkthrough','recipe','recipes','engineering','construction','animals','director','prototype','how to build','how i built','make your own','build your own','made from scratch','official video','behind the scenes','design process','how to cook','crafting','back to life','playthrough','lets play','let s play') { $weight=1 }
                if ($term -in 'forging','origami','cinematography','blacksmithing','bladesmithing','knifemaking','woodworking','leathercraft','photography','gardening','fishing','astronomy','pottery','baking','cooking','programming','welding','motocross','sourdough') { $weight=5 }
                if ($term -in 'ai model','skyrim','minecraft','fortnite','roblox','elden ring','revolution idle','terraria','stardew valley','3d printing','3d printed','gaming pc','pc build','game development','music production','game trailer','gaming rig') { $weight=10 }
                $scores[$topic] += $weight
                if($script:specificity -eq 2 -and $weight -gt 1 -and $term.Length -le 27 -and $term -notmatch '(^| )(bank|weapon|gun|knife|death|crash|nsfw|address|credit|wallet|call|account|login|password|medical|phone|kill|private|naked|adult|casino|gambling|sex|drug|hate|war|crime)( |$)'){
                    # Look up the actual catalog entry. Never reuse a substring of a page title.
                    $rank=if($term -eq $topic){1}else{$weight}
                    if($rank -gt $script:spotTerms[$topic].rank){
                        $canonical=$videoTopics[$topic] -eq $term
                        if($canonical){$script:spotTerms[$topic]=@{term=[string]$canonical;rank=$rank}}
                    }
                }
                $seen[$term]=$true
            }
            $i += $n-1
            break
        }
    }
    $best = 0
    $result = 'video'
    foreach ($topic in $scores.Keys) {
        if ($scores[$topic] -gt $best) { $best=$scores[$topic]; $result="video-$topic" }
        elseif ($scores[$topic] -eq $best) { $result='video' }
    }
    return $result
}
# Analyze only verified public stream pages. Never use a channel name as a topic.
$streamGames = [ordered]@{
    'Minecraft'='minecraft|skyblock|bedwars'
    'Fortnite'='fortnite|zero build'
    'Elden Ring'='elden ring|shadow of the erdtree'
    'Revolution Idle'='revolution idle'
    'League of Legends'='league of legends|summoner s rift'
    'Valorant'='valorant'
    'Counter-Strike'='cs2|counter strike'
    'World of Warcraft'='world of warcraft|wow classic|mythic plus'
    'Apex Legends'='apex legends'
    'GTA'='gta|grand theft auto|nopixel'
    'Overwatch'='overwatch'
    'Call of Duty'='call of duty|warzone'
    'Rocket League'='rocket league'
    'Stardew Valley'='stardew valley'
    'Roblox'='roblox'
    'RuneScape'='runescape|osrs'
    'chess'='chess|bullet chess|blitz chess'
    'Tetris'='tetris'
    'Dota'='dota'
    'Marathon'='marathon gameplay'
    'Tarkov'='tarkov'
    'Dead by Daylight'='dead by daylight|dbd'
    'Helldivers'='helldivers'
    'Terraria'='terraria'
    'Baldur''s Gate'='baldur s gate|bg3'
    'Path of Exile'='path of exile|poe2'
    'Diablo'='diablo'
    'Arc Raiders'='arc raiders'
    'art'='art stream|digital art|art session|drawing stream|art and illustration'
    'Just Chatting'='just chatting|yapping'
    'speedrunning'='speedrun|speedrunning|any percent'
    'ranked play'='ranked grind|ranked climb|ranked games|solo queue|solo q|road to diamond'
}
function Get-StreamPool([string]$headline) {
    if (!$headline.Trim()) { return 'stream' }
    if ($headline -match '(?i)18\s*\+|18 plus|mature content|explicit|adult only|erotic|onlyfans|sexual|nudity|gambling|casino|hot tub|after dark') { return 'hold' }
    $basePool=Get-TopicPool video $headline ''
    if ($basePool -eq 'wander') { return 'hold' }
    $clean = ($headline.ToLowerInvariant() -replace '[^a-z0-9]+',' ').Trim()
    $label=''
    foreach ($name in $streamGames.Keys) {
        if ($clean -match ('\b(?:'+$streamGames[$name]+')\b')) { $label=$name; break }
    }
    if (!$label -and $videoTopics.ContainsKey($clean)) { $label = $clean }
    if (!$label -and $basePool -like 'video-*') { $label=$basePool.Substring(6) }
    if (!$label) { return 'stream' }
    return 'stream-'+$label
}
function Get-TwitchHeadlinePool([string]$headline){
    $script:spotExcerpt=''
    # Screen the title for exclusions only.
    if(!$headline.Trim() -or (Get-StreamPool $headline) -eq 'hold'){return 'hold'}
    $script:spotTerms=@{}
    return 'stream'
}
function Get-TwitchGamePool([string]$category){
    $safe=[EhkoRecap]::SafeGame($category)
    if(!$safe){return 'stream'}
    $script:twitchGame=$safe
    if($safe -eq 'Art'){return Get-StreamPool 'art stream'}
    if($safe -eq 'Music'){return Get-StreamPool 'live music'}
    if($safe -eq 'Food & Drink'){return Get-StreamPool 'cooking'}
    return Get-StreamPool $safe
}
function Get-TwitchPool($doc,$visible,$scope,[string]$channel) {
    $ae=[System.Windows.Automation.AutomationElement]
    $pc=[System.Windows.Automation.PropertyCondition]
    $region=$doc.FindFirst($scope,$pc::new($ae::AutomationIdProperty,'live-channel-stream-information'))
    if (!$region) { $region=$doc.FindFirst($scope,$pc::new($ae::NameProperty,'Stream Information')) }
    if (!$region -or $region.Current.IsOffscreen) { return 'hold' }
    $textType=$pc::new($ae::ControlTypeProperty,[System.Windows.Automation.ControlType]::Text)
    $textNodes=$region.FindAll($scope,[System.Windows.Automation.AndCondition]::new($textType,$visible))
    # Twitch puts the channel heading and badges above the actual stream title.
    $headingType=$pc::new($ae::LocalizedControlTypeProperty,'heading')
    $header=$region.FindFirst($scope,[System.Windows.Automation.AndCondition]::new($headingType,$visible))
    $below=[double]::NegativeInfinity
    if($header -and !$header.Current.IsPassword -and $header.Current.Name.Trim() -eq $channel){
        $bounds=$header.Current.BoundingRectangle
        if(!$bounds.IsEmpty){$below=$bounds.Top+$bounds.Height/2}
    }
    $headline=''
    foreach ($item in $textNodes) {
        if ($item.Current.IsPassword -or $item.Current.IsOffscreen) { continue }
        if($item.Current.BoundingRectangle.Top -lt $below){continue}
        $line=$item.Current.Name.Trim()
        if($line -notmatch '\p{L}'){continue}
        if (!$line -or $line -eq $channel -or $line -match '^(live|offline|verified|follow|subscribe|share|more|watch now|stream information|[0-9,:. ]+)$') { continue }
        $headline=$line
        break
    }
    if (!$headline) { return 'hold' }
    $match=Get-TwitchHeadlinePool $headline
    if ($match -ne 'stream') {return $match}
    $apiGame=[EhkoRecap]::Game($channel)
    if($apiGame){return Get-TwitchGamePool $apiGame}
    $linkType=$pc::new($ae::ControlTypeProperty,[System.Windows.Automation.ControlType]::Hyperlink)
    foreach($link in $region.FindAll($scope,[System.Windows.Automation.AndCondition]::new($linkType,$visible))){
        $category=$link.Current.Name.Trim()
        if(!$category -or $category -eq $channel -or $link.Current.IsOffscreen){continue}
        $target=$null
        if($link.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern,[ref]$target) -and
           $target.Current.Value -match '^https://(?:www\.)?twitch\.tv/directory/(?:category|game)/'){
            return Get-TwitchGamePool $category
        }
        if($streamGames.Contains($category) -or $videoTopics.ContainsKey($category) -or $category -in 'Music','Art','Food & Drink'){
            return Get-TwitchGamePool $category
        }
    }
    foreach($item in $textNodes){
        if($item.Current.IsOffscreen -or $item.Current.IsPassword){continue}
        $categoryName=$item.Current.Name.Trim()
        if($categoryName -eq $channel -or $categoryName -eq $headline){continue}
        if($streamGames.Contains($categoryName) -or $videoTopics.ContainsKey($categoryName) -or $categoryName -in 'Music','Art','Food & Drink'){
            return Get-TwitchGamePool $categoryName
        }
    }
    return 'stream'
}
function Get-SitePool([string]$address) {
    if ($address -match '^https://(?:www\.|m\.)?twitch\.tv/([a-z0-9_]{1,25})/?(?:[?#]\S*)?$') {
        if ($Matches[1] -notin 'directory','search','settings','messages','whispers','login','signup','subscriptions','wallet','payments','drops','inventory','videos','friends','downloads','jobs','turbo','prime','store','dashboard','creator','following','browse','chat','popout','moderator','accounts','teams','clips') { return 'twitch' }
    }
    if ($address -cmatch '^https://(?:www\.|m\.)?youtube\.com/(?:live/[\w-]{11}|@[\w.-]+/live)/?(?:[?#]\S*)?$') { return 'live' }
    if ($address -cmatch '^https://(www\.|m\.)?youtube\.com/(watch\?(?:[^&# ]+&)*v=[\w-]{11}(?:[&#]\S*)?|shorts/[\w-]{11}(?:[?#]\S*)?)$') { return 'video' }
    if ($address -cmatch '^https://(developer\.mozilla\.org/[a-zA-Z-]+/docs/|docs\.python\.org/3[.0-9]*/|learn\.microsoft\.com/[a-zA-Z-]+/(dotnet|powershell|windows)/)[\w./%+-]+$') { return 'docs' }
    if ($address -cmatch '^https://[a-z]{2,3}\.wikipedia\.org/wiki/[\w().,%_-]+$' -and $address -notmatch '%3a') { return 'article' }
    return 'wander'
}
function Get-TopicPool($site,[string]$title,[string]$heading) {
    if ($site -notin 'docs','article','video') { return 'wander' }
    $words = "$title $heading"
    if ($words -match '(?i)porn|nsfw|xxx|adult content|explicit content|password|private|incognito|inprivate|bank(?! fishing)|financ|credit|payment|account|wallet|mortgage|billing|invoice|inbox|message|sign in|login|checkout|invest|taxes') { return 'wander' }
    if ($site -eq 'video') { return Get-VideoPool $title }
    if ($words -match '(?i)\b(tutorials?|how to|walkthrough|step.by.step|getting started|beginners? guide|crash course)\b') { return 'tutorial' }
    return $site
}
function Test-TwitchTabName([string]$name,[string]$channel){
    return ($name -match ('(?i)^(?:\(\d+\)\s*)?'+[regex]::Escape($channel)+'\s+[-\u2013\u2014]\s+Twitch(?:\s*[-,].*)?$') -and $name -notmatch 'InPrivate|Incognito|Private Browsing')
}
function Get-VerifiedTab($root,$channel){
    try{
        $pc=[System.Windows.Automation.PropertyCondition]
        $type=$pc::new([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::TabItem)
        $selected=$pc::new([System.Windows.Automation.SelectionItemPattern]::IsSelectedProperty,$true)
        $tab=$root.FindFirst([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.AndCondition]::new($type,$selected))
        if($tab -and (Test-TwitchTabName $tab.Current.Name $channel)){return $tab}
    }catch{}
}
$script:browserBackoff=@{}
function Test-BrowserAvailable($window){
    if($script:browserBackoff[$window] -gt [datetime]::UtcNow){return $false}
    if([PhraseWindow]::BrowserReady($window)){return $true}
    $script:browserBackoff[$window]=[datetime]::UtcNow.AddSeconds(15)
    return $false
}
function Test-RecapPage($page){
    if($page.Kick){
        $view=[KickView]::Read($options.Display)
        return ($options.Titles -and !$options.Paused -and $view -and ('kick.'+$view[1]) -ceq $page.Channel -and [EhkoRecap]::Sharing($page.Channel))
    }
    if($page.Embedded){
        $live=[CaptionSignal]::Read()
        return ($options.Titles -and $live -and $live[0] -eq $page.Channel -and $live[1] -eq $page.Window.ToInt64().ToString() -and [EhkoRecap]::Sharing($page.Channel))
    }
    if(!$page -or !$options.Titles){return $false}
    if(!(Test-BrowserAvailable $page.Window)){return $false}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try{return Test-VerifiedPage $page}
    finally{if($clock.ElapsedMilliseconds -gt 750){$script:browserBackoff[$page.Window]=[datetime]::UtcNow.AddSeconds(30)}}
}
function Test-VerifiedPage($page){
    if(!$page -or !$options.Titles){return $false}
    try{
        if(![PhraseWindow]::OnSelected($page.Window)){return $false}
        if($page.Root.Current.Name -match 'InPrivate|Incognito|Private Browsing'){return $false}
        if($page.Tab){
            if(!(Test-TwitchTabName $page.Tab.Current.Name $page.Channel)){return $false}
            $selected=$page.Tab.GetCurrentPropertyValue([System.Windows.Automation.SelectionItemPattern]::IsSelectedProperty)
            if($selected -eq $false){return $true}
        }
        return ($page.Pattern.Current.Value -ceq $page.Address -and
            ([PhraseWindow]::ActiveOnSelected($page.Window) -or [PhraseWindow]::TwitchWindow($page.Window)))
    }catch{return $false}
}
function Get-YouTubePool($inputState){
    $title=$inputState[2]
    $pool=Get-TopicPool 'video' $title ''
    if($pool -eq 'wander' -or $title -match '(?i)18\s*\+|onlyfans|nudity|erotic|sexual|adult only|casino|gambling'){return 'hold'}
    Set-EhkoExcerpt $title
    if($aiReady){Set-EhkoHint $title}
    if($inputState[1] -eq '1'){return Get-StreamPool $title}
    return $pool
}
# Only fixed menu keywords can reach the search service. Never send activity.
# First entry is the query. Other entries are whole-word checks for overlap.
$script:jokeTerms=@{
    deadpan='deadpan|deadpan humor'; sarcastic='sarcasm|sarcastic'; wholesome='kindness|friendly|hug'
    grumpy='grumpy|complain|complaint'; chaos='chaos|chaotic'; hype='coach|champion|championship'
    pirate='pirate|pirates|parrot|treasure|ship|sailor'; noir='detective|mystery|clue|investigator'
    wizard='wizard|magic|spell|wand|sorcerer'; robot='robot|computer|software|programmer|android'
    sport='sports|sport|football|baseball|soccer|tennis|golf|basketball'
    news='news|reporter|headline|journalist'; nature='animal|animals|tree|forest|bird|bee|bear|fish|duck|cow|penguin'
    space='space|moon|astronaut|planet|galaxy|orbit'; retro='arcade|video game|mario|joystick|high score'
    newyear="new year|new year's|midnight|resolution|countdown"; mlk='martin luther king|mlk|volunteer|day of service'
    valentine="valentine|valentines|valentine's|cupid|roses"; presidents='president|presidents|white house|presidential'
    patrick="st patrick|patrick's day|shamrock|leprechaun|clover"; easter='easter|bunny|egg hunt'
    mothers="mother|mom|mother's day|mothers"; memorial='memorial day|remembrance|memorial'
    juneteenth='juneteenth|freedom day|emancipation day'; fathers="father|dad|father's day|fathers"
    fourth='fireworks|firework|fourth of july|independence day|sparklers'
    labor='labor day|long weekend|day off'; halloween='halloween|pumpkin|ghost|vampire|witch|skeleton'
    veterans='veteran|veterans|salute'; thanksgiving='thanksgiving|turkey|pumpkin pie'
    christmas='christmas|santa|reindeer|snowman|mistletoe'
}
$script:onlineRanks=@{
    deadpan=67,147,291,325,343,408,459,506,711,875,975,989
    dad=12,34,40,59,60,93,121,139,142,144,148,160,163,195,197,247,265,273,275,289,339,340,341,364,376,415,416,432,434,461,505,507,560,577,638,641,690,718,737,747,750,752,791,921,933,950,984
    sarcastic=50,178,291,325,343,459,506,541,711,875,936,975
    wholesome=121,139,195,247,415,461,560,690,752,917,933
    grumpy=40,60,153,178,230,273,416,541,875,936,975
    chaos=155,251,282,488,501,505,628,663,665,784,992
    hype=195,200,362,404,718,916,917
    pirate=160,340,606,692,732,750,864
    noir=432,479,512,560,659,784,791
    wizard=233,254,266,329,644,645,880
    robot=106,115,188,236,305,322,665,768,877,908,965
    sport=200,362,475,916,903,404
    news=40,93,230,416,541,560,730,803,877,936
    nature=67,79,139,188,217,265,291,349,362,415,477,479,554,612,628,690,784,844,887,917,925,933,997
    space=52,158,163,192,220,280,343,374,445,492,612,716,777,824,925,955,975
    retro=52,155,192,271,329,571,768,826,965
}
$script:holidayRanks=@{
    newyear=921,507,142;valentine=59,144,461,737,752;patrick=197
    easter=275,34;mothers=247;fathers=690;fourth=850,747
    labor=416,638,341,791;halloween=289,432,505,506,641,718,737
    thanksgiving=334,577,747;christmas=163,434,950,984,989
}
$script:jokeFeed=@{}
$script:jokeHistory=@{}
$script:dadPages=25
function Read-JokeFeed([string]$kind){
    if($kind -notin 'catalog','dad' -and !$jokeTerms.ContainsKey($kind)){return}
    $now=[datetime]::UtcNow
    if(!$jokeFeed[$kind]){$jokeFeed[$kind]=@{lines=@{};retry=[datetime]::MinValue}}
    $feed=$jokeFeed[$kind]
    if($feed.task){
        if(!$feed.task.IsCompleted){return}
        try{
            $bytes=$feed.task.GetAwaiter().GetResult()
            if($kind -eq 'catalog'){
                $sha=[Security.Cryptography.SHA256]::Create()
                try{$digest=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}
                if($digest -ne '5BF702668C9C6C3812586A874A113F28D12737AA21F5A4DB70FD022435BAC110'){throw 'Unexpected catalog'}
                $items=[Text.Encoding]::UTF8.GetString($bytes)|ConvertFrom-Json -ErrorAction Stop
                foreach($j in $items){$feed.lines[[int]$j.rank]=$j.text}
                $feed.retry=[datetime]::MaxValue
            }else{
                $page=[Text.Encoding]::UTF8.GetString($bytes)|ConvertFrom-Json -ErrorAction Stop
                if($kind -eq 'dad'){$script:dadPages=[Math]::Max(1,[Math]::Min(100,[int]$page.total_pages))}
                $feed.lines=@{}
                foreach($j in $page.results){
                    $text=ConvertTo-ShortJoke $j.joke
                    if($text){$feed.lines[$text]=$text}
                }
                $feed.retry=if($kind -eq 'dad'){$now.AddSeconds(15)}else{$now.AddHours(1)}
            }
        }catch{$feed.retry=$now.AddMinutes(2)}
        finally{$feed.task=$null}
        return
    }
    if($now -lt $feed.retry -or ($kind -in 'catalog','dad' -and $feed.lines.Count)){return}
    try{
        if(!$script:jokeHttp){
            Add-Type -AssemblyName System.Net.Http
            $handler=[Net.Http.HttpClientHandler]::new()
            $handler.AllowAutoRedirect=$false;$handler.UseCookies=$false
            $script:jokeHttp=[Net.Http.HttpClient]::new($handler)
            $jokeHttp.MaxResponseContentBufferSize=300000
            $jokeHttp.Timeout=[timespan]::FromSeconds(6)
            $jokeHttp.DefaultRequestHeaders.UserAgent.ParseAdd('EHKOAI (https://github.com/echo0086/EHKOAI)')
            $jokeHttp.DefaultRequestHeaders.Accept.ParseAdd('application/json')
        }
        $url=if($kind -eq 'catalog'){'https://raw.githubusercontent.com/echo0086/EHKOAI/v2.5.9/jokes/top-1000.json'}
             elseif($kind -eq 'dad'){'https://icanhazdadjoke.com/search?limit=30&page='+(Get-Random -Minimum 1 -Maximum ($dadPages+1))}
             else{'https://icanhazdadjoke.com/search?limit=30&term='+[uri]::EscapeDataString($jokeTerms[$kind].Split('|')[0])}
        $feed.task=$jokeHttp.GetByteArrayAsync($url)
    }catch{$feed.retry=$now.AddMinutes(2)}
}
function ConvertTo-ShortJoke([string]$text){
    $text=($text -replace '\s+',' ' -replace ' +([.?!,])','$1' -replace '[\u2018\u2019]',"'").Trim()
    if($text.Length -gt 60 -or $text.Length -lt 12 -or $text -notmatch "^[A-Za-z][A-Za-z ',.!?()-]+$"){return}
    if(($avoid -and $text -match $avoid) -or $text -match '(?i)\b(sex\w*|ass|dick|rape|porn\w*|drunk|dead|boob\w*|hell|damn|butt|genital\w*|nude|poop|racist|drugs?|guns?|shoot\w*|suicid\w*|slur|fuck\w*|shit\w*|bitch|nazi\w*|kill\w*|alcohol|beer|www|https?|join|visit|click|discord|subscribe)\b|[?,;-]$|\.\w+\.'){return}
    if($text -notmatch '[.?!] +[a-z].{1,}' -or $text -match '[?].*[?]'){return}
    if($text -ceq $text.ToUpperInvariant()){$text=$text.ToLowerInvariant()}
    $text=$text.Substring(0,1).ToUpperInvariant()+$text.Substring(1)
    if($text -notmatch '[.!]$' -and $text.Length -lt 60){$text+='.'}
    return $text
}
function Test-JokeTerm([string]$text,[string]$key){
    if(!$key -or !$jokeTerms.ContainsKey($key)){return $false}
    return $text -match ('\b(?:'+$jokeTerms[$key]+')s?\b')
}
function Get-OnlineJoke([string]$previous){
    $script:lookupPending=$false
    $style=[string]$options.Personality
    if(!$style){$style='default'}
    if($style -eq 'shuffle'){
        if(!$script:pendingStyle){$script:pendingStyle=Get-Random -InputObject @($onlineRanks.Keys|Where-Object {$_ -ne $script:confirmedStyle})}
        $style=$script:pendingStyle
    }
    $script:pickedStyle=$style
    $holiday=[string]$activeHoliday.Id
    $requests=@('catalog')
    if($style -eq 'dad' -and $jokeFeed.dad.lines.Count -eq 1 -and $jokeFeed.dad.lines.ContainsKey($previous)){$jokeFeed.dad.lines.Clear()}
    if($style -ne 'default'){$requests+=$style}
    if($holiday){$requests+=$holiday}
    foreach($kind in $requests){
        Read-JokeFeed $kind
        if($jokeFeed[$kind].task){$script:lookupPending=$true}
    }
    # Wait for all relevant searches before allowing a less specific result.
    if($lookupPending){return}
    $matchesByTier=@{both=@{};style=@{};holiday=@{};general=@{}}
    $styleRanks=$onlineRanks[$style]
    $seasonRanks=$holidayRanks[$holiday]
    if($style -eq 'default'){$styleRanks=@($onlineRanks.Values|ForEach-Object {$_}|Sort-Object -Unique)}
    $ranks=@(@($styleRanks)+@($seasonRanks)|Where-Object {$_}|Sort-Object -Unique)
    foreach($rank in $ranks){
        $line=ConvertTo-ShortJoke $jokeFeed.catalog.lines[$rank]
        if(!$line -or $line -eq $previous){continue}
        $inStyle=$style -ne 'default' -and ($rank -in $styleRanks -or (Test-JokeTerm $line $style))
        $inSeason=$holiday -and ($rank -in $seasonRanks -or (Test-JokeTerm $line $holiday))
        $tier=if($inStyle -and $inSeason){'both'}elseif($inStyle){'style'}elseif($inSeason){'holiday'}else{'general'}
        $matchesByTier[$tier][$line]='catalog'
    }
    foreach($kind in $requests){
        if($kind -eq 'catalog'){continue}
        foreach($line in $jokeFeed[$kind].lines.Values){
            if($line -eq $previous){continue}
            $inStyle=$style -eq 'dad' -or (Test-JokeTerm $line $style)
            $inSeason=Test-JokeTerm $line $holiday
            if(!$inStyle -and !$inSeason){continue}
            $tier=if($inStyle -and $inSeason){'both'}elseif($inStyle){'style'}else{'holiday'}
            $matchesByTier[$tier][$line]=$kind
        }
    }
    foreach($tier in 'both','style','holiday','general'){
        $pool=$matchesByTier[$tier]
        if(!$pool.Count){continue}
        $choices=@($pool.Keys)
        if($style -eq 'dad' -and $tier -eq 'style'){
            $direct=@($choices|Where-Object {$pool[$_] -eq 'dad'})
            if($direct.Count){$choices=$direct}
        }
        $unused=@($choices|Where-Object {!$jokeHistory.ContainsKey($_)})
        if(!$unused.Count){
            foreach($item in $choices){$jokeHistory.Remove($item)}
            $unused=$choices
        }
        $line=Get-Random -InputObject $unused
        $script:pickedFeed=$pool[$line]
        $script:pickedMatch=$tier
        return $line
    }
}
function Confirm-OnlineJoke([string]$line){
    $script:confirmedStyle=$pickedStyle;$script:pendingStyle=''
    $styleName=[EhkoStyle]::Find($pickedStyle).Label
    $script:confirmedLookup=switch($pickedMatch){
        'both' {"$styleName + "+$activeHoliday.Label}
        'style' {$styleName}
        'holiday' {$activeHoliday.Label}
        default {'Default'}
    }
    $jokeHistory[$line]=$true
    if($pickedFeed -eq 'dad'){
        $feed=$jokeFeed.dad
        $feed.lines.Remove($line)
        if(!$feed.lines.Count){$feed.retry=[datetime]::MinValue}
    }
}

function Get-StatusPool {
    $script:randomJoke=$false
    $detected=Get-CurrentPool
    if(!$options.AI -or $options.Paused -or $badSettings -or $detected -match '^(play$|idle$|stream(-|$)|video(-|$))'){return $detected}
    if(!$options.RandomJokes){return 'hold'}
    # Generic jokes must never inherit metadata from a previous stream or a private window.
    $script:randomJoke=$true
    $script:watchPage=$false
    $script:recapPage=$script:youtubePlaying=$script:fullscreenGame=$script:matchedLive=$script:topicWindow=$null
    $script:twitchGame=$script:originalHeadline=$script:titleHint=$script:spotTopic=$script:spotExcerpt=$script:readingLabel=''
    $script:chromeSource=$script:chromeTopic=''
    $script:sampleWindow=[IntPtr]::Zero
    return 'random'
}
function Test-StatusWindow {
    if($script:randomJoke){return ($options.RandomJokes -and $options.AI -and !$options.Paused -and !$badSettings)}
    if($script:fullscreenGame){
        [uint32]$currentPid=0
        $null=[PhraseWindow]::GetWindowThreadProcessId($script:sampleWindow,[ref]$currentPid)
        return ($currentPid -eq $script:fullscreenGame.Pid -and [PhraseWindow]::Fullscreen($script:sampleWindow))
    }
    if($script:youtubePlaying){
        $now=[YouTubeInput]::Read()
        return ($options.Titles -and !$options.Paused -and $now -and $now[0] -eq $options.Display -and $now[1] -eq $script:youtubePlaying[1] -and $now[2] -ceq $script:youtubePlaying[2] -and $now[5] -ceq $script:youtubePlaying[5] -and ($specificity -ne 2 -or $now[4] -ceq $script:youtubePlaying[4]))
    }
    if($recapPage){return Test-RecapPage $recapPage}
    return [PhraseWindow]::ActiveOnSelected($script:sampleWindow)
}
$script:emptySince=$null
function Test-EligibleActivity($pool) {
    return ($pool -and $pool -notin 'panel','hold','wander' -and (Test-StatusWindow))
}
function Update-ActivityTimeout([bool]$eligible,[datetime]$now=[datetime]::UtcNow) {
    if($eligible -or !$script:shown -or $options.Paused){
        $script:emptySince=$null
    }elseif($null -eq $script:emptySince){
        $script:emptySince=$now
    }elseif(($now-$script:emptySince).TotalSeconds -ge 300){
        Clear-EhkoActivity
    }
}
function Get-StatusPages([string]$text){
    # Keep words intact and rebalance each remaining section to avoid a tiny last page.
    $rest=$text.Trim()
    while($rest.Length -gt 26){
        $goal=[int][Math]::Ceiling($rest.Length/[Math]::Ceiling($rest.Length/26.0))
        $cut=$rest.LastIndexOf(' ',$goal)
        $next=$rest.IndexOf(' ',$goal)
        if($next -ge 0 -and ($cut -lt 2 -or ($next -le 26 -and ($next-$goal) -le ($goal-$cut)))){$cut=$next}
        if($cut -lt 2 -or $rest.Length-$cut -le 2){break}
        $part=$rest.Substring(0,$cut).TrimEnd()
        $rest=$rest.Substring($cut+1).TrimStart()
        if($part.EndsWith(' |')){$part=$part.Substring(0,$part.Length-2).TrimEnd()}
        if($rest.StartsWith('| ')){$rest=$rest.Substring(2).TrimStart()}
        if($part){$part}
    }
    if($rest){$rest}
}
$script:pageSeconds=5
$script:retrySeconds=0
$script:retryAt=[datetime]::MinValue
function Delay-StatusRetry {
    $script:retrySeconds=[math]::Min(60,[math]::Max($pageSeconds,2*$retrySeconds))
    $script:retryAt=[datetime]::UtcNow.AddSeconds($retrySeconds)
}
function Send-StatusPage([string]$full,[string]$section){
    $nonce=[guid]::NewGuid().ToString()
    $activity=@{details=$full;status_display_type=2;buttons=@(@{label='Download EHKOAI';url='https://www.manicformania.com/'})}
    # Discord replaces the activity on each RPC. Reuse the start across pages and new phrases.
    $activity.type=$presenceSession.type
    if($presenceSession.platform){$activity.name=$presenceSession.platform}
    $activity.timestamps=@{start=$presenceSession.start}
    if($presenceSession.heading){
        $activity.details=$presenceSession.heading
        $activity.state=if($section){$section}else{$full}
        $activity.status_display_type=1
    }elseif($section){
        if($activity.type -eq 3){
            # Keep Watching state stable while the visible details rotate.
            $activity.state=$full
            $activity.details=$section
        }else{
            $activity.state=$section
            $activity.status_display_type=1
        }
    }
    $request=@{cmd='SET_ACTIVITY';nonce=$nonce;args=@{pid=$PID;activity=$activity}}
    Send-Frame 1 ($request | ConvertTo-Json -Depth 6 -Compress)
    do{$reply=Receive-Frame -Activity}until($reply.nonce -eq $nonce)
    if($reply.evt -eq 'ERROR'){
        Delay-StatusRetry
        return $false
    }
    $accepted=($reply.data.details -ceq $activity.details -and $reply.data.status_display_type -eq $activity.status_display_type -and (!$activity.state -or $reply.data.state -ceq $activity.state))
    if($accepted){
        $script:retrySeconds=0
        $script:retryAt=[datetime]::MinValue
    }
    return $accepted
}
function Get-PageSource {
    if($script:randomJoke){return 'random'}
    if($recapPage){return 'stream|'+$recapPage.Channel}
    if($youtubePlaying){return 'yt|'+$youtubePlaying[5]+'|'+$youtubePlaying[2]}
    if($fullscreenGame){return 'game|'+$fullscreenGame.Pid}
    if($script:watchPage){return 'video|'+$script:sampleWindow}
    return 'window|'+$script:sampleWindow
}
# Compose can shorten the game or creator to fit Discord's 128-character limit.
function Remove-StatusLabel([string]$text,[string]$label,[switch]$AllowShort){
    $split=$text.IndexOf(' | ')
    if(!$label -or $split -lt 2 -or $text.Length-$split -lt 5){return $text}
    $first=$text.Substring(0,$split)
    if($first -ceq $label -or ($AllowShort -and $first.EndsWith('…') -and $label.StartsWith($first.Substring(0,$split-1),[StringComparison]::Ordinal))){
        return $text.Substring($split+3)
    }
    return $text
}
function Get-StatusLayout([string]$text){
    $layout=@{heading='';body=$text}
    if($specificity -ne 2){return $layout}
    if($recapPage){
        $channel=$recapPage.Channel -replace '^kick\.',''
        $body=Remove-StatusLabel $text $channel
        # A quiet shared stream may have no prefix. Do not send an old prefix after sharing stops.
        if(![EhkoRecap]::Sharing($recapPage.Channel)){
            if($body -cne $text -or $recapPage.Kick){return $null}
            return $layout
        }
        if($channel.Length -lt 2){return $layout}
        $layout.heading=$channel
        $layout.body=$body
        $gameLabel=[EhkoRecap]::SafeGame($twitchGame)
        if($gameLabel -and ($channel.Length+3+$gameLabel.Length) -le 128){
            $layout.heading+=' | '+$gameLabel
            $layout.body=Remove-StatusLabel $body $gameLabel -AllowShort
        }
    }elseif($youtubePlaying){
        $author=[YouTubeInput]::SafeChannel($youtubePlaying[4])
        $layout.body=Remove-StatusLabel $text $author -AllowShort
        if($layout.body -cne $text){
            $layout.heading=$author
            if($matchedLive.game -and ($author.Length+3+$matchedLive.game.Length) -le 128){
                $layout.heading+=' | '+$matchedLive.game
                $layout.body=Remove-StatusLabel $layout.body $matchedLive.game -AllowShort
            }
        }
    }
    return $layout
}
function Start-StatusPages([string]$text){
    if([datetime]::UtcNow -lt $retryAt){return $false}
    $key=Get-PageSource
    if($youtubePlaying -and $youtubePlaying[5]){$key='yt|'+$youtubePlaying[5]}
    if(!$script:presenceSession -or $script:presenceSession.key -cne $key){
        $kind=if($recapPage -or $youtubePlaying -or $script:watchPage){3}else{0}
        $platform=if($recapPage.Kick){'Kick'}elseif($recapPage){'Twitch'}elseif($kind -eq 3){'YouTube'}
        $script:presenceSession=@{key=$key;type=$kind;platform=$platform;start=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()}
    }
    $script:roll=$null
    $layout=Get-StatusLayout $text
    if(!$layout){return $false}
    $presenceSession.heading=$layout.heading
    $text=$layout.body
    if($options.Rolling -and $text.Length -gt 26){
        $pages=@(Get-StatusPages $text)
        if($pages.Count -gt 1 -and !@($pages|Where-Object {$_.Length -lt 2}).Count -and (Send-StatusPage $text $pages[0])){
            $script:roll=@{pages=$pages;index=0;source=(Get-PageSource);next=[datetime]::UtcNow.AddSeconds($pageSeconds)}
            return $true
        }
    }
    if([datetime]::UtcNow -lt $retryAt){return $false}
    $ok=Send-StatusPage $text ''
    if(!$ok -and [datetime]::UtcNow -ge $retryAt){Delay-StatusRetry}
    return $ok
}
function Step-StatusPages {
    if(!$roll -or !$shown -or [datetime]::UtcNow -lt $roll.next){return}
    if(!$options.Rolling -or $options.Paused -or $badSettings -or $emptySince -or
       ($sharedPage -and ![EhkoRecap]::Sharing($sharedPage.Channel)) -or
       (Get-PageSource) -cne $roll.source -or !(Test-StatusWindow) -or (Sync-EhkoSettings)){
        $script:roll=$null;return
    }
    $index=($roll.index+1)%$roll.pages.Count
    if(!(Send-StatusPage $shown $roll.pages[$index])){
        # Keep the last confirmed index. Recheck the source and privacy before retrying.
        if([datetime]::UtcNow -ge $retryAt){Delay-StatusRetry}
        $roll.next=$retryAt
        return
    }
    $roll.index=$index
    $roll.next=[datetime]::UtcNow.AddSeconds($pageSeconds)
}
function Clear-EhkoActivity {
    $script:roll=$null
    $nonce=[guid]::NewGuid().ToString()
    $clear=@{cmd='SET_ACTIVITY';nonce=$nonce;args=@{pid=$PID;activity=$null}}
    Send-Frame 1 ($clear | ConvertTo-Json -Depth 5 -Compress)
    do { $reply=Receive-Frame } until ($reply.nonce -eq $nonce)
    if($reply.evt -eq 'ERROR'){throw 'Discord could not clear activity'}
    $script:presenceSession=$null
    $script:topicWindow=$null
    $script:emptySince=$null
    $script:shown=''
    $script:shownSource=''
    $script:kickInputs=''
    $script:confirmedModel=''
    $script:shownMatch=$null
    $script:confirmedChrome=''
    $script:lastSeen=0
    $script:sharedPage=$null
    Publish-EhkoState
}
function Get-PagePool($window,[switch]$TwitchOnly) {
    if (!$options.Titles -or !(Test-BrowserAvailable $window)) { return 'hold' }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try{return Read-VerifiedPool $window -TwitchOnly:$TwitchOnly}
    finally{
        if($script:browserBackoff.Count -gt 32){$script:browserBackoff.Clear()}
        if($clock.ElapsedMilliseconds -gt 1200){$script:browserBackoff[$window]=[datetime]::UtcNow.AddSeconds(30)}
    }
}
function Read-VerifiedPool($window,[switch]$TwitchOnly) {
    try {
        if ($TwitchOnly){if(![PhraseWindow]::TwitchWindow($window)){return 'hold'}}
        elseif (![PhraseWindow]::ActiveOnSelected($window)) { return 'hold' }
        if (-not ('System.Windows.Automation.AutomationElement' -as [type])) { Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes }
        $ae = [System.Windows.Automation.AutomationElement]
        $pc = [System.Windows.Automation.PropertyCondition]
        $scope = [System.Windows.Automation.TreeScope]::Descendants
        $root = $ae::FromHandle($window)
        $visible = $pc::new($ae::IsOffscreenProperty,$false)
        $docType = $pc::new($ae::ControlTypeProperty,[System.Windows.Automation.ControlType]::Document)
        $doc = $root.FindFirst($scope,[System.Windows.Automation.AndCondition]::new($docType,$visible))
        if (!$doc -or $doc.Current.IsPassword) { return 'hold' }
        $pattern = $doc.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        $address = $pattern.Current.Value
        $site = Get-SitePool $address
        if ($site -eq 'wander' -or ($TwitchOnly -and $site -ne 'twitch') -or (!$TwitchOnly -and $window -ne [PhraseWindow]::GetForegroundWindow())) { return 'hold' }
        if ($root.Current.Name -match 'InPrivate|Incognito|Private Browsing') { return 'hold' }
        if ($site -eq 'twitch') {
            $channel=([uri]$address).AbsolutePath.Trim('/')
            $result=Get-TwitchPool $doc $visible $scope $channel
            if ($pattern.Current.Value -cne $address) { return 'hold' }
            if($result -like 'stream*'){
                $tab=Get-VerifiedTab $root $channel
                $script:recapPage=@{Channel=$channel;Window=$window;Pattern=$pattern;Address=$address;Root=$root;Tab=$tab;Game=$script:twitchGame}
                if(!(Test-RecapPage $script:recapPage)){$script:recapPage=$null;return 'hold'}
                $script:sampleWindow=$window
                $script:twitchTabs=@($script:recapPage)+@($script:twitchTabs | Where-Object {$_ -and $_.Channel -ne $channel} | Select-Object -First 9)
            }
            return $result
        }
        $title = $doc.Current.Name
        if ($site -in 'video','live') {
            if($script:youtubeConnected -and $address -match '^https://www\.youtube\.com/'){return 'hold'}
            $excerptSource=$title
            $windowTitle = $root.Current.Name
            if ($windowTitle -match 'InPrivate|Incognito|Private Browsing') { return 'hold' }
            if ($windowTitle -match '^(.*?)\s+[-\u2013\u2014]\s+YouTube\b') {
                $windowHeadline=$Matches[1]
                if(!$excerptSource -or $excerptSource -match '^(?:\(\d+\)\s*)?YouTube$'){$excerptSource=$windowHeadline}
                $title = $title + ' ' + $windowHeadline
            }
            if ($window -ne [PhraseWindow]::GetForegroundWindow() -or $pattern.Current.Value -cne $address) { return 'hold' }
            if ((Get-TopicPool video $title '') -eq 'wander' -or $title -match '18\s*\+|onlyfans|nudity|erotic|sexual|adult only|casino|gambling') {return 'hold'}
            $script:watchPage=$true
            Set-EhkoExcerpt $excerptSource
            if ($aiReady) { Set-EhkoHint $title }
            if ($site -eq 'live' -or $title -match '(?i)\blive\s*stream(?:ing)?\b|^\s*(?:\(\d+\)\s*)?(?:\x5bLIVE\x5d|LIVE\s*[:|-]|\uD83D\uDD34)|\|\s*live\b') {
                return Get-StreamPool $title
            }
            return Get-TopicPool video $title ''
        }
        if ((Get-TopicPool $site $title '') -eq 'wander') { return 'hold' }
        $isHeading = $pc::new($ae::LocalizedControlTypeProperty,'heading')
        $item = $doc.FindFirst($scope,[System.Windows.Automation.AndCondition]::new($isHeading,$visible))
        $heading = ''
        if ($item -and !$item.Current.IsPassword -and $pattern.Current.Value -ceq $address) { $heading = $item.Current.Name }
        if ($window -ne [PhraseWindow]::GetForegroundWindow() -or $pattern.Current.Value -cne $address) { return 'hold' }
        $pagePool=Get-TopicPool $site $title $heading
        if ($script:specificity -eq 2 -and $pagePool -ne 'wander') {
            $matched=Get-VideoPool "$title $heading"
            if ($matched -like 'video-*') { $script:readingLabel=$matched.Substring(6) }
        }
        if ($aiReady -and $pagePool -ne 'wander') { Set-EhkoHint "$title $heading" }
        return $pagePool
    } catch { return 'hold' }
}
function Get-BackgroundStream {
    if(!$options.Titles){$script:twitchTabs=@();return}
    $windows=@([PhraseWindow]::TwitchCandidates())
    $front=[PhraseWindow]::GetForegroundWindow()
    if($windows -contains $front){$windows=@($front)+@($windows|Where-Object {$_ -ne $front})}
    foreach($w in $windows){
        $script:twitchGame=''
        $pool=Get-PagePool $w -TwitchOnly
        if($pool -like 'stream*'){return $pool}
    }
    $script:twitchTabs=@($script:twitchTabs | Where-Object {$_ -and (Test-RecapPage $_)})
    foreach($page in $script:twitchTabs){
        # A selected but excluded title must never be revived from the cached tab.
        if(!$page.Tab -and ![PhraseWindow]::Minimized($page.Window)){continue}
        try{
            if(![PhraseWindow]::Minimized($page.Window) -and $page.Tab.GetCurrentPropertyValue([System.Windows.Automation.SelectionItemPattern]::IsSelectedProperty) -ne $false){continue}
        }catch{continue}
        $script:sampleWindow=$page.Window
        $script:recapPage=$page
        $game=[EhkoRecap]::Game($page.Channel)
        if(!$game){$game=$page.Game}
        $script:twitchGame=''
        if($game){return Get-TwitchGamePool $game}
        return 'stream'
    }
}
# Match public live channel names exactly, apart from case. Never merge an ordinary upload.
function Get-MatchedLive($video,[string]$stream){
    if(!$video -or $video[1] -ne '1' -or !$video[5] -or $video[0] -ne $options.Display -or
       $specificity -lt 1 -or !$options.Titles -or $options.Paused -or $badSettings){return}
    $name=([string]$video[4]).ToLowerInvariant()
    if($name -notmatch '^[a-z0-9_]{1,25}$' -or ($stream -and ($stream -replace '^kick\.','') -ne $name)){return}
    $games=@()
    $parts=@()
    $shared=0
    foreach($login in $name,("kick."+$name)){
        if(![EhkoRecap]::Sharing($login)){continue}
        $shared++
        $game=[EhkoRecap]::Game($login)
        if($game -and $game -notin $games -and (!$avoid -or $game -notmatch $avoid)){$games+=$game}
        $code=[EhkoRecap]::Read($login)
        if($code -lt 0){continue}
        $label=if($login -eq $name){'Twitch'}else{'Kick'}
        $hint=[EhkoRecap]::Hints($login,$code).Split(',')[0]
        if(!$hint -or ($avoid -and $hint -match $avoid)){$hint=[EhkoRecap]::Lead($code)}
        if($hint){$parts+="$label chat: $hint."}
    }
    $game=if($games.Count -eq 1){$games[0]}else{''}
    if($shared -lt 2){$parts=@()}
    elseif($video.Count -ge 8 -and $video[7] -cmatch '^[a-z ]{3,40}$' -and (!$avoid -or $video[7] -notmatch $avoid)){
        $parts+='YouTube chat: '+$video[7]+'.'
    }
    if(!$game -and !$parts.Count){return}
    $context=$parts -join ' '
    if($game){$context="Game: $game. "+$context}
    return @{game=$game;combined=($shared -eq 2);context=$context;key=($name+'|'+$video[5]+'|'+$shared+'|'+$context);name=$name;video=$video[5];mode=$specificity}
}
function Sync-MatchedLive {
    $script:matchedLive=$null
    if(!$recapPage -and !$youtubePlaying){return}
    $script:matchedLive=Get-MatchedLive ([YouTubeInput]::Read()) $recapPage.Channel
    if($youtubePlaying -and $matchedLive.video -cne $youtubePlaying[5]){$script:matchedLive=$null}
}
function Test-MatchedLive {
    if(!$script:shownMatch){return $true}
    $current=Get-MatchedLive ([YouTubeInput]::Read()) $shownMatch.name
    return ($current -and $current.video -ceq $shownMatch.video -and $specificity -eq $shownMatch.mode -and
        $current.game -eq $shownMatch.game -and (!$shownMatch.combined -or [YouTubeInput]::SharedLive($shownMatch.name)))
}
# Keep screened generation inputs stable while the dashboard follows live signals.
function Get-GenerationTopics([int]$code,[datetime]$now=[datetime]::UtcNow){
    $channel=$recapPage.Channel
    $videoId=if($youtubePlaying){$youtubePlaying[5]}
    $shared=$channel -and [EhkoRecap]::Sharing($channel)
    $scope=@($channel,$videoId,$specificity,$options.Display,$twitchGame,$shared,($code -ge 0),
        $chromeSource,[bool]$chromeTopic,$matchedLive.name,$matchedLive.video,$matchedLive.combined,$matchedLive.game) -join '|'
    $hold=$options.AI -and ($shared -or $videoId) -and ($code -ge 0 -or $chromeTopic -or $matchedLive)
    if($hold -and $topicWindow.scope -ceq $scope -and $now -lt $topicWindow.until){return $topicWindow}
    $subject=''
    if($code -ge 0 -and $specificity -gt 0){
        $first=[EhkoRecap]::Hints($channel,$code).Split(',')[0]
        if($first -and $avoid -and $first -notmatch $avoid){$subject=$first}
    }
    $current=@{scope=$scope;until=$now.AddMinutes(2);code=$code;subject=$subject;caption=$chromeTopic;source=$chromeSource;feeds=$matchedLive}
    $script:topicWindow=if($hold){$current}
    return $current
}
function Sync-ChromeTopic {
    $script:chromeTopic=$script:chromeSource=''
    if(!('ChromeCaption' -as [type])){return}
    $id=''
    if($options.ChromeCC -and $options.AI -and $options.Titles -and !$options.Paused -and !$badSettings -and $specificity -gt 0){
        if($recapPage -and !$recapPage.Embedded -and [EhkoRecap]::Sharing($recapPage.Channel)){
            if($recapPage.Kick){
                $playing=[KickView]::Read($options.Display)
                if($playing -and ('kick.'+$playing[1]) -ceq $recapPage.Channel){$id=$recapPage.Channel}
            }else{$id=$recapPage.Channel}
        }elseif($youtubePlaying -and $youtubePlaying[5]){
            $id='yt:'+$youtubePlaying[5]
        }
    }
    if(!$id){[ChromeCaption]::Clear();return}
    $script:chromeSource=$id
    $topic=[ChromeCaption]::Read($id)
    if($topic -and $topic -notmatch $avoid){$script:chromeTopic=$topic}
}
function Get-KickPool($view){
    if(!$view){return}
    $channel='kick.'+$view[1]
    if(![EhkoRecap]::Sharing($channel)){return}
    $script:recapPage=@{Kick=$true;Channel=$channel;Window=[intptr]::Zero}
    $game=[EhkoRecap]::Game($channel)
    if($game){return Get-TwitchGamePool $game}
    return 'stream'
}
function Get-ActiveProcessPool($window){
    if(![PhraseWindow]::ActiveOnSelected($window)){return 'hold'}
    [uint32]$owner=0
    $null=[PhraseWindow]::GetWindowThreadProcessId($window,[ref]$owner)
    if(!$owner){return 'hold'}
    $process=[Diagnostics.Process]::GetProcessById($owner)
    try{
        if($process.ProcessName -eq 'EHKOAI'){return 'panel'}
        return Get-Pool $process.ProcessName
    }finally{$process.Dispose()}
}
function Get-PreferredPool([string]$kind){
    if($kind -eq 'G'){
        if($specificity -gt 0 -and $options.Titles -and $options.AI -and !$options.GamePause -and $aiReady -and ('GameContext' -as [type])){
            $front=[PhraseWindow]::GetForegroundWindow()
            if([PhraseWindow]::Fullscreen($front)){
                try{
                    [uint32]$gamePid=0
                    $null=[PhraseWindow]::GetWindowThreadProcessId($front,[ref]$gamePid)
                    $gp=[Diagnostics.Process]::GetProcessById($gamePid)
                    try{$found=[GameContext]::Playing($gp.MainModule.FileName)}finally{$gp.Dispose()}
                    if($null -ne $found){
                        if($found.Length -eq 0){return 'hold'}
                        $safe=[EhkoRecap]::SafeGame($found[0])
                        if($safe -and $safe -notmatch $avoid){
                            $script:fullscreenGame=@{Name=$safe;Summary=$found[1];Pid=$gamePid}
                            $script:sampleWindow=$front
                            if($safe -eq 'Revolution Idle'){return 'idle'}
                            return 'play'
                        }
                    }
                }catch{}
            }
        }
        $front=[PhraseWindow]::GetForegroundWindow()
        $pool=Get-ActiveProcessPool $front
        if($pool -in 'play','idle'){$script:sampleWindow=$front;return $pool}
        return
    }
    if($kind -eq 'T'){
        if($options.Titles){
            $live=[CaptionSignal]::Read()
            if($live -and [EhkoRecap]::Sharing($live[0])){
                $script:sampleWindow=[intptr]([long]$live[1])
                $script:recapPage=@{Embedded=$true;Window=$script:sampleWindow;Channel=$live[0]}
                $game=[EhkoRecap]::Game($live[0])
                if($game){return Get-TwitchGamePool $game}
                return 'stream'
            }
        }
        return Get-BackgroundStream
    }
    if(!$options.Titles){return}
    if($kind -eq 'K'){return Get-KickPool ([KickView]::Read($options.Display))}
    if($kind -eq 'Y'){
        $yt=[YouTubeInput]::Read()
        $script:youtubeConnected=($null -ne $yt)
        if($yt -and $yt[0] -eq $options.Display -and $yt[2]){
            $script:youtubePlaying=$yt
            return Get-YouTubePool $yt
        }
        # Without the extension, rank a verified foreground YouTube page here too.
        $front=[PhraseWindow]::GetForegroundWindow()
        if(!$yt -and (Get-ActiveProcessPool $front) -eq 'wander' -and ![PhraseWindow]::TwitchWindow($front)){
            $script:sampleWindow=$front
            $pool=Get-PagePool $front
            if($script:watchPage){return $pool}
        }
    }
}
function Get-CurrentPool {
    $script:youtubeConnected=$false
    $order=if($options.Priority){$options.Priority}else{'GKTYR'}
    # Keep the foreground browser fallback last for pages without a playback signal.
    foreach($kind in ($order+'F').ToCharArray()){
        $script:sampleWindow=[IntPtr]::Zero
        $script:twitchGame=$script:originalHeadline=$script:titleHint=$script:spotExcerpt=$script:readingLabel=''
        $script:spotTerms=@{}
        $script:recapPage=$script:fullscreenGame=$script:youtubePlaying=$null
        $script:watchPage=$false
        try{
            if($kind -eq 'F'){
                $script:sampleWindow=[PhraseWindow]::GetForegroundWindow()
                $pool=Get-ActiveProcessPool $script:sampleWindow
                if($pool -eq 'wander'){return Get-PagePool $script:sampleWindow}
                return $pool
            }
            if($kind -eq 'R'){
                if($options.RandomJokes -and $options.AI -and !$options.Paused -and !$badSettings){return 'random'}
                continue
            }
            $candidate=Get-PreferredPool $kind
            if($candidate -and $candidate -notin 'hold','wander','panel'){return $candidate}
        }catch{continue}
    }
    return 'hold'
}
function Send-Frame([int]$op, [string]$json) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $writer.Write($op)
    $writer.Write([int]$bytes.Length)
    $writer.Write($bytes)
    $writer.Flush()
}
function Receive-Frame([switch]$Activity) {
    while ($true) {
        $op = $reader.ReadInt32()
        $size = $reader.ReadInt32()
        if ($size -lt 0 -or $size -gt 1048576) { throw 'Invalid frame' }
        $json = [Text.Encoding]::UTF8.GetString($reader.ReadBytes($size))
        if ($op -eq 3) { Send-Frame 4 $json; continue }
        if ($op -eq 4) { continue }
        $reply = $json | ConvertFrom-Json
        if ($op -eq 2 -or (!$Activity -and $reply.evt -eq 'ERROR')) { throw 'Discord rejected the request. Check the Application ID.' }
        return $reply
    }
}
$last = ''
if ($Preview) { return }
if (!$AppId) { $AppId = Read-Host 'Public Discord Application ID' }
if ($AppId -notmatch '^[0-9]{15,22}$') { throw 'Enter the numeric Application ID only.' }
. "$PSScriptRoot\Control.ps1"
$aiReady=$false
$aiModuleLoaded=$false
$source=''
try {
    . "$PSScriptRoot\LocalAI.ps1"
    Initialize-Ehko
    $aiModuleLoaded=$true
    Write-Output ("EHKOAI 2.0 local model ready: " + $aiReady)
} catch { $aiReady=$false }
[void](Sync-EhkoSettings)
Publish-EhkoState
$checkUntil = [datetime]::UtcNow.AddMinutes(2)

while ($true) {
    $pipe = $null
    try {
        foreach ($i in 0..9) {
            $pipe = [IO.Pipes.NamedPipeClientStream]::new('.', "discord-ipc-$i", [IO.Pipes.PipeDirection]::InOut)
            try { $pipe.Connect(150); break } catch { $pipe.Dispose(); $pipe = $null }
        }
        if (!$pipe) { throw 'Open Discord desktop.' }
        $writer = [IO.BinaryWriter]::new($pipe)
        $reader = [IO.BinaryReader]::new($pipe)
        Send-Frame 0 (@{v=1;client_id=$AppId} | ConvertTo-Json -Compress)
        if ((Receive-Frame).evt -ne 'READY') { throw 'Discord was not ready.' }
        while ($true) {
            $script:titleHint=''
            $script:originalHeadline=''
            $script:spotTerms=@{}
            $script:spotExcerpt=''
            $script:readingLabel=''
            $script:spotTopic=''
            [void](Sync-EhkoSettings)
            if($sharedPage -and ($badSettings -or $options.Paused -or !$options.Titles -or $specificity -ne $sharedMode -or
                ![EhkoRecap]::Sharing($sharedPage.Channel))){
                Clear-EhkoActivity
            }
            if($shownMatch -and !(Test-MatchedLive)){Clear-EhkoActivity}
            if ($badSettings -or $options.Paused) {
                Update-ActivityTimeout $false
                Wait-ForControl 2; continue
            }
            $pool = Get-StatusPool
            $eligible=Test-EligibleActivity $pool
            if(!$eligible){$script:topicWindow=$null;Update-ActivityTimeout $false}
            if ($pool -eq 'panel') { $engineState='Panel in focus'; Wait-ForControl 2; continue }
            if ($CheckFirstUpdate) {
                Write-Output ("Title topic matched: " + ($pool -like 'video-*' -or $pool -like 'stream-*'))
                Write-Output ("Stream detected: " + ($pool -like 'stream*'))
                Write-Output ("Page skipped: " + ($pool -in 'hold','wander'))
                if ($pool -like 'stream*' -or [datetime]::UtcNow -gt $checkUntil) { $CheckFirstUpdate = $false }
            }
            if (!$eligible) {
                $script:originalHeadline=''
                $script:titleHint=''
                $engineState=if($script:sampleWindow -eq [IntPtr]::Zero){'Waiting for display'}else{'Privacy hold'}
                Wait-ForControl 3
                continue
            }
            if([datetime]::UtcNow -lt $retryAt){
                Wait-ForControl ([math]::Min(2.0,($retryAt-[datetime]::UtcNow).TotalSeconds))
                continue
            }
            $source=''
            if (Sync-EhkoSettings) {continue}
            $gameBlocked=$options.AI -and $aiReady -and $options.GamePause -and ($pool -in 'play','idle' -or [EhkoCpu]::GameRunning() -or [EhkoCpu]::BusyWindow())
            $pool=Resolve-EhkoPool $pool
            if($script:fullscreenGame -and $specificity -eq 2){$script:spotTopic=$script:fullscreenGame.Name}
            if($recapPage -and $specificity -gt 0){$script:spotTopic=$twitchGame}
            $theme=if($recapPage){[EhkoRecap]::Read($recapPage.Channel)}else{-1}
            Sync-ChromeTopic
            Sync-MatchedLive
            $topics=Get-GenerationTopics $theme
            $theme=$topics.code
            $matchedLive=$topics.feeds
            $chromeInput=$topics.caption
            $captionTopic=if($recapPage){$chromeInput}else{''}
            $preferAI=$options.AI -and !$gameBlocked
            $script:ytCue=''
            $script:waitingForGame=$false
            $phrase='';$joke=''
            if($randomJoke -and $preferAI){
                if($batch -and $aiModuleLoaded){Stop-EhkoBatch}
                $source='onlineJoke'
                try{$phrase=Get-OnlineJoke $last}catch{$phrase=''}
            }elseif($theme -ge 0){
                $script:generatedTopic=''
                $named=$topics.subject
                if($aiModuleLoaded -and $preferAI){
                    try{$joke=Select-EhkoPhrase 'stream' $last $theme -Clues $named -Game $twitchGame -Caption $captionTopic -Topics $topics -DeliveryChannel $recapPage.Channel}catch{$joke=''}
                }
                if($joke -and $source -eq 'local'){
                    $phrase=[EhkoRecap]::Compose($recapPage.Channel,$specificity,$theme,$twitchGame,$joke)
                    $source='recapAI'
                }
            }elseif ($aiModuleLoaded -and $preferAI) {
                try { $phrase=Select-EhkoPhrase $pool $last -Game $twitchGame -Caption $captionTopic -Topics $topics } catch { $phrase='' }
            }
            if(!$randomJoke -and $theme -lt 0 -and $phrase){
                $candidate=$phrase
                if($recapPage -and $specificity -gt 0 -and $twitchGame){
                    if($phrase.IndexOf($twitchGame,[StringComparison]::OrdinalIgnoreCase) -lt 0){$phrase="$twitchGame | $phrase"}
                }else{$phrase=Format-EhkoPhrase $phrase}
                if($phrase.Length -gt 128 -or !$phrase.Contains($candidate)){$source='';$phrase=''}
            }
            if(!$phrase -or $phrase -eq $last -or $source -notin 'local','recapAI','onlineJoke'){
                $script:titleHint='';$script:originalHeadline=''
                $engineState=if(!$options.AI){'Updates off'}elseif($gameBlocked){'Game pause'}elseif($randomJoke){'Waiting for online joke'}elseif(!$aiReady){'AI unavailable'}else{'Waiting for AI'}
                Update-ActivityTimeout $false
                $poll=if($randomJoke -and $lookupPending){1.0}elseif($script:waitingForGame){2.0}else{12.0}
                if(!$batch -and $nextRun -gt [datetime]::UtcNow){
                    $poll=[Math]::Min($poll,[Math]::Max(0.5,($nextRun-[datetime]::UtcNow).TotalSeconds))
                }
                Wait-ForControl $poll -WakeOnAI
                continue
            }
            if($recapPage.Kick -and $theme -lt 0 -and $specificity -eq 2){
                $prefix=$recapPage.Channel.Substring(5)+' | '
                if(($prefix.Length+$phrase.Length) -le 128){$phrase=$prefix+$phrase}
            }
            $script:titleHint=''
            $script:originalHeadline=''
            if ((Sync-EhkoSettings) -or !(Test-StatusWindow)) {
                if ($aiModuleLoaded) { Stop-EhkoBatch }
                $engineState="Waiting for display"
                Wait-ForControl 2
                continue
            }
            if($theme -ge 0 -and (![EhkoRecap]::Sharing($recapPage.Channel) -or [EhkoRecap]::Read($recapPage.Channel) -lt 0)){
                $script:topicWindow=$null;Wait-ForControl 1;continue
            }
            if($gameInput -and !$gameInput.caption){$chromeInput=$captionTopic=''}
            if($chromeInput -and $source -in 'local','recapAI'){
                Sync-ChromeTopic
                if(!$chromeTopic -or $topics.source -cne $chromeSource -or ![ChromeCaption]::Verify($chromeSource,$chromeTopic)){Wait-ForControl 1;continue}
            }
            if($matchedLive){
                $fresh=Get-MatchedLive ([YouTubeInput]::Read()) $recapPage.Channel
                if(!$fresh -or $fresh.video -cne $matchedLive.video -or $fresh.name -cne $matchedLive.name -or $fresh.game -cne $matchedLive.game -or $fresh.combined -ne $matchedLive.combined){Wait-ForControl 1;continue}
            }
            if([datetime]::UtcNow -ge $topics.until){continue}
            $confirmed=Start-StatusPages $phrase
            Write-Output ('{0:O} Activity accepted. Phrase display confirmed: {1}. Source: {2}' -f [DateTime]::UtcNow,$confirmed,$source)
            if ($confirmed) {
                Update-ActivityTimeout $true
                $script:shownMatch=$matchedLive
                $refill=$false
                if($source -eq 'recapAI' -and $script:pendingSlot){
                    Confirm-EhkoJoke $joke
                    $refill=(!$batch -and (Get-EhkoQueued) -le (Get-EhkoRefillLevel))
                }
                $videoRefill=$false
                if($script:youtubePlaying -and $source -eq 'local' -and $script:pendingSlot){
                    Confirm-EhkoJoke $candidate
                    $videoRefill=(!$batch -and (Get-EhkoQueued) -le (Get-EhkoRefillLevel))
                }
                $last=$phrase
                if(($recapPage -and $presenceSession.heading) -or $recapPage.Kick -or $theme -ge 0 -or ($captionTopic -and $source -eq 'local')){$script:sharedPage=@{Channel=$recapPage.Channel};$script:sharedMode=$specificity}
                else{$script:sharedPage=$null}
                $sentCount++
                if($randomJoke){Confirm-OnlineJoke $phrase}else{$aiCount++}
                $shownSource=if($randomJoke){if($pickedFeed -eq 'catalog'){'jokeOnline'}else{'dadOnline'}}elseif($theme -ge 0){$source+':'+$recapPage.Channel.ToLowerInvariant()+':'+(($theme -shr 8) -band 3)}else{$source}
                if($recapPage.Kick -and $theme -lt 0){$shownSource='kickAI'}
                if($recapPage.Kick -and $captionTopic -and $source -eq 'recapAI'){$shownSource=$shownSource.Replace('recapAI:','recapAICC:')}
                if($recapPage.Kick -and $captionTopic -and $source -eq 'local'){$shownSource='kickCC'}
                if($script:youtubePlaying){$shownSource=if($script:ytCue){'youtubeCC'}else{'youtubeAI'}}
                if($source -eq 'recapAI' -and $generatedMood -and $specificity -gt 0){$shownSource+=':'+$generatedMood}
                # Snapshot only after Discord accepts. Delivery keys hold the reaction
                # and caption stable, but mood and style can drift while generating.
                $script:kickInputs=''
                $script:confirmedChrome=if($chromeInput -and $source -in 'local','recapAI'){$chromeInput}else{''}
                $script:confirmedModel=if($source -eq 'recapAI' -and $script:usedAdapter){'adapter'}else{''}
                if($recapPage.Kick -and $source -in 'local','recapAI' -and $specificity -gt 0){
                    $subject=if($source -eq 'recapAI'){$script:kickSubject}else{''}
                    $script:kickInputs=@($recapPage.Channel,$captionTopic,$theme,$subject) -join '|'
                }
                $shown=$phrase
                $lastSeen=[DateTime]::UtcNow.Ticks
                $engineState='Connected'
                if($videoRefill -and !$chromeInput -and (Test-StatusWindow)){
                    try{
                        Set-EhkoHint $script:youtubePlaying[2]
                        $null=Select-EhkoPhrase -RefillOnly $pool $last
                    }catch{}finally{$script:titleHint='';$script:originalHeadline=''}
                }
                if($refill -and $options.Groq -and $groqWait -le [datetime]::UtcNow.Ticks -and !$chromeInput -and !$recapPage.Kick -and [EhkoRecap]::Read($recapPage.Channel) -eq $theme){
                    # Start a refill during the display interval. The next send rechecks the live context.
                    try{$null=Select-EhkoPhrase -RefillOnly 'stream' $last $theme -Clues $named -Game $twitchGame -Caption $captionTopic -Topics $topics -DeliveryChannel $recapPage.Channel}catch{}
                }
            }else{
                $engineState='Not confirmed'
                if([datetime]::UtcNow -lt $retryAt){continue}
            }
            Wait-ForControl $intervalSeconds -WatchActivity
        }
    } catch { $engineState="Waiting for Discord"; Write-Warning "Activity unavailable. Retrying." }
    finally { if ($pipe) { $pipe.Dispose() }; if ($aiModuleLoaded) { Stop-EhkoBatch } }
    Wait-ForControl 15
}
