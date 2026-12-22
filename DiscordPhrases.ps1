param([string]$AppId, [switch]$Preview, [switch]$CheckFirstUpdate)
$ErrorActionPreference = 'Stop'
$phrases = @{}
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
function Get-StreamEventLine($eventName){
    switch($eventName){
        'chat surge' {'Chat just found the fast-forward button.'}
        'reaction wave' {'Chat is speaking fluent reactions.'}
        'viewer milestone' {'Another viewer milestone. Time for more chairs.'}
        'category change' {'New category, same front-row seat.'}
    }
}
function Get-AiGraceRemaining([bool]$enabled,[bool]$hasLine,[double]$elapsed,[double]$limit=60.0){
    if(!$enabled -or $hasLine){return 0.0}
    return [Math]::Max(0.0,$limit-$elapsed)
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
    if($formatted.Length -gt 128){return "Apparently $script:spotTopic has become my entire afternoon"}
    return $formatted
}
function Get-Pool([string]$processName) {
    switch -Regex ($processName) {
        '^(code|codex|cursor|devenv|notepad\+\+|rider64|idea64)$' { return 'code' }
        '^revolution[ _-]?idle$' { return 'idle' }
        '^(chrome|msedge|firefox|brave|opera|vivaldi|arc|zen|waterfox|librewolf|thorium|chromium|browser|duckduckgo|floorp|whale)$' { return 'wander' }
        '^(notepad|winword|excel|powerpnt|blender|photoshop|illustrator|krita|figma|unity|godot|obs64|resolve|fl64)$' { return 'make' }
        '^(steam|robloxplayerbeta|minecraft|cs2|eldenring|terraria|stardew valley|fortniteclient-win64-shipping|rocketleague|balatro|overwatch|valorant-win64-shipping|gta5)$' { return 'play' }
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
$phrases['video-gaming'] = @'
Studying the boss fight from a safe distance
Learning combos I'll forget under pressure
Watching someone else beat the tutorial
Taking notes for my next respawn
I brought a snack to the discussion about respawn timers
Opening a one-person debate about save points
The urge to land that combo is winning
Coffee in hand, controller drift on the agenda
My best guess about stealth missions has been humbled
Negotiating with my attention span to find the last collectible
Updating my wildly inaccurate mental model of side quests
Today I learned there's a wrong way to think about loot tables
Giving myself partial credit for trying to dodge the obvious trap
Adding ranked matches to my trivia-night arsenal
Giving frame rates a suspiciously thorough second look
My imaginary coach says I can beat the tutorial
The tiny details of speedrun routes have my full attention
I blinked and now I have opinions on boss fights
I could save before the boss in theory. Heavy emphasis on theory.
Today's detour involves inventory space
Putting the rest of the world on hold for critical hits
Getting dangerously close to knowing how to remember the controls
Taking a scenic detour through respawn timers
Apparently save points can fill an entire afternoon
I'd like to land that combo before the next ice age
Happily losing track of time over controller drift
One quick look at stealth missions, three hours ago
Today's stretch goal is to find the last collectible
Unexpectedly invested in the finer points of side quests
My calendar did not account for loot tables
My backup plan is to dodge the obvious trap tomorrow
There goes my plan to spend less time on ranked matches
Spending my last two brain cells on frame rates
Step two is to beat the tutorial. Still looking for step one.
Taking speedrun routes far too seriously for a hobby
Asking the big questions about boss fights
This might be the day I finally save before the boss
I didn't expect to have a favorite part of inventory space
Forming a highly specific opinion about critical hits
Practicing how to remember the controls in case of trivia night
The unofficial verdict on respawn timers is still out
It's all fun and games until someone mentions save points
I can probably land that combo if nobody watches
My attention span made an exception for controller drift
Making room in my brain for stealth missions
Step one in my plan to find the last collectible is looking confident
Major development in the field of side quests
Who knew there were factions within the world of loot tables?
On a mission to dodge the obvious trap with style points
This was supposed to be a quick look at ranked matches
Today's special is frame rates with a side of confusion
My inner optimist thinks I can beat the tutorial
Putting speedrun routes on my imaginary exam
Investigating boss fights with absolutely no credentials
Getting a little better at pretending I can save before the boss
Waiting for the part where inventory space makes sense
Turns out there's homework on critical hits
I'm at the part where I pretend I can remember the controls
Somehow this counts as research into respawn timers
My inner nerd just discovered save points
Trying to land that combo on the first try for the fifth time
No one told me controller drift would have lore
An oddly satisfying moment for fans of stealth missions
Setting a personal best for time spent trying to find the last collectible
Unexpected character development courtesy of side quests
My brain has reserved a whole shelf for loot tables
Preparing to dodge the obvious trap with unreasonable confidence
The plot thickens around ranked matches
A moment of silence for my old theory about frame rates
Attempting to beat the tutorial using vibes and a healthy respect for gravity
My brain just opened another tab for speedrun routes
The rabbit hole marked boss fights has a basement
The quest to save before the boss just got a sequel
The group project is inventory space. The group is me.
Attending a very informal seminar on critical hits
Learning to remember the controls at the speed of trial and error
I have questions about respawn timers and a suspicious amount of time
Currently in the beginner division of save points
Building up the nerve to land that combo
Here's where controller drift gets interesting
My inner critic has notes about stealth missions
The last collectible is clearly avoiding me
The first rule of side quests is apparently complicated
Filing loot tables under things I suddenly care about
Collecting increasingly specific advice on how to dodge the obvious trap
Tiny plot twist involving ranked matches
Somewhere between curious and obsessed with frame rates
Learning how to beat the tutorial without the dramatic soundtrack
My degree in speedrun routes is pending a snack break
Suddenly fluent in three new terms for boss fights
I may have exaggerated my ability to save before the boss
A whole new appreciation for inventory space just dropped
I came for answers and stayed for critical hits
I was told it would be easy to remember the controls
I can explain respawn timers right up until someone asks
Pretty sure save points will be on the final
There's a nonzero chance I'll land that combo today
Currently outnumbered by opinions on controller drift
Mentally preparing a slideshow about stealth missions
Finding out how many steps it takes to find the last collectible
'@ -split '\r?\n'
$phrases['video-woodworking'] = @'
Watching sawdust happen in high definition
Adding clamps to a shop I don't own
Learning to measure twice and still improvise
Watching a plank get its life together
Making walnut slabs tomorrow's fun fact
Currently outnumbered by opinions on oak furniture
Rehearsing how to cut a straight line in my head
The jury is still deliberating on dovetails
This was supposed to be a quick look at crooked lumber
Working out how to measure twice the long way
My degree in router bits is pending a snack break
Today's detour involves table saws
Pretty confident I can read the grain in a montage
I owe clamp collections a formal apology
Filing chisel sharpening under things I suddenly care about
Trying to hide a bad joint without making it a whole thing
I now know exactly one thing about sawdust
Considering a minor in wood glue
Today's stretch goal is to find another clamp
Happily losing track of time over wood grain
The unofficial fan club for hand planes is now in session
My plan to build a flat table now has subplots
Adding walnut slabs to my trivia-night arsenal
Giving oak furniture a suspiciously thorough second look
Who knew it took this much patience to cut a straight line?
Suddenly fluent in three new terms for dovetails
My best guess about crooked lumber has been humbled
I'd like to measure twice before the next ice age
I have officially underestimated router bits
Suddenly fascinated by the economics of table saws
Trying to read the grain on the first try for the fifth time
Forming a highly specific opinion about clamp collections
Mentally preparing a slideshow about chisel sharpening
Starting to suspect I can hide a bad joint
There's a surprising amount of drama in sawdust
My new personality is mostly wood glue
It takes a village to teach me how to find another clamp
Some light detective work involving wood grain
I could probably talk about hand planes for eleven seconds
On a mission to build a flat table with style points
Here's where walnut slabs gets interesting
No one told me oak furniture would have lore
Practicing how to cut a straight line in case of trivia night
Taking dovetails far too seriously for a hobby
One quick look at crooked lumber, three hours ago
Negotiating with my attention span to measure twice
My calendar did not account for router bits
Following a very promising lead on table saws
I was told it would be easy to read the grain
No pop quiz on clamp collections yet, thankfully
Learning just enough about chisel sharpening to be annoying
Turns out there's a trick to learning how to hide a bad joint
At this rate I'll dream about sawdust
Quietly rooting for a happy ending involving wood glue
Step one in my plan to find another clamp is looking confident
A whole new appreciation for wood grain just dropped
I brought a snack to the discussion about hand planes
Making it look surprisingly difficult to build a flat table
Who knew there were factions within the world of walnut slabs?
My attention span made an exception for oak furniture
Trying to cut a straight line before the coffee wears off
Turns out there's homework on dovetails
The real mystery here is crooked lumber
My imaginary coach says I can measure twice
An extremely unofficial review of router bits
Making room in my brain for table saws
This might be the day I finally read the grain
Spending my last two brain cells on clamp collections
It's all fun and games until someone mentions chisel sharpening
Finding out how many steps it takes to hide a bad joint
A moment of silence for my old theory about sawdust
My brain has reserved a whole shelf for wood glue
Watching my plans to find another clamp get more elaborate
This side quest is sponsored by wood grain
Today's special is hand planes with a side of confusion
Deciding whether I really need to build a flat table
My brain just opened another tab for walnut slabs
Practicing my thoughtful nod during the bit about oak furniture
Giving myself partial credit for trying to cut a straight line
Learning the local dialect of dovetails
If anyone asks, I'm researching crooked lumber
Building up the nerve to measure twice
The rabbit hole marked router bits has a basement
I didn't expect to have a favorite part of table saws
I'd settle for knowing how to read the grain on weekends
There goes my plan to spend less time on clamp collections
Pretty sure chisel sharpening will be on the final
Taking the scenic route to learning how to hide a bad joint
Attending a very informal seminar on sawdust
A brief obsession with wood glue, now in overtime
Attempting to find another clamp using vibes and a healthy respect for gravity
My inner nerd just discovered wood grain
Asking the big questions about hand planes
Hoping muscle memory knows how to build a flat table
Major development in the field of walnut slabs
Investigating oak furniture with absolutely no credentials
My inner optimist thinks I can cut a straight line
Giving dovetails the attention my laundry deserves
Unexpectedly invested in the finer points of crooked lumber
My tape measure wants a second opinion
'@ -split '\r?\n'
$phrases['video-metalworking'] = @'
Watching metal lose an argument with a lathe
Learning the fine art of making metal chips
Watching sparks fly from a safe distance
Checking out some very smooth welds
Apparently milling machines can fill an entire afternoon
Unexpected character development courtesy of weld beads
My inner optimist thinks I can hold a tight tolerance
Currently in the beginner division of welding helmets
Turns out there's homework on aluminum castings
Turns out there's a trick to learning how to turn a chunk of steel
Giving steel tubing the attention my laundry deserves
There's a surprising amount of drama in plasma cutters
Step two is to read a micrometer. Still looking for step one.
I blinked and now I have opinions on machining tolerances
Suddenly fascinated by the economics of sheet metal
That weld is straight if I tilt my head
I thought I understood brass chips. Cute.
My attention span made an exception for metal shavings
I'd like to polish brass before the next ice age
Making cutting fluid tomorrow's fun fact
My inner critic has notes about lathe speeds
This might be the day I finally cut threads
One quick look at milling machines, three hours ago
Who knew there were factions within the world of weld beads?
My backup plan is to hold a tight tolerance tomorrow
The saga of welding helmets continues
Investigating aluminum castings with absolutely no credentials
Today's stretch goal is to turn a chunk of steel
A brief obsession with steel tubing, now in overtime
Taking plasma cutters far too seriously for a hobby
Getting dangerously close to knowing how to read a micrometer
Finding out where machining tolerances fits in the grand scheme of things
I came for answers and stayed for sheet metal
Getting a little better at pretending I can weld a straight bead
The unofficial fan club for brass chips is now in session
A whole new appreciation for metal shavings just dropped
Starting to suspect I can polish brass
Suddenly fluent in three new terms for cutting fluid
Here's where lathe speeds gets interesting
I'm at the part where I pretend I can cut threads
Asking the big questions about milling machines
If anyone asks, I'm researching weld beads
I could hold a tight tolerance in theory. Heavy emphasis on theory.
Today's special is welding helmets with a side of confusion
Just found out aluminum castings can start an argument
Quietly figuring out how to turn a chunk of steel
Considering a minor in steel tubing
No one told me plasma cutters would have lore
Working out how to read a micrometer the long way
It's all fun and games until someone mentions machining tolerances
Currently outnumbered by opinions on sheet metal
I can probably weld a straight bead if nobody watches
Attending a very informal seminar on brass chips
Major development in the field of metal shavings
On a mission to polish brass with style points
A moment of silence for my old theory about cutting fluid
This was supposed to be a quick look at lathe speeds
Giving myself partial credit for trying to cut threads
Spending my last two brain cells on milling machines
Learning the local dialect of weld beads
I was told it would be easy to hold a tight tolerance
My calendar did not account for welding helmets
I have officially underestimated aluminum castings
Finding out how many steps it takes to turn a chunk of steel
The unofficial verdict on steel tubing is still out
Tiny plot twist involving plasma cutters
Trying to read a micrometer before I forget why
There goes my plan to spend less time on machining tolerances
Some light detective work involving sheet metal
Building up the nerve to weld a straight bead
This side quest is sponsored by brass chips
Today I learned there's a wrong way to think about metal shavings
It takes a village to teach me how to polish brass
I didn't expect to have a favorite part of cutting fluid
My best guess about lathe speeds has been humbled
The quest to cut threads just got a sequel
The real mystery here is milling machines
Quietly rooting for a happy ending involving weld beads
The urge to hold a tight tolerance is winning
Following a very promising lead on welding helmets
The tiny details of aluminum castings have my full attention
Making it look surprisingly difficult to turn a chunk of steel
A perfectly normal amount of interest in steel tubing
Mentally preparing a slideshow about plasma cutters
Preparing to read a micrometer with unreasonable confidence
My inner nerd just discovered machining tolerances
Somewhere between curious and obsessed with sheet metal
Learning to weld a straight bead at the speed of trial and error
Taking notes on brass chips like there's prize money
Putting the rest of the world on hold for metal shavings
Trying to polish brass like I meant to do it all along
I brought a snack to the discussion about cutting fluid
No pop quiz on lathe speeds yet, thankfully
Aiming to cut threads with minimal plot twists
My brain has reserved a whole shelf for milling machines
The group project is weld beads. The group is me.
Attempting to hold a tight tolerance using vibes and a healthy respect for gravity
Updating my wildly inaccurate mental model of welding helmets
The plot thickens around aluminum castings
Taking the scenic route to learning how to turn a chunk of steel
'@ -split '\r?\n'
$phrases['video-3D printing'] = @'
Watching a 3D printer draw upstairs
One layer closer to a plastic masterpiece
Watching filament become something useful, allegedly
Learning how to print everything but patience
Putting the rest of the world on hold for plastic boats
Unexpected character development courtesy of print times
Getting a little better at pretending I can print a useful object
Investigating failed prints with absolutely no credentials
My inner critic has notes about filament spools
I'm at the part where I pretend I can untangle filament
No pop quiz on printer mods yet, thankfully
Asking the big questions about nozzle clogs
Almost qualified to remove supports with supervision
At this rate I'll dream about layer lines
Following a very promising lead on bed leveling
My plan to calibrate a printer now has subplots
An extremely unofficial review of first layers
Making infill patterns tomorrow's fun fact
Taking the scenic route to learning how to level a print bed
Quietly rooting for a happy ending involving print supports
The unofficial fan club for bed adhesion is now in session
Quietly figuring out how to print a tiny boat
Collecting fun facts about plastic boats like rare coins
My new personality is mostly print times
Aiming to print a useful object with minimal plot twists
Currently outnumbered by opinions on failed prints
Taking filament spools far too seriously for a hobby
The filament has learned to tie knots
Taking a scenic detour through printer mods
Finding out where nozzle clogs fits in the grand scheme of things
My current side quest is to remove supports
A brief obsession with layer lines, now in overtime
I have officially underestimated bed leveling
I may have exaggerated my ability to calibrate a printer
The first rule of first layers is apparently complicated
Just found out infill patterns can start an argument
I'd like to level a print bed before the next ice age
Updating my wildly inaccurate mental model of print supports
A moment of silence for my old theory about bed adhesion
My inner optimist thinks I can print a tiny boat
My brain has reserved a whole shelf for plastic boats
Filing print times under things I suddenly care about
I'd settle for knowing how to print a useful object on weekends
Giving failed prints the attention my laundry deserves
I have questions about filament spools and a suspicious amount of time
This might be the day I finally untangle filament
It's all fun and games until someone mentions printer mods
An oddly satisfying moment for fans of nozzle clogs
About to remove supports, give or take a learning curve
The jury is still deliberating on layer lines
The real mystery here is bed leveling
It takes a village to teach me how to calibrate a printer
My best guess about first layers has been humbled
No one told me infill patterns would have lore
Who knew it took this much patience to level a print bed?
Learning the local dialect of print supports
Suddenly fascinated by the economics of bed adhesion
Working out how to print a tiny boat the long way
This side quest is sponsored by plastic boats
Suddenly fluent in three new terms for print times
Getting dangerously close to knowing how to print a useful object
My degree in failed prints is pending a snack break
Considering a minor in filament spools
Hoping muscle memory knows how to untangle filament
Opening a one-person debate about printer mods
The group project is nozzle clogs. The group is me.
Trying to remove supports on the first try for the fifth time
Currently in the beginner division of layer lines
Happily losing track of time over bed leveling
Attempting to calibrate a printer using vibes and a healthy respect for gravity
I now know exactly one thing about first layers
I thought I understood infill patterns. Cute.
Learning how to level a print bed without the dramatic soundtrack
Adding print supports to my trivia-night arsenal
Who knew there were factions within the world of bed adhesion?
Starting to suspect I can print a tiny boat
Making room in my brain for plastic boats
Spending my last two brain cells on print times
Rehearsing how to print a useful object in my head
Today I learned there's a wrong way to think about failed prints
The rabbit hole marked filament spools has a basement
Building up the nerve to untangle filament
Some light detective work involving printer mods
Pretty sure nozzle clogs will be on the final
My imaginary coach says I can remove supports
There's a surprising amount of drama in layer lines
Tiny plot twist involving bed leveling
Today's stretch goal is to calibrate a printer
A perfectly normal amount of interest in first layers
Putting infill patterns on my imaginary exam
First I need to level a print bed. Then we celebrate.
Coffee in hand, print supports on the agenda
Taking notes on bed adhesion like there's prize money
There's a nonzero chance I'll print a tiny boat today
I can explain plastic boats right up until someone asks
Practicing my thoughtful nod during the bit about print times
I could print a useful object in theory. Heavy emphasis on theory.
Attending a very informal seminar on failed prints
Today's detour involves filament spools
Practicing how to untangle filament in case of trivia night
'@ -split '\r?\n'
$phrases['video-leathercraft'] = @'
Watching leather get the royal stitch treatment
Learning the ropes of saddle stitching
Admiring a very well-behaved leather edge
Watching a hide find its second calling
It's all fun and games until someone mentions handmade bags
Putting leather stamps on my imaginary exam
Pretty confident I can make a belt in a montage
I thought I understood hide thickness. Cute.
My inner critic has notes about leather patterns
The first few attempts to stamp leather were strictly for science
A brief obsession with stitch spacing, now in overtime
Today's detour involves saddle stitches
Watching my plans to stitch a straight line get more elaborate
The group project is waxed thread. The group is me.
The rabbit hole marked leather dye has a basement
First I need to thread two needles. Then we celebrate.
Suddenly fluent in three new terms for tool rolls
I could probably talk about brass buckles for eleven seconds
Collecting increasingly specific advice on how to cut a clean pattern
One quick look at leather scraps, three hours ago
Learning the local dialect of edge finishing
Negotiating with my attention span to burnish an edge
Updating my wildly inaccurate mental model of handmade bags
Asking the big questions about leather stamps
Trying to make a belt without making it a whole thing
Here's where hide thickness gets interesting
Filing leather patterns under things I suddenly care about
Practicing how to stamp leather in case of trivia night
Taking a scenic detour through stitch spacing
An unscheduled deep dive into saddle stitches
My current side quest is to stitch a straight line
My calendar did not account for waxed thread
Considering a minor in leather dye
On a mission to thread two needles with style points
Finding out where tool rolls fits in the grand scheme of things
Practicing my thoughtful nod during the bit about brass buckles
Working out how to cut a clean pattern the long way
The tiny details of leather scraps have my full attention
If anyone asks, I'm researching edge finishing
I may have exaggerated my ability to burnish an edge
A whole new appreciation for handmade bags just dropped
The first rule of leather stamps is apparently complicated
Hoping muscle memory knows how to make a belt
An extremely unofficial review of hide thickness
My best guess about leather patterns has been humbled
My plan to stamp leather now has subplots
This side quest is sponsored by stitch spacing
Coffee in hand, saddle stitches on the agenda
I'd like to stitch a straight line before the next ice age
My inner nerd just discovered waxed thread
At this rate I'll dream about leather dye
My inner optimist thinks I can thread two needles
Adding tool rolls to my trivia-night arsenal
Quietly rooting for a happy ending involving brass buckles
I can probably cut a clean pattern if nobody watches
Investigating leather scraps with absolutely no credentials
A moment of silence for my old theory about edge finishing
Setting a personal best for time spent trying to burnish an edge
Opening a one-person debate about handmade bags
Today's special is leather stamps with a side of confusion
I have a perfectly good reason to make a belt. Probably.
I now know exactly one thing about hide thickness
The unofficial fan club for leather patterns is now in session
Trying to stamp leather before the coffee wears off
Making room in my brain for stitch spacing
The jury is still deliberating on saddle stitches
Learning how to stitch a straight line without the dramatic soundtrack
The real mystery here is waxed thread
Suddenly fascinated by the economics of leather dye
This might be the day I finally thread two needles
Attending a very informal seminar on tool rolls
My new personality is mostly brass buckles
The pattern looked simpler before the scissors
Taking notes on leather scraps like there's prize money
Somehow this counts as research into edge finishing
I was told it would be easy to burnish an edge
Today I learned there's a wrong way to think about handmade bags
An oddly satisfying moment for fans of leather stamps
Preparing to make a belt with unreasonable confidence
Turns out there's homework on hide thickness
I didn't expect to have a favorite part of leather patterns
The urge to stamp leather is winning
Unexpectedly invested in the finer points of stitch spacing
The plot thickens around saddle stitches
I'm at the part where I pretend I can stitch a straight line
Making waxed thread tomorrow's fun fact
My brain has reserved a whole shelf for leather dye
I'd settle for knowing how to thread two needles on weekends
I can explain tool rolls right up until someone asks
Unexpected character development courtesy of brass buckles
Rehearsing how to cut a clean pattern in my head
There's a surprising amount of drama in leather scraps
Pondering edge finishing with the intensity of a chess grandmaster
Giving myself partial credit for trying to burnish an edge
I owe handmade bags a formal apology
Pretty sure leather stamps will be on the final
My backup plan is to make a belt tomorrow
I have officially underestimated hide thickness
Who knew there were factions within the world of leather patterns?
Building up the nerve to stamp leather
'@ -split '\r?\n'
$phrases['video-pottery'] = @'
Watching clay get its act together
Giving the pottery wheel another spin
Learning to stay centered from a lump of clay
Watching mud become dishwasher safe
I now know exactly one thing about lopsided mugs
Giving mug handles a suspiciously thorough second look
Negotiating with my attention span to attach a handle
Suddenly fascinated by the economics of glaze colors
A brief obsession with handmade plates, now in overtime
The quest to center the clay just got a sequel
An extremely unofficial review of wet clay
My brain just opened another tab for porcelain
Step two is to make a round plate. Still looking for step one.
Trying to act casual about kiln temperatures
The plot thickens around pottery wheels
Learning to keep a vase upright at the speed of trial and error
My brain has reserved a whole shelf for glaze drips
The rabbit hole marked clay dust has a basement
Working out how to throw a bowl the long way
Tiny plot twist involving pinch pots
It's all fun and games until someone mentions ceramic bowls
Getting a little better at pretending I can glaze a mug
Here's where lopsided mugs gets interesting
A whole new appreciation for mug handles just dropped
Aiming to attach a handle with minimal plot twists
Suddenly fluent in three new terms for glaze colors
An oddly satisfying moment for fans of handmade plates
Quietly figuring out how to center the clay
Making room in my brain for wet clay
At this rate I'll dream about porcelain
Trying to make a round plate on the first try for the fifth time
The first rule of kiln temperatures is apparently complicated
Major development in the field of pottery wheels
I have a perfectly good reason to keep a vase upright. Probably.
Quietly rooting for a happy ending involving glaze drips
My attention span made an exception for clay dust
My current side quest is to throw a bowl
Apparently pinch pots can fill an entire afternoon
My inner critic has notes about ceramic bowls
Trying to glaze a mug like I meant to do it all along
The saga of lopsided mugs continues
Somewhere between curious and obsessed with mug handles
Trying to attach a handle before I forget why
My new personality is mostly glaze colors
Putting handmade plates on my imaginary exam
I was told it would be easy to center the clay
The jury is still deliberating on wet clay
I came for answers and stayed for porcelain
I may have exaggerated my ability to make a round plate
Somehow this counts as research into kiln temperatures
Taking notes on pottery wheels like there's prize money
My plan to keep a vase upright now has subplots
A perfectly normal amount of interest in glaze drips
My best guess about clay dust has been humbled
Almost qualified to throw a bowl with supervision
My five-minute phase with pinch pots continues
Giving ceramic bowls the attention my laundry deserves
The urge to glaze a mug is winning
The unofficial fan club for lopsided mugs is now in session
Happily losing track of time over mug handles
I'd like to attach a handle before the next ice age
Following a very promising lead on glaze colors
No pop quiz on handmade plates yet, thankfully
I can probably center the clay if nobody watches
My degree in wet clay is pending a snack break
I have officially underestimated porcelain
Today's stretch goal is to make a round plate
I thought I understood kiln temperatures. Cute.
Collecting fun facts about pottery wheels like rare coins
Practicing how to keep a vase upright in case of trivia night
There goes my plan to spend less time on glaze drips
I blinked and now I have opinions on clay dust
Learning how to throw a bowl without the dramatic soundtrack
An unscheduled deep dive into pinch pots
Considering a minor in ceramic bowls
My backup plan is to glaze a mug tomorrow
There's a surprising amount of drama in lopsided mugs
Attending a very informal seminar on mug handles
Building up the nerve to attach a handle
I can explain glaze colors right up until someone asks
Opening a one-person debate about handmade plates
Finding out how many steps it takes to center the clay
The real mystery here is wet clay
Turns out there's homework on porcelain
Hoping muscle memory knows how to make a round plate
Who knew there were factions within the world of kiln temperatures?
Unexpectedly invested in the finer points of pottery wheels
The first few attempts to keep a vase upright were strictly for science
I have questions about glaze drips and a suspicious amount of time
Adding clay dust to my trivia-night arsenal
Sketching out a wildly optimistic plan to throw a bowl
Filing pinch pots under things I suddenly care about
I owe ceramic bowls a formal apology
Taking the scenic route to learning how to glaze a mug
If anyone asks, I'm researching lopsided mugs
Making mug handles tomorrow's fun fact
Giving myself partial credit for trying to attach a handle
Finding out where glaze colors fits in the grand scheme of things
Coffee in hand, handmade plates on the agenda
Step one in my plan to center the clay is looking confident
'@ -split '\r?\n'
$phrases['video-car repair'] = @'
Watching a mechanic find the missing 10mm
Learning what that expensive noise means
Watching a car get a second opinion
Checking out repairs from the clean side of the screen
Opening a one-person debate about diagnostic codes
Some light detective work involving oil leaks
It takes a village to teach me how to read an engine code
Putting the rest of the world on hold for transmission fluid
I have officially underestimated missing sockets
My inner optimist thinks I can locate a mystery leak
I didn't expect to have a favorite part of stubborn bolts
The rabbit hole marked car batteries has a basement
Sketching out a wildly optimistic plan to find the 10mm socket
Here's where check engine lights gets interesting
Today's special is brake pads with a side of confusion
Making it look surprisingly difficult to spot a bad gasket
Adding shop rags to my trivia-night arsenal
Pretty sure timing belts will be on the final
I'd like to change the oil before the next ice age
Spending my last two brain cells on engine noises
A moment of silence for my old theory about spark plugs
Taking the scenic route to learning how to diagnose a rattle
Taking a scenic detour through diagnostic codes
Attending a very informal seminar on oil leaks
Building up the nerve to read an engine code
No pop quiz on transmission fluid yet, thankfully
A brief obsession with missing sockets, now in overtime
Negotiating with my attention span to locate a mystery leak
Practicing my thoughtful nod during the bit about stubborn bolts
My new personality is mostly car batteries
Starting to suspect I can find the 10mm socket
I now know exactly one thing about check engine lights
I thought I understood brake pads. Cute.
Aiming to spot a bad gasket with minimal plot twists
Apparently shop rags can fill an entire afternoon
Filing timing belts under things I suddenly care about
The quest to change the oil just got a sequel
It's all fun and games until someone mentions engine noises
Just found out spark plugs can start an argument
I'm at the part where I pretend I can diagnose a rattle
Giving diagnostic codes a suspiciously thorough second look
An oddly satisfying moment for fans of oil leaks
Who knew it took this much patience to read an engine code?
The first rule of transmission fluid is apparently complicated
The group project is missing sockets. The group is me.
Trying to locate a mystery leak like I meant to do it all along
Major development in the field of stubborn bolts
I owe car batteries a formal apology
Learning how to find the 10mm socket without the dramatic soundtrack
A whole new appreciation for check engine lights just dropped
An unscheduled deep dive into brake pads
Today's stretch goal is to spot a bad gasket
I blinked and now I have opinions on shop rags
Somehow this counts as research into timing belts
Collecting increasingly specific advice on how to change the oil
This was supposed to be a quick look at engine noises
My inner critic has notes about spark plugs
Preparing to diagnose a rattle with unreasonable confidence
The real mystery here is diagnostic codes
Following a very promising lead on oil leaks
Learning to read an engine code at the speed of trial and error
Taking notes on transmission fluid like there's prize money
There's a surprising amount of drama in missing sockets
Getting a little better at pretending I can locate a mystery leak
Today I learned there's a wrong way to think about stubborn bolts
A perfectly normal amount of interest in car batteries
My backup plan is to find the 10mm socket tomorrow
Suddenly fascinated by the economics of check engine lights
My best guess about brake pads has been humbled
Trying to spot a bad gasket without making it a whole thing
Turns out there's homework on shop rags
Who knew there were factions within the world of timing belts?
Step two is to change the oil. Still looking for step one.
I came for answers and stayed for engine noises
The jury is still deliberating on spark plugs
I can probably diagnose a rattle if nobody watches
Currently in the beginner division of diagnostic codes
Unexpectedly invested in the finer points of oil leaks
One tiny breakthrough and I might actually read an engine code
Tiny plot twist involving transmission fluid
Updating my wildly inaccurate mental model of missing sockets
My imaginary coach says I can locate a mystery leak
I can explain stubborn bolts right up until someone asks
Giving car batteries the attention my laundry deserves
There's a nonzero chance I'll find the 10mm socket today
One quick look at check engine lights, three hours ago
Asking the big questions about brake pads
Turns out there's a trick to learning how to spot a bad gasket
Today's detour involves shop rags
Learning the local dialect of timing belts
Trying to change the oil before the coffee wears off
The unofficial fan club for engine noises is now in session
My brain has reserved a whole shelf for spark plugs
Working out how to diagnose a rattle the long way
The plot thickens around diagnostic codes
No one told me oil leaks would have lore
Trying to read an engine code before I forget why
I brought a snack to the discussion about transmission fluid
An extremely unofficial review of missing sockets
I may have exaggerated my ability to locate a mystery leak
'@ -split '\r?\n'
$phrases['video-electronics'] = @'
Following the plot one circuit at a time
Watching tiny parts make big decisions
Learning which end of the soldering iron is business
Checking out a board meeting for resistors
Opening a one-person debate about breadboards
My inner critic has notes about oscilloscopes
Trying to make an LED blink on the first try for the fifth time
I have questions about circuit boards and a suspicious amount of time
Attending a very informal seminar on wiring diagrams
Learning to find a loose connection at the speed of trial and error
My calendar did not account for voltage drops
Today's detour involves solder joints
Pretty confident I can follow a circuit in a montage
An oddly satisfying moment for fans of tiny resistors
Asking the big questions about loose connections
I have a perfectly good reason to spot a cold joint. Probably.
Finding out where blinking LEDs fits in the grand scheme of things
Some light detective work involving jumper wires
Watching my plans to wire a breadboard get more elaborate
I can explain microcontrollers right up until someone asks
Unexpectedly invested in the finer points of capacitors
I'd settle for knowing how to read a resistor on weekends
Somehow this counts as research into breadboards
My brain has reserved a whole shelf for oscilloscopes
I'd like to make an LED blink before the next ice age
I brought a snack to the discussion about circuit boards
The first rule of wiring diagrams is apparently complicated
Hoping muscle memory knows how to find a loose connection
I came for answers and stayed for voltage drops
The jury is still deliberating on solder joints
Building up the nerve to follow a circuit
The group project is tiny resistors. The group is me.
No pop quiz on loose connections yet, thankfully
I can probably spot a cold joint if nobody watches
Unexpected character development courtesy of blinking LEDs
Practicing my thoughtful nod during the bit about jumper wires
Working out how to wire a breadboard the long way
I owe microcontrollers a formal apology
One quick look at capacitors, three hours ago
Giving myself partial credit for trying to read a resistor
Filing breadboards under things I suddenly care about
Suddenly fluent in three new terms for oscilloscopes
Trying to make an LED blink before the coffee wears off
Apparently circuit boards can fill an entire afternoon
Spending my last two brain cells on wiring diagrams
One tiny breakthrough and I might actually find a loose connection
Today's special is voltage drops with a side of confusion
Happily losing track of time over solder joints
There's a nonzero chance I'll follow a circuit today
Putting tiny resistors on my imaginary exam
My brain just opened another tab for loose connections
Deciding whether I really need to spot a cold joint
Following a very promising lead on blinking LEDs
Learning just enough about jumper wires to be annoying
My inner optimist thinks I can wire a breadboard
The rabbit hole marked microcontrollers has a basement
Pretty sure capacitors will be on the final
About to read a resistor, give or take a learning curve
Trying to act casual about breadboards
There's a surprising amount of drama in oscilloscopes
Aiming to make an LED blink with minimal plot twists
The saga of circuit boards continues
Updating my wildly inaccurate mental model of wiring diagrams
One loose wire has taken the day hostage
My new personality is mostly voltage drops
Collecting fun facts about solder joints like rare coins
Getting dangerously close to knowing how to follow a circuit
Turns out there's homework on tiny resistors
Mentally preparing a slideshow about loose connections
Rehearsing how to spot a cold joint in my head
At this rate I'll dream about blinking LEDs
Considering a minor in jumper wires
Turns out there's a trick to learning how to wire a breadboard
I have officially underestimated microcontrollers
Currently in the beginner division of capacitors
Finding out how many steps it takes to read a resistor
Today I learned there's a wrong way to think about breadboards
Adding oscilloscopes to my trivia-night arsenal
Who knew it took this much patience to make an LED blink?
A brief obsession with circuit boards, now in overtime
Forming a highly specific opinion about wiring diagrams
My current side quest is to find a loose connection
I could probably talk about voltage drops for eleven seconds
Quietly rooting for a happy ending involving solder joints
Sketching out a wildly optimistic plan to follow a circuit
Coffee in hand, tiny resistors on the agenda
The plot thickens around loose connections
Trying to spot a cold joint like I meant to do it all along
An unscheduled deep dive into blinking LEDs
Just found out jumper wires can start an argument
I was told it would be easy to wire a breadboard
I thought I understood microcontrollers. Cute.
Taking capacitors far too seriously for a hobby
Collecting increasingly specific advice on how to read a resistor
The unofficial fan club for breadboards is now in session
Pondering oscilloscopes with the intensity of a chess grandmaster
The quest to make an LED blink just got a sequel
I didn't expect to have a favorite part of circuit boards
Giving wiring diagrams the attention my laundry deserves
The urge to find a loose connection is winning
'@ -split '\r?\n'
$phrases['video-PC building'] = @'
Watching a PC come together, cable chaos included
Window shopping for more frames per second
Taking notes on the fine art of airflow
Watching someone wrestle a motherboard into place
The unofficial verdict on case fans is still out
I blinked and now I have opinions on thermal paste
Negotiating with my attention span to seat the RAM
If anyone asks, I'm researching benchmark scores
Practicing my thoughtful nod during the bit about RAM slots
Who knew it took this much patience to apply thermal paste?
There's a surprising amount of drama in RGB lighting
Somewhere between curious and obsessed with airflow
Learning how to hide the cables without the dramatic soundtrack
Collecting fun facts about cable management like rare coins
I could probably talk about PC cases for eleven seconds
I may have exaggerated my ability to pick a case
No one told me motherboards would have lore
Today I learned there's a wrong way to think about graphics cards
Practicing how to fit a giant GPU in case of trivia night
Giving fan curves the attention my laundry deserves
A brief obsession with CPU coolers, now in overtime
Step one in my plan to quiet the fans is looking confident
The plot thickens around case fans
Turns out there's homework on thermal paste
Starting to suspect I can seat the RAM
I have officially underestimated benchmark scores
Quietly rooting for a happy ending involving RAM slots
First I need to apply thermal paste. Then we celebrate.
The real mystery here is RGB lighting
Taking notes on airflow like there's prize money
The first few attempts to hide the cables were strictly for science
My inner nerd just discovered cable management
Tiny plot twist involving PC cases
Attempting to pick a case using vibes and a healthy respect for gravity
It's all fun and games until someone mentions motherboards
I can explain graphics cards right up until someone asks
There's a nonzero chance I'll fit a giant GPU today
Giving fan curves a suspiciously thorough second look
Following a very promising lead on CPU coolers
The urge to quiet the fans is winning
My calendar did not account for case fans
I owe thermal paste a formal apology
Turns out there's a trick to learning how to seat the RAM
I now know exactly one thing about benchmark scores
Pretty sure RAM slots will be on the final
Taking the scenic route to learning how to apply thermal paste
My brain just opened another tab for RGB lighting
Major development in the field of airflow
My current side quest is to hide the cables
An oddly satisfying moment for fans of cable management
Investigating PC cases with absolutely no credentials
Deciding whether I really need to pick a case
Apparently motherboards can fill an entire afternoon
My inner critic has notes about graphics cards
About to fit a giant GPU, give or take a learning curve
My attention span made an exception for fan curves
The group project is CPU coolers. The group is me.
Finding out how many steps it takes to quiet the fans
Suddenly fascinated by the economics of case fans
Currently outnumbered by opinions on thermal paste
My plan to seat the RAM now has subplots
Unexpectedly invested in the finer points of benchmark scores
Who knew there were factions within the world of RAM slots?
It takes a village to teach me how to apply thermal paste
The saga of RGB lighting continues
No pop quiz on airflow yet, thankfully
Making it look surprisingly difficult to hide the cables
Taking a scenic detour through cable management
I brought a snack to the discussion about PC cases
My backup plan is to pick a case tomorrow
I thought I understood motherboards. Cute.
Filing graphics cards under things I suddenly care about
I'd settle for knowing how to fit a giant GPU on weekends
Somehow this counts as research into fan curves
An extremely unofficial review of CPU coolers
Hoping muscle memory knows how to quiet the fans
The first rule of case fans is apparently complicated
The rabbit hole marked thermal paste has a basement
My inner optimist thinks I can seat the RAM
Today's detour involves benchmark scores
Adding RAM slots to my trivia-night arsenal
The quest to apply thermal paste just got a sequel
This was supposed to be a quick look at RGB lighting
One quick look at airflow, three hours ago
Learning to hide the cables at the speed of trial and error
I came for answers and stayed for cable management
Attending a very informal seminar on PC cases
Building up the nerve to pick a case
A perfectly normal amount of interest in motherboards
Updating my wildly inaccurate mental model of graphics cards
Trying to fit a giant GPU without making it a whole thing
Happily losing track of time over fan curves
Learning the local dialect of CPU coolers
Aiming to quiet the fans with minimal plot twists
Coffee in hand, case fans on the agenda
Just found out thermal paste can start an argument
My imaginary coach says I can seat the RAM
The tiny details of benchmark scores have my full attention
Currently in the beginner division of RAM slots
Setting a personal best for time spent trying to apply thermal paste
'@ -split '\r?\n'
$phrases['video-programming'] = @'
Watching code behave on someone else's machine
Learning a new way to make old bugs
Taking notes from a keyboard wizard
Watching a programming tutorial at compile speed
Considering a minor in loops
Waiting for the part where syntax errors makes sense
I'm at the part where I pretend I can fix a tiny bug
The unofficial fan club for variable names is now in session
A whole new appreciation for merge conflicts just dropped
This might be the day I finally pass the tests
I owe missing brackets a formal apology
Filing code reviews under things I suddenly care about
Attempting to read a stack trace using vibes and a healthy respect for gravity
I could probably talk about compiler warnings for eleven seconds
My five-minute phase with recursive functions continues
I'd settle for knowing how to name a variable on weekends
My calendar did not account for legacy code
Making room in my brain for mystery bugs
Step one in my plan to debug a loop is looking confident
I blinked and now I have opinions on unit tests
Putting API calls on my imaginary exam
Practicing how to write a clean function in case of trivia night
Somehow this counts as research into loops
A perfectly normal amount of interest in syntax errors
Collecting increasingly specific advice on how to fix a tiny bug
Investigating variable names with absolutely no credentials
My degree in merge conflicts is pending a snack break
Finding out how many steps it takes to pass the tests
Tiny plot twist involving missing brackets
Attending a very informal seminar on code reviews
Building up the nerve to read a stack trace
My inner nerd just discovered compiler warnings
I brought a snack to the discussion about recursive functions
My current side quest is to name a variable
An unscheduled deep dive into legacy code
Apparently mystery bugs can fill an entire afternoon
I can probably debug a loop if nobody watches
My brain just opened another tab for unit tests
Making API calls tomorrow's fun fact
Aiming to write a clean function with minimal plot twists
Somewhere between curious and obsessed with loops
The jury is still deliberating on syntax errors
Trying to fix a tiny bug on the first try for the fifth time
I didn't expect to have a favorite part of variable names
Learning the local dialect of merge conflicts
Setting a personal best for time spent trying to pass the tests
Some light detective work involving missing brackets
My attention span made an exception for code reviews
Deciding whether I really need to read a stack trace
There goes my plan to spend less time on compiler warnings
This was supposed to be a quick look at recursive functions
Getting a little better at pretending I can name a variable
Quietly rooting for a happy ending involving legacy code
Practicing my thoughtful nod during the bit about mystery bugs
I have a perfectly good reason to debug a loop. Probably.
Finding out where unit tests fits in the grand scheme of things
The plot thickens around API calls
Taking the scenic route to learning how to write a clean function
Asking the big questions about loops
Turns out there's homework on syntax errors
The urge to fix a tiny bug is winning
I can explain variable names right up until someone asks
Collecting fun facts about merge conflicts like rare coins
Hoping muscle memory knows how to pass the tests
Following a very promising lead on missing brackets
Forming a highly specific opinion about code reviews
Almost qualified to read a stack trace with supervision
I now know exactly one thing about compiler warnings
An extremely unofficial review of recursive functions
Getting dangerously close to knowing how to name a variable
Mentally preparing a slideshow about legacy code
Adding mystery bugs to my trivia-night arsenal
The quest to debug a loop just got a sequel
Pretty sure unit tests will be on the final
Updating my wildly inaccurate mental model of API calls
Sketching out a wildly optimistic plan to write a clean function
No pop quiz on loops yet, thankfully
I came for answers and stayed for syntax errors
Rehearsing how to fix a tiny bug in my head
Spending my last two brain cells on variable names
One quick look at merge conflicts, three hours ago
Negotiating with my attention span to pass the tests
I have officially underestimated missing brackets
Suddenly fascinated by the economics of code reviews
Making it look surprisingly difficult to read a stack trace
Coffee in hand, compiler warnings on the agenda
There's a surprising amount of drama in recursive functions
Giving myself partial credit for trying to name a variable
Currently in the beginner division of legacy code
Major development in the field of mystery bugs
My imaginary coach says I can debug a loop
Currently outnumbered by opinions on unit tests
Unexpectedly invested in the finer points of API calls
There's a nonzero chance I'll write a clean function today
The group project is loops. The group is me.
The rabbit hole marked syntax errors has a basement
Quietly figuring out how to fix a tiny bug
Putting the rest of the world on hold for variable names
Taking merge conflicts far too seriously for a hobby
It takes a village to teach me how to pass the tests
'@ -split '\r?\n'
$phrases['video-artificial intelligence'] = @'
Watching humans explain machine learning
Learning how the machines do their homework
Following a neural network down the rabbit hole
Watching AI learn, taking notes myself
The jury is still deliberating on robot homework
This was supposed to be a quick look at token limits
Trying to explain a neural net before I forget why
My new personality is mostly model weights
Updating my wildly inaccurate mental model of AI prompts
Getting dangerously close to knowing how to write a better prompt
Quietly rooting for a happy ending involving machine learning
I brought a snack to the discussion about synthetic data
Negotiating with my attention span to spot an AI typo
One quick look at training data, three hours ago
My degree in chatbots is pending a snack break
I have a perfectly good reason to teach a machine to learn. Probably.
I have officially underestimated neural networks
Currently outnumbered by opinions on computer vision
Rehearsing how to train a model in my head
I could probably talk about language models for eleven seconds
Waiting for the part where AI agents makes sense
Finding out how many steps it takes to count tokens
No pop quiz on robot homework yet, thankfully
Putting token limits on my imaginary exam
Hoping muscle memory knows how to explain a neural net
The tiny details of model weights have my full attention
The plot thickens around AI prompts
Quietly figuring out how to write a better prompt
Pretty sure machine learning will be on the final
My calendar did not account for synthetic data
I'd like to spot an AI typo before the next ice age
Practicing my thoughtful nod during the bit about training data
I thought I understood chatbots. Cute.
Giving myself partial credit for trying to teach a machine to learn
Taking notes on neural networks like there's prize money
Some light detective work involving computer vision
Today's stretch goal is to train a model
I came for answers and stayed for language models
Here's where AI agents gets interesting
My inner optimist thinks I can count tokens
Coffee in hand, robot homework on the agenda
A moment of silence for my old theory about token limits
The urge to explain a neural net is winning
My inner critic has notes about model weights
An oddly satisfying moment for fans of AI prompts
I can probably write a better prompt if nobody watches
The first rule of machine learning is apparently complicated
A whole new appreciation for synthetic data just dropped
Working out how to spot an AI typo the long way
At this rate I'll dream about training data
Learning the local dialect of chatbots
I may have exaggerated my ability to teach a machine to learn
Somewhere between curious and obsessed with neural networks
Major development in the field of computer vision
My model just memorized the homework
Today's detour involves language models
Following a very promising lead on AI agents
Getting a little better at pretending I can count tokens
My brain just opened another tab for robot homework
Forming a highly specific opinion about token limits
My plan to explain a neural net now has subplots
Unexpectedly invested in the finer points of model weights
The unofficial verdict on AI prompts is still out
This might be the day I finally write a better prompt
If anyone asks, I'm researching machine learning
This side quest is sponsored by synthetic data
Building up the nerve to spot an AI typo
A perfectly normal amount of interest in training data
Taking a scenic detour through chatbots
Collecting increasingly specific advice on how to teach a machine to learn
Trying to act casual about neural networks
Collecting fun facts about computer vision like rare coins
Practicing how to train a model in case of trivia night
My inner nerd just discovered language models
Making room in my brain for AI agents
Trying to count tokens before the coffee wears off
Suddenly fascinated by the economics of robot homework
There's a surprising amount of drama in token limits
On a mission to explain a neural net with style points
The saga of model weights continues
My brain has reserved a whole shelf for AI prompts
Preparing to write a better prompt with unreasonable confidence
I can explain machine learning right up until someone asks
Making synthetic data tomorrow's fun fact
I was told it would be easy to spot an AI typo
Currently in the beginner division of training data
Adding chatbots to my trivia-night arsenal
My imaginary coach says I can teach a machine to learn
The group project is neural networks. The group is me.
I now know exactly one thing about computer vision
Watching my plans to train a model get more elaborate
A brief obsession with language models, now in overtime
I blinked and now I have opinions on AI agents
Sketching out a wildly optimistic plan to count tokens
Spending my last two brain cells on robot homework
Finding out where token limits fits in the grand scheme of things
Taking the scenic route to learning how to explain a neural net
Opening a one-person debate about model weights
My attention span made an exception for AI prompts
First I need to write a better prompt. Then we celebrate.
'@ -split '\r?\n'
$phrases['video-baking'] = @'
Watching dough rise to the occasion
Learning why the dough needs a nap
Watching flour turn into a personality trait
Taking notes on the science of crust
Mentally preparing a slideshow about cake frosting
The plot thickens around croissant layers
My imaginary coach says I can frost a cake
Currently outnumbered by opinions on proofing times
I have questions about cookie dough and a suspicious amount of time
Trying to feed a sourdough starter without making it a whole thing
Learning just enough about sourdough starters to be annoying
Taking notes on bread crusts like there's prize money
The first few attempts to get a crisp crust were strictly for science
I came for answers and stayed for pastry dough
No pop quiz on flour measurements yet, thankfully
Sketching out a wildly optimistic plan to fold a croissant
A perfectly normal amount of interest in perfect brownies
A brief obsession with buttercream, now in overtime
My plan to resist warm cookies now has subplots
The rabbit hole marked oven temperatures has a basement
The jury is still deliberating on yeast
Aiming to knead dough with minimal plot twists
One quick look at cake frosting, three hours ago
Today's detour involves croissant layers
Step one in my plan to frost a cake is looking confident
The group project is proofing times. The group is me.
Forming a highly specific opinion about cookie dough
I can probably feed a sourdough starter if nobody watches
Turns out there's homework on sourdough starters
Pondering bread crusts with the intensity of a chess grandmaster
This might be the day I finally get a crisp crust
At this rate I'll dream about pastry dough
The unofficial verdict on flour measurements is still out
Working out how to fold a croissant the long way
This was supposed to be a quick look at perfect brownies
Making buttercream tomorrow's fun fact
Building up the nerve to resist warm cookies
Putting oven temperatures on my imaginary exam
My five-minute phase with yeast continues
Giving myself partial credit for trying to knead dough
Waiting for the part where cake frosting makes sense
Putting the rest of the world on hold for croissant layers
Starting to suspect I can frost a cake
Who knew there were factions within the world of proofing times?
Happily losing track of time over cookie dough
Finding out how many steps it takes to feed a sourdough starter
Currently in the beginner division of sourdough starters
Unexpected character development courtesy of bread crusts
My inner optimist thinks I can get a crisp crust
Adding pastry dough to my trivia-night arsenal
Taking a scenic detour through flour measurements
Pretty confident I can fold a croissant in a montage
Practicing my thoughtful nod during the bit about perfect brownies
Just found out buttercream can start an argument
Rehearsing how to resist warm cookies in my head
My best guess about oven temperatures has been humbled
Today's special is yeast with a side of confusion
Apparently dough needs a workout too
Learning the local dialect of cake frosting
I owe croissant layers a formal apology
Turns out there's a trick to learning how to frost a cake
My calendar did not account for proofing times
Apparently cookie dough can fill an entire afternoon
Preparing to feed a sourdough starter with unreasonable confidence
Attending a very informal seminar on sourdough starters
Considering a minor in bread crusts
Setting a personal best for time spent trying to get a crisp crust
A moment of silence for my old theory about pastry dough
There's a surprising amount of drama in flour measurements
Trying to fold a croissant before the coffee wears off
Pretty sure perfect brownies will be on the final
An extremely unofficial review of buttercream
The quest to resist warm cookies just got a sequel
Opening a one-person debate about oven temperatures
No one told me yeast would have lore
First I need to knead dough. Then we celebrate.
My new personality is mostly cake frosting
Giving croissant layers a suspiciously thorough second look
Quietly figuring out how to frost a cake
I blinked and now I have opinions on proofing times
My brain just opened another tab for cookie dough
Attempting to feed a sourdough starter using vibes and a healthy respect for gravity
Finding out where sourdough starters fits in the grand scheme of things
An oddly satisfying moment for fans of bread crusts
About to get a crisp crust, give or take a learning curve
Quietly rooting for a happy ending involving pastry dough
Trying to act casual about flour measurements
One tiny breakthrough and I might actually fold a croissant
Some light detective work involving perfect brownies
Unexpectedly invested in the finer points of buttercream
Making it look surprisingly difficult to resist warm cookies
My inner critic has notes about oven temperatures
The first rule of yeast is apparently complicated
Hoping muscle memory knows how to knead dough
The tiny details of cake frosting have my full attention
I thought I understood croissant layers. Cute.
The urge to frost a cake is winning
Somehow this counts as research into proofing times
It's all fun and games until someone mentions cookie dough
Practicing how to feed a sourdough starter in case of trivia night
'@ -split '\r?\n'
$phrases['video-cooking'] = @'
Watching someone cook without making my dishes dirty
Learning what a pinch actually means
Taking dinner suggestions from the algorithm
Watching a recipe become a grocery list
Currently in the beginner division of onion chopping
Quietly rooting for a happy ending involving pan sauces
Trying to season to taste without making it a whole thing
The group project is spice racks. The group is me.
Suddenly fluent in three new terms for dinner plans
Finding out how many steps it takes to flip a pancake
Here's where cast iron gets interesting
Practicing my thoughtful nod during the bit about recipe substitutions
Working out how to chop an onion the long way
Attending a very informal seminar on pasta water
A whole new appreciation for secret ingredients just dropped
Negotiating with my attention span to save a sauce
Taking notes on simmer times like there's prize money
My inner nerd just discovered knife skills
The first few attempts to plate dinner were strictly for science
I didn't expect to have a favorite part of garlic portions
I blinked and now I have opinions on crispy potatoes
Watching my plans to cook without measuring get more elaborate
I thought I understood onion chopping. Cute.
Taking a scenic detour through pan sauces
Preparing to season to taste with unreasonable confidence
I have officially underestimated spice racks
My brain just opened another tab for dinner plans
Giving myself partial credit for trying to flip a pancake
I could probably talk about cast iron for eleven seconds
Making recipe substitutions tomorrow's fun fact
About to chop an onion, give or take a learning curve
I came for answers and stayed for pasta water
Trying to act casual about secret ingredients
I was told it would be easy to save a sauce
Collecting fun facts about simmer times like rare coins
Learning the local dialect of knife skills
Getting dangerously close to knowing how to plate dinner
I have questions about garlic portions and a suspicious amount of time
Just found out crispy potatoes can start an argument
I can probably cook without measuring if nobody watches
My attention span made an exception for onion chopping
Tiny plot twist involving pan sauces
I'm at the part where I pretend I can season to taste
One quick look at spice racks, three hours ago
Updating my wildly inaccurate mental model of dinner plans
One tiny breakthrough and I might actually flip a pancake
Pondering cast iron with the intensity of a chess grandmaster
Major development in the field of recipe substitutions
Trying to chop an onion on the first try for the fifth time
I now know exactly one thing about pasta water
Happily losing track of time over secret ingredients
Learning how to save a sauce without the dramatic soundtrack
Taking simmer times far too seriously for a hobby
My brain has reserved a whole shelf for knife skills
There's a nonzero chance I'll plate dinner today
My inner critic has notes about garlic portions
Making room in my brain for crispy potatoes
Attempting to cook without measuring using vibes and a healthy respect for gravity
My new personality is mostly onion chopping
Some light detective work involving pan sauces
My current side quest is to season to taste
The tiny details of spice racks have my full attention
Considering a minor in dinner plans
Pretty confident I can flip a pancake in a montage
The rabbit hole marked cast iron has a basement
I can explain recipe substitutions right up until someone asks
Learning to chop an onion at the speed of trial and error
Putting pasta water on my imaginary exam
Today I learned there's a wrong way to think about secret ingredients
Deciding whether I really need to save a sauce
Finding out where simmer times fits in the grand scheme of things
My five-minute phase with knife skills continues
I'd settle for knowing how to plate dinner on weekends
Forming a highly specific opinion about garlic portions
Apparently crispy potatoes can fill an entire afternoon
Sketching out a wildly optimistic plan to cook without measuring
There's a surprising amount of drama in onion chopping
Spending my last two brain cells on pan sauces
Step two is to season to taste. Still looking for step one.
I owe spice racks a formal apology
If anyone asks, I'm researching dinner plans
Building up the nerve to flip a pancake
Learning just enough about cast iron to be annoying
Unexpectedly invested in the finer points of recipe substitutions
Starting to suspect I can chop an onion
Today's detour involves pasta water
It's all fun and games until someone mentions secret ingredients
My imaginary coach says I can save a sauce
Filing simmer times under things I suddenly care about
Unexpected character development courtesy of knife skills
Taking the scenic route to learning how to plate dinner
I brought a snack to the discussion about garlic portions
Somewhere between curious and obsessed with crispy potatoes
This might be the day I finally cook without measuring
Today's special is onion chopping with a side of confusion
My calendar did not account for pan sauces
On a mission to season to taste with style points
This was supposed to be a quick look at spice racks
The plot thickens around dinner plans
My plan to flip a pancake now has subplots
'@ -split '\r?\n'
$phrases['video-gardening'] = @'
Watching a garden grow at playback speed
Learning what my plants have been trying to tell me
Taking notes from people who keep basil alive
Getting the dirt on gardening
Quietly rooting for a happy ending involving pruning shears
Practicing my thoughtful nod during the bit about plant cuttings
My current side quest is to grow a tomato
I blinked and now I have opinions on soil quality
I didn't expect to have a favorite part of tomato plants
Today's stretch goal is to start seeds
Attending a very informal seminar on watering schedules
A perfectly normal amount of interest in compost
I'd settle for knowing how to repot a plant on weekends
Taking root systems far too seriously for a hobby
The saga of herb gardens continues
Step one in my plan to spot a weed is looking confident
Happily losing track of time over garden pests
Filing seed packets under things I suddenly care about
The quest to keep basil alive just got a sequel
An oddly satisfying moment for fans of raised beds
The group project is houseplants. The group is me.
Sketching out a wildly optimistic plan to prune a shrub
My five-minute phase with pruning shears continues
Apparently plant cuttings can fill an entire afternoon
Quietly figuring out how to grow a tomato
The unofficial fan club for soil quality is now in session
The unofficial verdict on tomato plants is still out
My imaginary coach says I can start seeds
Updating my wildly inaccurate mental model of watering schedules
My attention span made an exception for compost
On a mission to repot a plant with style points
Tiny plot twist involving root systems
The real mystery here is herb gardens
I can probably spot a weed if nobody watches
Turns out there's homework on garden pests
The tiny details of seed packets have my full attention
Getting a little better at pretending I can keep basil alive
An unscheduled deep dive into raised beds
I thought I understood houseplants. Cute.
Trying to prune a shrub like I meant to do it all along
Somehow this counts as research into pruning shears
The plot thickens around plant cuttings
Trying to grow a tomato on the first try for the fifth time
Adding soil quality to my trivia-night arsenal
The jury is still deliberating on tomato plants
Getting dangerously close to knowing how to start seeds
I now know exactly one thing about watering schedules
Trying to act casual about compost
I'm at the part where I pretend I can repot a plant
This side quest is sponsored by root systems
Forming a highly specific opinion about herb gardens
The urge to spot a weed is winning
Unexpectedly invested in the finer points of garden pests
Finding out where seed packets fits in the grand scheme of things
Rehearsing how to keep basil alive in my head
Pretty sure raised beds will be on the final
I have questions about houseplants and a suspicious amount of time
I could prune a shrub in theory. Heavy emphasis on theory.
Taking notes on pruning shears like there's prize money
At this rate I'll dream about plant cuttings
My inner optimist thinks I can grow a tomato
Investigating soil quality with absolutely no credentials
The rabbit hole marked tomato plants has a basement
Building up the nerve to start seeds
Taking a scenic detour through watering schedules
Making room in my brain for compost
One tiny breakthrough and I might actually repot a plant
My inner nerd just discovered root systems
Some light detective work involving herb gardens
My backup plan is to spot a weed tomorrow
It's all fun and games until someone mentions garden pests
The first rule of seed packets is apparently complicated
Trying to keep basil alive before I forget why
Mentally preparing a slideshow about raised beds
Making houseplants tomorrow's fun fact
Watching my plans to prune a shrub get more elaborate
Collecting fun facts about pruning shears like rare coins
A whole new appreciation for plant cuttings just dropped
It takes a village to teach me how to grow a tomato
My degree in soil quality is pending a snack break
Spending my last two brain cells on tomato plants
I'd like to start seeds before the next ice age
I owe watering schedules a formal apology
A brief obsession with compost, now in overtime
Aiming to repot a plant with minimal plot twists
Pondering root systems with the intensity of a chess grandmaster
I can explain herb gardens right up until someone asks
Trying to spot a weed before the coffee wears off
My best guess about garden pests has been humbled
Suddenly fascinated by the economics of seed packets
Preparing to keep basil alive with unreasonable confidence
I could probably talk about raised beds for eleven seconds
Waiting for the part where houseplants makes sense
I may have exaggerated my ability to prune a shrub
Putting pruning shears on my imaginary exam
Today I learned there's a wrong way to think about plant cuttings
There's a nonzero chance I'll grow a tomato today
Major development in the field of soil quality
No one told me tomato plants would have lore
Learning to start seeds at the speed of trial and error
'@ -split '\r?\n'
$phrases['video-camping'] = @'
Watching the great outdoors from the great indoors
Learning tent logistics from a comfortable chair
Checking out campsites with excellent buffering
Enjoying a mosquito-free camping video
An oddly satisfying moment for fans of campsite views
Today's special is tent stakes with a side of confusion
Trying to sleep outdoors without making it a whole thing
Asking the big questions about rain flies
I didn't expect to have a favorite part of campfire coffee
Watching my plans to find a level campsite get more elaborate
The first rule of sleeping bags is apparently complicated
Tiny plot twist involving hammocks
I was told it would be easy to pack light
I blinked and now I have opinions on mosquitoes
An extremely unofficial review of trail snacks
The sleeping bag has outgrown its bag
Adding waterproof socks to my trivia-night arsenal
Just found out camp stoves can start an argument
Building up the nerve to pitch a tent
Taking notes on backpack weight like there's prize money
If anyone asks, I'm researching forest shelters
I may have exaggerated my ability to brew camp coffee
Investigating campsite views with absolutely no credentials
My attention span made an exception for tent stakes
Making it look surprisingly difficult to sleep outdoors
Finding out where rain flies fits in the grand scheme of things
Apparently campfire coffee can fill an entire afternoon
I have a perfectly good reason to find a level campsite. Probably.
Opening a one-person debate about sleeping bags
Suddenly fascinated by the economics of hammocks
One tiny breakthrough and I might actually pack light
My calendar did not account for mosquitoes
The rabbit hole marked trail snacks has a basement
I can probably fold a sleeping bag if nobody watches
Suddenly fluent in three new terms for waterproof socks
Making room in my brain for camp stoves
The first few attempts to pitch a tent were strictly for science
It's all fun and games until someone mentions backpack weight
Waiting for the part where forest shelters makes sense
Trying to brew camp coffee like I meant to do it all along
At this rate I'll dream about campsite views
Making tent stakes tomorrow's fun fact
I'd like to sleep outdoors before the next ice age
The real mystery here is rain flies
Giving campfire coffee the attention my laundry deserves
I'd settle for knowing how to find a level campsite on weekends
The saga of sleeping bags continues
Coffee in hand, hammocks on the agenda
My backup plan is to pack light tomorrow
Putting mosquitoes on my imaginary exam
Practicing my thoughtful nod during the bit about trail snacks
Giving myself partial credit for trying to fold a sleeping bag
My inner nerd just discovered waterproof socks
Taking camp stoves far too seriously for a hobby
I could pitch a tent in theory. Heavy emphasis on theory.
I have officially underestimated backpack weight
Currently in the beginner division of forest shelters
Getting a little better at pretending I can brew camp coffee
Currently outnumbered by opinions on campsite views
I now know exactly one thing about tent stakes
Trying to sleep outdoors before the coffee wears off
The plot thickens around rain flies
Forming a highly specific opinion about campfire coffee
Turns out there's a trick to learning how to find a level campsite
Learning just enough about sleeping bags to be annoying
Who knew there were factions within the world of hammocks?
Rehearsing how to pack light in my head
Here's where mosquitoes gets interesting
My new personality is mostly trail snacks
Step two is to fold a sleeping bag. Still looking for step one.
Happily losing track of time over waterproof socks
Filing camp stoves under things I suddenly care about
Working out how to pitch a tent the long way
I came for answers and stayed for backpack weight
My five-minute phase with forest shelters continues
Step one in my plan to brew camp coffee is looking confident
My brain has reserved a whole shelf for campsite views
Trying to act casual about tent stakes
Pretty confident I can sleep outdoors in a montage
Updating my wildly inaccurate mental model of rain flies
No pop quiz on campfire coffee yet, thankfully
Today's stretch goal is to find a level campsite
Putting the rest of the world on hold for sleeping bags
My best guess about hammocks has been humbled
My inner optimist thinks I can pack light
Attending a very informal seminar on mosquitoes
Today I learned there's a wrong way to think about trail snacks
Setting a personal best for time spent trying to fold a sleeping bag
No one told me waterproof socks would have lore
This was supposed to be a quick look at camp stoves
Hoping muscle memory knows how to pitch a tent
My degree in backpack weight is pending a snack break
A moment of silence for my old theory about forest shelters
Learning to brew camp coffee at the speed of trial and error
Learning the local dialect of campsite views
My brain just opened another tab for tent stakes
Practicing how to sleep outdoors in case of trivia night
A perfectly normal amount of interest in rain flies
Turns out there's homework on campfire coffee
Collecting increasingly specific advice on how to find a level campsite
'@ -split '\r?\n'
$phrases['video-fishing'] = @'
Watching fish outsmart expensive equipment
Getting hooked on fishing videos
Learning the patient art of staring at water
Watching a fishing story gather evidence
Putting fishing spots on my imaginary exam
Who knew there were factions within the world of fly rods?
About to pick a lure, give or take a learning curve
My inner nerd just discovered tackle boxes
I could probably talk about fish stories for eleven seconds
This might be the day I finally tie a fishing knot
The real mystery here is river currents
Trying to act casual about bait choices
Finding out how many steps it takes to untangle a reel
My five-minute phase with fishing knots continues
Turns out there's homework on spinning reels
Preparing to outsmart a trout with unreasonable confidence
Unexpected character development courtesy of early mornings
Here's where casting distance gets interesting
Trying to catch a bass like I meant to do it all along
Practicing my thoughtful nod during the bit about catch sizes
My inner critic has notes about bass lures
Step two is to cast a line. Still looking for step one.
Learning just enough about fishing spots to be annoying
Today I learned there's a wrong way to think about fly rods
Taking the scenic route to learning how to pick a lure
Happily losing track of time over tackle boxes
I have questions about fish stories and a suspicious amount of time
Building up the nerve to tie a fishing knot
I brought a snack to the discussion about river currents
Currently in the beginner division of bait choices
Trying to untangle a reel before I forget why
The rabbit hole marked fishing knots has a basement
Making spinning reels tomorrow's fun fact
Starting to suspect I can outsmart a trout
If anyone asks, I'm researching early mornings
A brief obsession with casting distance, now in overtime
Who knew it took this much patience to catch a bass?
Pretty sure catch sizes will be on the final
Taking a scenic detour through bass lures
My inner optimist thinks I can cast a line
Apparently fishing spots can fill an entire afternoon
One quick look at fly rods, three hours ago
I'd like to pick a lure before the next ice age
Some light detective work involving tackle boxes
Investigating fish stories with absolutely no credentials
One tiny breakthrough and I might actually tie a fishing knot
Pondering river currents with the intensity of a chess grandmaster
No one told me bait choices would have lore
I'd settle for knowing how to untangle a reel on weekends
Today's special is fishing knots with a side of confusion
My calendar did not account for spinning reels
Hoping muscle memory knows how to outsmart a trout
I didn't expect to have a favorite part of early mornings
I blinked and now I have opinions on casting distance
I have a perfectly good reason to catch a bass. Probably.
Collecting fun facts about catch sizes like rare coins
Putting the rest of the world on hold for bass lures
Collecting increasingly specific advice on how to cast a line
Suddenly fluent in three new terms for fishing spots
A moment of silence for my old theory about fly rods
My current side quest is to pick a lure
Waiting for the part where tackle boxes makes sense
My brain just opened another tab for fish stories
Attempting to tie a fishing knot using vibes and a healthy respect for gravity
The unofficial verdict on river currents is still out
Considering a minor in bait choices
Making it look surprisingly difficult to untangle a reel
My attention span made an exception for fishing knots
Somewhere between curious and obsessed with spinning reels
Trying to outsmart a trout before the coffee wears off
Somehow this counts as research into early mornings
Adding casting distance to my trivia-night arsenal
I could catch a bass in theory. Heavy emphasis on theory.
I have officially underestimated catch sizes
I came for answers and stayed for bass lures
The first few attempts to cast a line were strictly for science
Making room in my brain for fishing spots
Learning the local dialect of fly rods
Trying to pick a lure on the first try for the fifth time
Major development in the field of tackle boxes
I thought I understood fish stories. Cute.
Trying to tie a fishing knot without making it a whole thing
The jury is still deliberating on river currents
Suddenly fascinated by the economics of bait choices
I'm at the part where I pretend I can untangle a reel
Forming a highly specific opinion about fishing knots
No pop quiz on spinning reels yet, thankfully
Quietly figuring out how to outsmart a trout
Just found out early mornings can start an argument
The first rule of casting distance is apparently complicated
Watching my plans to catch a bass get more elaborate
An oddly satisfying moment for fans of catch sizes
Giving bass lures a suspiciously thorough second look
Deciding whether I really need to cast a line
This side quest is sponsored by fishing spots
Filing fly rods under things I suddenly care about
There's a nonzero chance I'll pick a lure today
Opening a one-person debate about tackle boxes
There's a surprising amount of drama in fish stories
The urge to tie a fishing knot is winning
'@ -split '\r?\n'
$phrases['video-photography'] = @'
Watching photographers negotiate with light
Learning how to make the background blurry on purpose
Getting a little exposure to photography
Studying the fine art of waiting for golden hour
Major development in the field of exposure settings
I can explain photo edits right up until someone asks
There's a nonzero chance I'll freeze motion today
Putting portrait lighting on my imaginary exam
Collecting fun facts about camera lenses like rare coins
Aiming to catch the light with minimal plot twists
The real mystery here is film grain
Quietly rooting for a happy ending involving golden hour
My plan to shoot in manual now has subplots
The unofficial verdict on shutter speeds is still out
Forming a highly specific opinion about lens caps
Step one in my plan to focus a lens is looking confident
Unexpectedly invested in the finer points of photo composition
Taking notes on white balance like there's prize money
Trying to find the right angle without making it a whole thing
Today's detour involves tripods
I brought a snack to the discussion about blurry backgrounds
Learning how to frame a shot without the dramatic soundtrack
Spending my last two brain cells on exposure settings
I blinked and now I have opinions on photo edits
Practicing how to freeze motion in case of trivia night
The first rule of portrait lighting is apparently complicated
Finding out where camera lenses fits in the grand scheme of things
One tiny breakthrough and I might actually catch the light
My degree in film grain is pending a snack break
Happily losing track of time over golden hour
Trying to shoot in manual before I forget why
A whole new appreciation for shutter speeds just dropped
Unexpected character development courtesy of lens caps
I could focus a lens in theory. Heavy emphasis on theory.
Considering a minor in photo composition
I came for answers and stayed for white balance
Rehearsing how to find the right angle in my head
I now know exactly one thing about tripods
The rabbit hole marked blurry backgrounds has a basement
Making it look surprisingly difficult to frame a shot
Who knew there were factions within the world of exposure settings?
Waiting for the part where photo edits makes sense
Working out how to freeze motion the long way
Taking portrait lighting far too seriously for a hobby
An oddly satisfying moment for fans of camera lenses
Trying to catch the light on the first try for the fifth time
Some light detective work involving film grain
My brain has reserved a whole shelf for golden hour
My current side quest is to shoot in manual
Taking a scenic detour through shutter speeds
Investigating lens caps with absolutely no credentials
Trying to focus a lens like I meant to do it all along
I could probably talk about photo composition for eleven seconds
The saga of white balance continues
I may have exaggerated my ability to find the right angle
I have questions about tripods and a suspicious amount of time
Filing blurry backgrounds under things I suddenly care about
I can probably frame a shot if nobody watches
Giving exposure settings a suspiciously thorough second look
The plot thickens around photo edits
Turns out there's a trick to learning how to freeze motion
Making room in my brain for portrait lighting
Somewhere between curious and obsessed with camera lenses
My imaginary coach says I can catch the light
One quick look at film grain, three hours ago
The tiny details of golden hour have my full attention
Today's stretch goal is to shoot in manual
A moment of silence for my old theory about shutter speeds
Pretty sure lens caps will be on the final
I'm at the part where I pretend I can focus a lens
Currently outnumbered by opinions on photo composition
My best guess about white balance has been humbled
Who knew it took this much patience to find the right angle?
An extremely unofficial review of tripods
Practicing my thoughtful nod during the bit about blurry backgrounds
Starting to suspect I can frame a shot
My new personality is mostly exposure settings
Suddenly fluent in three new terms for photo edits
The urge to freeze motion is winning
I didn't expect to have a favorite part of portrait lighting
Opening a one-person debate about camera lenses
Finding out how many steps it takes to catch the light
Making film grain tomorrow's fun fact
Trying to act casual about golden hour
Getting dangerously close to knowing how to shoot in manual
Pondering shutter speeds with the intensity of a chess grandmaster
My brain just opened another tab for lens caps
On a mission to focus a lens with style points
An unscheduled deep dive into photo composition
Here's where white balance gets interesting
Preparing to find the right angle with unreasonable confidence
If anyone asks, I'm researching tripods
Putting the rest of the world on hold for blurry backgrounds
Learning to frame a shot at the speed of trial and error
The group project is exposure settings. The group is me.
Attending a very informal seminar on photo edits
Taking the scenic route to learning how to freeze motion
Just found out portrait lighting can start an argument
My inner critic has notes about camera lenses
Step two is to catch the light. Still looking for step one.
'@ -split '\r?\n'
$phrases['video-painting'] = @'
Watching a blank canvas develop opinions
Learning how many blues fit in one sky
Watching paint dry with surprisingly good pacing
Taking notes on brushwork from the cheap seats
There's a surprising amount of drama in acrylics
A perfectly normal amount of interest in blank canvases
Getting a little better at pretending I can paint a cloud
Adding brush strokes to my trivia-night arsenal
A brief obsession with shadows, now in overtime
On a mission to mix a decent green with style points
Who knew there were factions within the world of paint splatter?
The first rule of oil paints is apparently complicated
Building up the nerve to blend a sunset
A whole new appreciation for cloud shapes just dropped
Considering a minor in color theory
Practicing how to clean a brush in case of trivia night
The plot thickens around landscape studies
There goes my plan to spend less time on watercolors
Who knew it took this much patience to shade a portrait?
Attending a very informal seminar on paint palettes
Suddenly fascinated by the economics of paint mixing
Learning to paint a straight line at the speed of trial and error
I didn't expect to have a favorite part of acrylics
Asking the big questions about blank canvases
My imaginary coach says I can paint a cloud
Learning just enough about brush strokes to be annoying
It's all fun and games until someone mentions shadows
Step one in my plan to mix a decent green is looking confident
Filing paint splatter under things I suddenly care about
Investigating oil paints with absolutely no credentials
About to blend a sunset, give or take a learning curve
I can explain cloud shapes right up until someone asks
A moment of silence for my old theory about color theory
There's a nonzero chance I'll clean a brush today
An unscheduled deep dive into landscape studies
Unexpected character development courtesy of watercolors
It takes a village to teach me how to shade a portrait
I now know exactly one thing about paint palettes
The saga of paint mixing continues
My current side quest is to paint a straight line
This side quest is sponsored by acrylics
Taking a scenic detour through blank canvases
Quietly figuring out how to paint a cloud
Tiny plot twist involving brush strokes
Opening a one-person debate about shadows
I'd like to mix a decent green before the next ice age
No pop quiz on paint splatter yet, thankfully
My inner nerd just discovered oil paints
Starting to suspect I can blend a sunset
The jury is still deliberating on cloud shapes
I came for answers and stayed for color theory
Giving myself partial credit for trying to clean a brush
Today I learned there's a wrong way to think about landscape studies
I have questions about watercolors and a suspicious amount of time
Rehearsing how to shade a portrait in my head
Giving paint palettes the attention my laundry deserves
My best guess about paint mixing has been humbled
Pretty confident I can paint a straight line in a montage
The unofficial verdict on acrylics is still out
The group project is blank canvases. The group is me.
Making it look surprisingly difficult to paint a cloud
I blinked and now I have opinions on brush strokes
Happily losing track of time over shadows
Trying to mix a decent green like I meant to do it all along
My five-minute phase with paint splatter continues
Suddenly fluent in three new terms for oil paints
I could blend a sunset in theory. Heavy emphasis on theory.
My degree in cloud shapes is pending a snack break
Putting the rest of the world on hold for color theory
Hoping muscle memory knows how to clean a brush
The unofficial fan club for landscape studies is now in session
My brain just opened another tab for watercolors
One more shadow and this portrait needs a flashlight
Coffee in hand, paint palettes on the agenda
Learning the local dialect of paint mixing
Collecting increasingly specific advice on how to paint a straight line
Unexpectedly invested in the finer points of acrylics
I could probably talk about blank canvases for eleven seconds
Preparing to paint a cloud with unreasonable confidence
Making room in my brain for brush strokes
Mentally preparing a slideshow about shadows
I can probably mix a decent green if nobody watches
Some light detective work involving paint splatter
My calendar did not account for oil paints
Sketching out a wildly optimistic plan to blend a sunset
Putting cloud shapes on my imaginary exam
Practicing my thoughtful nod during the bit about color theory
Almost qualified to clean a brush with supervision
I owe landscape studies a formal apology
Currently outnumbered by opinions on watercolors
Taking the scenic route to learning how to shade a portrait
Updating my wildly inaccurate mental model of paint palettes
My inner critic has notes about paint mixing
I'd settle for knowing how to paint a straight line on weekends
Apparently acrylics can fill an entire afternoon
I brought a snack to the discussion about blank canvases
I have a perfectly good reason to paint a cloud. Probably.
Finding out where brush strokes fits in the grand scheme of things
Today's special is shadows with a side of confusion
Today's stretch goal is to mix a decent green
'@ -split '\r?\n'
$phrases['video-music production'] = @'
Watching a beat go from loop to obsession
Learning where the bass has been hiding
Watching one track turn into forty
Studying the art of moving one audio slider
No one told me drum loops would have lore
Adding bass lines to my trivia-night arsenal
Setting a personal best for time spent trying to time a drum fill
Here's where MIDI keyboards gets interesting
My brain has reserved a whole shelf for beat drops
My current side quest is to mix a vocal
Following a very promising lead on studio monitors
Learning just enough about audio plugins to be annoying
Trying to master a track like I meant to do it all along
Making snare sounds tomorrow's fun fact
I came for answers and stayed for sample packs
Watching my plans to layer a synth get more elaborate
Waiting for the part where compression settings makes sense
This was supposed to be a quick look at reverb tails
Sketching out a wildly optimistic plan to build a beat
I can explain synth patches right up until someone asks
Giving vocal tracks the attention my laundry deserves
Today's stretch goal is to find the bass
The tiny details of drum loops have my full attention
Quietly rooting for a happy ending involving bass lines
There's a nonzero chance I'll time a drum fill today
Putting MIDI keyboards on my imaginary exam
Spending my last two brain cells on beat drops
Pretty confident I can mix a vocal in a montage
It's all fun and games until someone mentions studio monitors
An extremely unofficial review of audio plugins
Getting dangerously close to knowing how to master a track
Taking notes on snare sounds like there's prize money
Suddenly fascinated by the economics of sample packs
Negotiating with my attention span to layer a synth
Learning the local dialect of compression settings
I owe reverb tails a formal apology
My backup plan is to build a beat tomorrow
Finding out where synth patches fits in the grand scheme of things
I now know exactly one thing about vocal tracks
The bass was hiding under the drums
Investigating drum loops with absolutely no credentials
Tiny plot twist involving bass lines
This might be the day I finally time a drum fill
Pretty sure MIDI keyboards will be on the final
Happily losing track of time over beat drops
I can probably mix a vocal if nobody watches
Practicing my thoughtful nod during the bit about studio monitors
Pondering audio plugins with the intensity of a chess grandmaster
I could master a track in theory. Heavy emphasis on theory.
Giving snare sounds a suspiciously thorough second look
Taking a scenic detour through sample packs
Turns out there's a trick to learning how to layer a synth
Today's detour involves compression settings
Putting the rest of the world on hold for reverb tails
Starting to suspect I can build a beat
Taking synth patches far too seriously for a hobby
Some light detective work involving vocal tracks
I have a perfectly good reason to find the bass. Probably.
I have questions about drum loops and a suspicious amount of time
I blinked and now I have opinions on bass lines
Taking the scenic route to learning how to time a drum fill
I brought a snack to the discussion about MIDI keyboards
My best guess about beat drops has been humbled
Making it look surprisingly difficult to mix a vocal
Filing studio monitors under things I suddenly care about
A whole new appreciation for audio plugins just dropped
Hoping muscle memory knows how to master a track
My attention span made an exception for snare sounds
I could probably talk about sample packs for eleven seconds
Step two is to layer a synth. Still looking for step one.
My brain just opened another tab for compression settings
Somewhere between curious and obsessed with reverb tails
I'd like to build a beat before the next ice age
Who knew there were factions within the world of synth patches?
Today's special is vocal tracks with a side of confusion
One tiny breakthrough and I might actually find the bass
My new personality is mostly drum loops
I thought I understood bass lines. Cute.
Trying to time a drum fill on the first try for the fifth time
My five-minute phase with MIDI keyboards continues
The plot thickens around beat drops
Quietly figuring out how to mix a vocal
Major development in the field of studio monitors
Suddenly fluent in three new terms for audio plugins
My imaginary coach says I can master a track
Unexpectedly invested in the finer points of snare sounds
Updating my wildly inaccurate mental model of sample packs
The urge to layer a synth is winning
My inner nerd just discovered compression settings
Asking the big questions about reverb tails
Almost qualified to build a beat with supervision
Trying to act casual about synth patches
There's a surprising amount of drama in vocal tracks
Step one in my plan to find the bass is looking confident
I didn't expect to have a favorite part of drum loops
Today I learned there's a wrong way to think about bass lines
The first few attempts to time a drum fill were strictly for science
I have officially underestimated MIDI keyboards
The unofficial fan club for beat drops is now in session
Preparing to mix a vocal with unreasonable confidence
'@ -split '\r?\n'
$phrases['video-astronomy'] = @'
Looking up at the universe through a browser
Watching space make my problems look tiny
Catching up on news from light-years ago
Exploring the cosmos without leaving orbit
Suddenly fascinated by the economics of meteor showers
Tiny plot twist involving cosmic dust
Hoping muscle memory knows how to find a constellation
I could probably talk about moon craters for eleven seconds
Collecting fun facts about alien planets like rare coins
I could spot a planet in theory. Heavy emphasis on theory.
Taking notes on space telescopes like there's prize money
A whole new appreciation for black holes just dropped
The first few attempts to explain a black hole were strictly for science
A brief obsession with Saturn's rings, now in overtime
Following a very promising lead on solar flares
Giving myself partial credit for trying to measure a light year
No one told me planetary orbits would have lore
Putting neutron stars on my imaginary exam
It takes a village to teach me how to track a comet
I now know exactly one thing about distant galaxies
I came for answers and stayed for light years
My backup plan is to focus a telescope tomorrow
My inner critic has notes about meteor showers
I blinked and now I have opinions on cosmic dust
Today's stretch goal is to find a constellation
Some light detective work involving moon craters
The unofficial fan club for alien planets is now in session
My current side quest is to spot a planet
A moment of silence for my old theory about space telescopes
Spending my last two brain cells on black holes
My explanation disappeared into the black hole
Pretty sure Saturn's rings will be on the final
My new personality is mostly solar flares
On a mission to measure a light year with style points
Today's special is planetary orbits with a side of confusion
My inner nerd just discovered neutron stars
Quietly figuring out how to track a comet
I have officially underestimated distant galaxies
Finding out where light years fits in the grand scheme of things
Learning to focus a telescope at the speed of trial and error
An oddly satisfying moment for fans of meteor showers
Learning just enough about cosmic dust to be annoying
Turns out there's a trick to learning how to find a constellation
Here's where moon craters gets interesting
Pondering alien planets with the intensity of a chess grandmaster
Trying to spot a planet on the first try for the fifth time
Coffee in hand, space telescopes on the agenda
Adding black holes to my trivia-night arsenal
My imaginary coach says I can explain a black hole
Waiting for the part where Saturn's rings makes sense
My degree in solar flares is pending a snack break
I have a perfectly good reason to measure a light year. Probably.
Asking the big questions about planetary orbits
Somewhere between curious and obsessed with neutron stars
Finding out how many steps it takes to track a comet
My attention span made an exception for distant galaxies
My five-minute phase with light years continues
Negotiating with my attention span to focus a telescope
One quick look at meteor showers, three hours ago
Currently in the beginner division of cosmic dust
Who knew it took this much patience to find a constellation?
Turns out there's homework on moon craters
This was supposed to be a quick look at alien planets
My plan to spot a planet now has subplots
Opening a one-person debate about space telescopes
Today's detour involves black holes
One tiny breakthrough and I might actually explain a black hole
Forming a highly specific opinion about Saturn's rings
Putting the rest of the world on hold for solar flares
This might be the day I finally measure a light year
The first rule of planetary orbits is apparently complicated
Somehow this counts as research into neutron stars
Trying to track a comet without making it a whole thing
The jury is still deliberating on distant galaxies
The group project is light years. The group is me.
Trying to focus a telescope like I meant to do it all along
Giving meteor showers the attention my laundry deserves
The real mystery here is cosmic dust
Trying to find a constellation before I forget why
Investigating moon craters with absolutely no credentials
My brain just opened another tab for alien planets
Pretty confident I can spot a planet in a montage
The rabbit hole marked space telescopes has a basement
Happily losing track of time over black holes
Taking the scenic route to learning how to explain a black hole
My best guess about Saturn's rings has been humbled
Attending a very informal seminar on solar flares
Getting dangerously close to knowing how to measure a light year
Mentally preparing a slideshow about planetary orbits
Quietly rooting for a happy ending involving neutron stars
Deciding whether I really need to track a comet
My calendar did not account for distant galaxies
Suddenly fluent in three new terms for light years
Getting a little better at pretending I can focus a telescope
I have questions about meteor showers and a suspicious amount of time
Apparently cosmic dust can fill an entire afternoon
Step two is to find a constellation. Still looking for step one.
Just found out moon craters can start an argument
Practicing my thoughtful nod during the bit about alien planets
Trying to spot a planet before the coffee wears off
'@ -split '\r?\n'
$phrases['video-history'] = @'
Catching up on a few centuries of backstory
Watching history repeat on demand
Learning who started it, historically speaking
Going down a rabbit hole with footnotes
Trying to act casual about lost cities
The unofficial verdict on ancient inventions is still out
Taking the scenic route to learning how to date a ruin
I came for answers and stayed for archaeology
No one told me old trade routes would have lore
I'd like to trace an empire before the next ice age
There's a surprising amount of drama in historical footnotes
The tiny details of ancient empires have my full attention
Today's stretch goal is to read an ancient map
The unofficial fan club for ancient ruins is now in session
I brought a snack to the discussion about castle logistics
I can probably recognize a dynasty if nobody watches
If anyone asks, I'm researching royal feuds
This was supposed to be a quick look at missing artifacts
Trying to remember which century before the coffee wears off
Investigating centuries of drama with absolutely no credentials
Somehow this counts as research into medieval maps
Sketching out a wildly optimistic plan to keep the kings straight
It's all fun and games until someone mentions lost cities
My brain just opened another tab for ancient inventions
This might be the day I finally date a ruin
The jury is still deliberating on archaeology
Waiting for the part where old trade routes makes sense
Building up the nerve to trace an empire
My five-minute phase with historical footnotes continues
Attending a very informal seminar on ancient empires
Almost qualified to read an ancient map with supervision
I owe ancient ruins a formal apology
Taking a scenic detour through castle logistics
Trying to recognize a dynasty before I forget why
Quietly rooting for a happy ending involving royal feuds
An oddly satisfying moment for fans of missing artifacts
Trying to remember which century without making it a whole thing
My brain has reserved a whole shelf for centuries of drama
I blinked and now I have opinions on medieval maps
Working out how to keep the kings straight the long way
My best guess about lost cities has been humbled
Unexpected character development courtesy of ancient inventions
Watching my plans to date a ruin get more elaborate
Unexpectedly invested in the finer points of archaeology
Today's special is old trade routes with a side of confusion
Aiming to trace an empire with minimal plot twists
My new personality is mostly historical footnotes
My degree in ancient empires is pending a snack break
Giving myself partial credit for trying to read an ancient map
No pop quiz on ancient ruins yet, thankfully
This side quest is sponsored by castle logistics
I have a perfectly good reason to recognize a dynasty. Probably.
Following a very promising lead on royal feuds
Tiny plot twist involving missing artifacts
It takes a village to teach me how to remember which century
My calendar did not account for centuries of drama
Happily losing track of time over medieval maps
My current side quest is to keep the kings straight
A perfectly normal amount of interest in lost cities
Suddenly fascinated by the economics of ancient inventions
I may have exaggerated my ability to date a ruin
Learning just enough about archaeology to be annoying
Today I learned there's a wrong way to think about old trade routes
Learning to trace an empire at the speed of trial and error
At this rate I'll dream about historical footnotes
Currently outnumbered by opinions on ancient empires
Pretty confident I can read an ancient map in a montage
Finding out where ancient ruins fits in the grand scheme of things
I didn't expect to have a favorite part of castle logistics
Trying to recognize a dynasty on the first try for the fifth time
My inner critic has notes about royal feuds
Considering a minor in missing artifacts
The urge to remember which century is winning
My attention span made an exception for centuries of drama
Practicing my thoughtful nod during the bit about medieval maps
I'd settle for knowing how to keep the kings straight on weekends
The first rule of lost cities is apparently complicated
Here's where ancient inventions gets interesting
There's a nonzero chance I'll date a ruin today
The group project is archaeology. The group is me.
I could probably talk about old trade routes for eleven seconds
Collecting increasingly specific advice on how to trace an empire
A whole new appreciation for historical footnotes just dropped
Making ancient empires tomorrow's fun fact
Getting dangerously close to knowing how to read an ancient map
A moment of silence for my old theory about ancient ruins
Taking castle logistics far too seriously for a hobby
The family tree just became a dynasty
Pondering royal feuds with the intensity of a chess grandmaster
Taking notes on missing artifacts like there's prize money
Preparing to remember which century with unreasonable confidence
Somewhere between curious and obsessed with centuries of drama
Coffee in hand, medieval maps on the agenda
Trying to keep the kings straight like I meant to do it all along
Giving lost cities the attention my laundry deserves
Collecting fun facts about ancient inventions like rare coins
Quietly figuring out how to date a ruin
Some light detective work involving archaeology
An extremely unofficial review of old trade routes
Deciding whether I really need to trace an empire
'@ -split '\r?\n'
$phrases['video-restoration'] = @'
Watching rust lose a long-standing argument
Waiting for the before shot to become the after
Watching old things get a second first impression
Learning just how much dirt was structural
Making room in my brain for old paint
My brain just opened another tab for old hinges
Starting to suspect I can save a rusty tool
The unofficial verdict on antique tools is still out
Considering a minor in rust removal
Quietly figuring out how to remove decades of grime
My new personality is mostly hidden maker marks
I owe faded labels a formal apology
It takes a village to teach me how to match the original paint
The saga of vintage machines continues
A whole new appreciation for original finishes just dropped
Practicing how to spot a hidden screw in case of trivia night
The group project is brass fittings. The group is me.
Today's special is polishing compounds with a side of confusion
My backup plan is to polish old brass tomorrow
One quick look at sandblasting, three hours ago
Pondering stuck screws with the intensity of a chess grandmaster
My plan to restore a hinge now has subplots
It's all fun and games until someone mentions old paint
I blinked and now I have opinions on old hinges
Today's stretch goal is to save a rusty tool
My inner critic has notes about antique tools
Coffee in hand, rust removal on the agenda
I'd settle for knowing how to remove decades of grime on weekends
Some light detective work involving hidden maker marks
Today I learned there's a wrong way to think about faded labels
This might be the day I finally match the original paint
At this rate I'll dream about vintage machines
A moment of silence for my old theory about original finishes
Trying to spot a hidden screw like I meant to do it all along
An extremely unofficial review of brass fittings
There's a surprising amount of drama in polishing compounds
I'm at the part where I pretend I can polish old brass
There goes my plan to spend less time on sandblasting
I didn't expect to have a favorite part of stuck screws
I may have exaggerated my ability to restore a hinge
Practicing my thoughtful nod during the bit about old paint
Following a very promising lead on old hinges
Step two is to save a rusty tool. Still looking for step one.
I thought I understood antique tools. Cute.
No pop quiz on rust removal yet, thankfully
Finding out how many steps it takes to remove decades of grime
Putting the rest of the world on hold for hidden maker marks
This side quest is sponsored by faded labels
On a mission to match the original paint with style points
The tiny details of vintage machines have my full attention
The real mystery here is original finishes
The quest to spot a hidden screw just got a sequel
Just found out brass fittings can start an argument
No one told me polishing compounds would have lore
Collecting increasingly specific advice on how to polish old brass
Making sandblasting tomorrow's fun fact
Adding stuck screws to my trivia-night arsenal
Trying to restore a hinge on the first try for the fifth time
Learning the local dialect of old paint
Taking old hinges far too seriously for a hobby
The urge to save a rusty tool is winning
Quietly rooting for a happy ending involving antique tools
Here's where rust removal gets interesting
Working out how to remove decades of grime the long way
Tiny plot twist involving hidden maker marks
Somewhere between curious and obsessed with faded labels
I could match the original paint in theory. Heavy emphasis on theory.
This was supposed to be a quick look at vintage machines
My inner nerd just discovered original finishes
Learning to spot a hidden screw at the speed of trial and error
Attending a very informal seminar on brass fittings
Suddenly fluent in three new terms for polishing compounds
Watching my plans to polish old brass get more elaborate
Investigating sandblasting with absolutely no credentials
Giving stuck screws a suspiciously thorough second look
I was told it would be easy to restore a hinge
Happily losing track of time over old paint
Currently outnumbered by opinions on old hinges
I'd like to save a rusty tool before the next ice age
Updating my wildly inaccurate mental model of antique tools
I could probably talk about rust removal for eleven seconds
My inner optimist thinks I can remove decades of grime
Major development in the field of hidden maker marks
My brain has reserved a whole shelf for faded labels
Giving myself partial credit for trying to match the original paint
Turns out there's homework on vintage machines
Forming a highly specific opinion about original finishes
My current side quest is to spot a hidden screw
My attention span made an exception for brass fittings
Collecting fun facts about polishing compounds like rare coins
Turns out there's a trick to learning how to polish old brass
Pretty sure sandblasting will be on the final
My calendar did not account for stuck screws
Preparing to restore a hinge with unreasonable confidence
Giving old paint the attention my laundry deserves
Learning just enough about old hinges to be annoying
Making it look surprisingly difficult to save a rusty tool
Mentally preparing a slideshow about antique tools
I now know exactly one thing about rust removal
Trying to remove decades of grime before I forget why
'@ -split '\r?\n'
$phrases['video-engineering'] = @'
Watching engineers turn math into moving parts
Learning why the extra bolts were important
Watching physics review an engineering proposal
Finding out what holds the whole thing together
Suddenly fascinated by the economics of fluid dynamics
Trying to act casual about robot arms
The first few attempts to explain a pulley were strictly for science
No one told me bridge loads would have lore
My new personality is mostly turbines
Pretty confident I can model a mechanism in a montage
I thought I understood mechanical advantage. Cute.
I have questions about safety factors and a suspicious amount of time
Starting to suspect I can design a gearbox
I brought a snack to the discussion about stress tests
Today I learned there's a wrong way to think about hydraulics
Trying to distribute a load before I forget why
An oddly satisfying moment for fans of prototypes
There's a surprising amount of drama in design tolerances
Attempting to find the weak point using vibes and a healthy respect for gravity
Mentally preparing a slideshow about gear ratios
Coffee in hand, moving parts on the agenda
Today's stretch goal is to read a blueprint
If anyone asks, I'm researching fluid dynamics
A brief obsession with robot arms, now in overtime
On a mission to explain a pulley with style points
Suddenly fluent in three new terms for bridge loads
Learning just enough about turbines to be annoying
Collecting increasingly specific advice on how to model a mechanism
The unofficial verdict on mechanical advantage is still out
My brain has reserved a whole shelf for safety factors
Step one in my plan to design a gearbox is looking confident
Happily losing track of time over stress tests
The plot thickens around hydraulics
Turns out there's a trick to learning how to distribute a load
Taking prototypes far too seriously for a hobby
Collecting fun facts about design tolerances like rare coins
I may have exaggerated my ability to find the weak point
Here's where gear ratios gets interesting
My inner critic has notes about moving parts
Finding out how many steps it takes to read a blueprint
Spending my last two brain cells on fluid dynamics
The first rule of robot arms is apparently complicated
The urge to explain a pulley is winning
Somewhere between curious and obsessed with bridge loads
I could probably talk about turbines for eleven seconds
Practicing how to model a mechanism in case of trivia night
A moment of silence for my old theory about mechanical advantage
Quietly rooting for a happy ending involving safety factors
Hoping muscle memory knows how to design a gearbox
This side quest is sponsored by stress tests
I now know exactly one thing about hydraulics
I'm at the part where I pretend I can distribute a load
There goes my plan to spend less time on prototypes
Asking the big questions about design tolerances
Sketching out a wildly optimistic plan to find the weak point
Putting gear ratios on my imaginary exam
My degree in moving parts is pending a snack break
My backup plan is to read a blueprint tomorrow
Currently outnumbered by opinions on fluid dynamics
Giving robot arms a suspiciously thorough second look
My plan to explain a pulley now has subplots
My brain just opened another tab for bridge loads
Putting the rest of the world on hold for turbines
This might be the day I finally model a mechanism
My best guess about mechanical advantage has been humbled
Attending a very informal seminar on safety factors
Every gear fits except the one in my hand
Unexpected character development courtesy of stress tests
At this rate I'll dream about hydraulics
Who knew it took this much patience to distribute a load?
The real mystery here is prototypes
Opening a one-person debate about design tolerances
Setting a personal best for time spent trying to find the weak point
Some light detective work involving gear ratios
Waiting for the part where moving parts makes sense
Preparing to read a blueprint with unreasonable confidence
I have officially underestimated fluid dynamics
Taking a scenic detour through robot arms
First I need to explain a pulley. Then we celebrate.
Updating my wildly inaccurate mental model of bridge loads
The tiny details of turbines have my full attention
Almost qualified to model a mechanism with supervision
The group project is mechanical advantage. The group is me.
Apparently safety factors can fill an entire afternoon
Taking the scenic route to learning how to design a gearbox
I blinked and now I have opinions on stress tests
Who knew there were factions within the world of hydraulics?
Getting a little better at pretending I can distribute a load
The saga of prototypes continues
Learning the local dialect of design tolerances
It takes a village to teach me how to find the weak point
Turns out there's homework on gear ratios
Making moving parts tomorrow's fun fact
Step two is to read a blueprint. Still looking for step one.
Today's detour involves fluid dynamics
Practicing my thoughtful nod during the bit about robot arms
I have a perfectly good reason to explain a pulley. Probably.
One quick look at bridge loads, three hours ago
A whole new appreciation for turbines just dropped
Rehearsing how to model a mechanism in my head
'@ -split '\r?\n'
$phrases['video-construction'] = @'
Watching a building go up without lifting a finger
Learning what happens before the drywall
Watching a blueprint grow walls
Checking in on a hard-hat production
I have questions about framing crews and a suspicious amount of time
Pondering steel beams with the intensity of a chess grandmaster
Starting to suspect I can lay a brick
The rabbit hole marked roof trusses has a basement
Forming a highly specific opinion about brick walls
My current side quest is to frame a wall
Finding out where foundation work fits in the grand scheme of things
My new personality is mostly blueprints
My backup plan is to read the plans tomorrow
I blinked and now I have opinions on tower cranes
Pretty sure scaffolding will be on the final
Learning how to spot a crooked stud without the dramatic soundtrack
Taking notes on concrete pours like there's prize money
Opening a one-person debate about excavators
The quest to level a foundation just got a sequel
A moment of silence for my old theory about building permits
Taking jobsite logistics far too seriously for a hobby
First I need to pour concrete. Then we celebrate.
An oddly satisfying moment for fans of framing crews
Who knew there were factions within the world of steel beams?
Trying to lay a brick before I forget why
Making room in my brain for roof trusses
It's all fun and games until someone mentions brick walls
One tiny breakthrough and I might actually frame a wall
My calendar did not account for foundation work
I can explain blueprints right up until someone asks
Practicing how to read the plans in case of trivia night
A brief obsession with tower cranes, now in overtime
The unofficial fan club for scaffolding is now in session
My imaginary coach says I can spot a crooked stud
Considering a minor in concrete pours
Coffee in hand, excavators on the agenda
Step one in my plan to level a foundation is looking confident
A whole new appreciation for building permits just dropped
I owe jobsite logistics a formal apology
Aiming to pour concrete with minimal plot twists
My brain has reserved a whole shelf for framing crews
The saga of steel beams continues
Almost qualified to lay a brick with supervision
Suddenly fascinated by the economics of roof trusses
Giving brick walls the attention my laundry deserves
There's a nonzero chance I'll frame a wall today
Trying to act casual about foundation work
A perfectly normal amount of interest in blueprints
I may have exaggerated my ability to read the plans
I thought I understood tower cranes. Cute.
Investigating scaffolding with absolutely no credentials
The level has serious doubts about this wall
Today's detour involves concrete pours
I didn't expect to have a favorite part of excavators
Trying to level a foundation without making it a whole thing
Quietly rooting for a happy ending involving building permits
An unscheduled deep dive into jobsite logistics
Working out how to pour concrete the long way
My brain just opened another tab for framing crews
No pop quiz on steel beams yet, thankfully
Attempting to lay a brick using vibes and a healthy respect for gravity
If anyone asks, I'm researching roof trusses
My inner critic has notes about brick walls
I'm at the part where I pretend I can frame a wall
Filing foundation work under things I suddenly care about
No one told me blueprints would have lore
This might be the day I finally read the plans
Following a very promising lead on tower cranes
The first rule of scaffolding is apparently complicated
Taking the scenic route to learning how to spot a crooked stud
I came for answers and stayed for concrete pours
An extremely unofficial review of excavators
Sketching out a wildly optimistic plan to level a foundation
The unofficial verdict on building permits is still out
Attending a very informal seminar on jobsite logistics
Getting a little better at pretending I can pour concrete
Mentally preparing a slideshow about framing crews
I now know exactly one thing about steel beams
Finding out how many steps it takes to lay a brick
Suddenly fluent in three new terms for roof trusses
There goes my plan to spend less time on brick walls
Preparing to frame a wall with unreasonable confidence
My best guess about foundation work has been humbled
Learning just enough about blueprints to be annoying
Quietly figuring out how to read the plans
I have officially underestimated tower cranes
Just found out scaffolding can start an argument
Rehearsing how to spot a crooked stud in my head
My degree in concrete pours is pending a snack break
The jury is still deliberating on excavators
Collecting increasingly specific advice on how to level a foundation
Somewhere between curious and obsessed with building permits
Learning the local dialect of jobsite logistics
Deciding whether I really need to pour concrete
Updating my wildly inaccurate mental model of framing crews
Waiting for the part where steel beams makes sense
Turns out there's a trick to learning how to lay a brick
Adding roof trusses to my trivia-night arsenal
I could probably talk about brick walls for eleven seconds
Negotiating with my attention span to frame a wall
'@ -split '\r?\n'
$phrases['video-motorcycles'] = @'
Watching two wheels make a convincing argument
Taking a virtual lap on two wheels
Window shopping for a louder commute
Checking out bikes without the helmet hair
My attention span made an exception for exhaust sounds
Attending a very informal seminar on cornering lines
Step two is to balance a bike. Still looking for step one.
I didn't expect to have a favorite part of motorcycle tires
Taking clutch control far too seriously for a hobby
My plan to shift smoothly now has subplots
A whole new appreciation for dirt bikes just dropped
The rabbit hole marked lean angles has a basement
Setting a personal best for time spent trying to identify a bike by sound
The saga of road trips continues
Opening a one-person debate about motorcycle gear
I'd settle for knowing how to pack a saddlebag on weekends
The tiny details of bike builds have my full attention
Coffee in hand, helmet hair on the agenda
Deciding whether I really need to read a corner
Pondering engine notes with the intensity of a chess grandmaster
My brain has reserved a whole shelf for two wheels
Turns out there's a trick to learning how to pick a helmet
One quick look at exhaust sounds, three hours ago
Learning just enough about cornering lines to be annoying
The first few attempts to balance a bike were strictly for science
I can explain motorcycle tires right up until someone asks
Waiting for the part where clutch control makes sense
Quietly figuring out how to shift smoothly
Spending my last two brain cells on dirt bikes
The group project is lean angles. The group is me.
Watching my plans to identify a bike by sound get more elaborate
Today's special is road trips with a side of confusion
Filing motorcycle gear under things I suddenly care about
I'd like to pack a saddlebag before the next ice age
No pop quiz on bike builds yet, thankfully
I blinked and now I have opinions on helmet hair
Trying to read a corner like I meant to do it all along
Tiny plot twist involving engine notes
My best guess about two wheels has been humbled
About to pick a helmet, give or take a learning curve
A perfectly normal amount of interest in exhaust sounds
Putting cornering lines on my imaginary exam
Building up the nerve to balance a bike
Collecting fun facts about motorcycle tires like rare coins
Giving clutch control a suspiciously thorough second look
Learning to shift smoothly at the speed of trial and error
Currently in the beginner division of dirt bikes
There goes my plan to spend less time on lean angles
My current side quest is to identify a bike by sound
I now know exactly one thing about road trips
Happily losing track of time over motorcycle gear
I may have exaggerated my ability to pack a saddlebag
A moment of silence for my old theory about bike builds
Asking the big questions about helmet hair
Getting a little better at pretending I can read a corner
Taking notes on engine notes like there's prize money
Here's where two wheels gets interesting
Preparing to pick a helmet with unreasonable confidence
Adding exhaust sounds to my trivia-night arsenal
Pretty sure cornering lines will be on the final
I was told it would be easy to balance a bike
My brain just opened another tab for motorcycle tires
An oddly satisfying moment for fans of clutch control
Who knew it took this much patience to shift smoothly?
Mentally preparing a slideshow about dirt bikes
Just found out lean angles can start an argument
Hoping muscle memory knows how to identify a bike by sound
Turns out there's homework on road trips
Suddenly fluent in three new terms for motorcycle gear
Working out how to pack a saddlebag the long way
There's a surprising amount of drama in bike builds
Unexpectedly invested in the finer points of helmet hair
Sketching out a wildly optimistic plan to read a corner
It's all fun and games until someone mentions engine notes
My inner critic has notes about two wheels
Learning how to pick a helmet without the dramatic soundtrack
The real mystery here is exhaust sounds
My five-minute phase with cornering lines continues
My backup plan is to balance a bike tomorrow
Today's detour involves motorcycle tires
I came for answers and stayed for clutch control
I'm at the part where I pretend I can shift smoothly
Making room in my brain for dirt bikes
Apparently lean angles can fill an entire afternoon
Pretty confident I can identify a bike by sound in a montage
At this rate I'll dream about road trips
Trying to act casual about motorcycle gear
First I need to pack a saddlebag. Then we celebrate.
The plot thickens around bike builds
An extremely unofficial review of helmet hair
Trying to read a corner on the first try for the fifth time
This was supposed to be a quick look at engine notes
Somehow this counts as research into two wheels
Trying to pick a helmet before I forget why
Taking a scenic detour through exhaust sounds
Who knew there were factions within the world of cornering lines?
Giving myself partial credit for trying to balance a bike
Updating my wildly inaccurate mental model of motorcycle tires
Suddenly fascinated by the economics of clutch control
Negotiating with my attention span to shift smoothly
'@ -split '\r?\n'
$phrases['video-cars'] = @'
Watching horsepower meet a camera crew
Taking a test drive from my desk
Listening to engines explain themselves
Browsing cars my parking spot isn't ready for
Making sports cars tomorrow's fun fact
Asking the big questions about car interiors
Step two is to choose a dream car. Still looking for step one.
Today's special is tire grip with a side of confusion
My inner nerd just discovered paint jobs
Trying to spot a sleeper on the first try for the fifth time
Quietly rooting for a happy ending involving lap times
Pondering garage space with the intensity of a chess grandmaster
Negotiating with my attention span to read a dyno chart
One quick look at quarter miles, three hours ago
Here's where turbo lag gets interesting
Hoping muscle memory knows how to recognize an engine
Spending my last two brain cells on classic cars
A moment of silence for my old theory about horsepower
My current side quest is to compare lap times
Somehow this counts as research into test drives
Putting engine sounds on my imaginary exam
Trying to park a supercar without making it a whole thing
At this rate I'll dream about sports cars
Updating my wildly inaccurate mental model of car interiors
Taking the scenic route to learning how to choose a dream car
I have questions about tire grip and a suspicious amount of time
Collecting fun facts about paint jobs like rare coins
I may have exaggerated my ability to spot a sleeper
Filing lap times under things I suddenly care about
Trying to act casual about garage space
I was told it would be easy to read a dyno chart
An oddly satisfying moment for fans of quarter miles
Adding turbo lag to my trivia-night arsenal
Pretty confident I can recognize an engine in a montage
Taking notes on classic cars like there's prize money
I blinked and now I have opinions on horsepower
One tiny breakthrough and I might actually compare lap times
Turns out there's homework on test drives
Just found out engine sounds can start an argument
I'd like to park a supercar before the next ice age
The rabbit hole marked sports cars has a basement
Giving car interiors a suspiciously thorough second look
There's a nonzero chance I'll choose a dream car today
I owe tire grip a formal apology
Apparently paint jobs can fill an entire afternoon
Setting a personal best for time spent trying to spot a sleeper
My five-minute phase with lap times continues
My brain just opened another tab for garage space
The first few attempts to read a dyno chart were strictly for science
A whole new appreciation for quarter miles just dropped
Coffee in hand, turbo lag on the agenda
My plan to recognize an engine now has subplots
The real mystery here is classic cars
I now know exactly one thing about horsepower
Sketching out a wildly optimistic plan to compare lap times
I came for answers and stayed for test drives
Tiny plot twist involving engine sounds
I can probably park a supercar if nobody watches
My attention span made an exception for sports cars
Taking a scenic detour through car interiors
Today's stretch goal is to choose a dream car
I didn't expect to have a favorite part of tire grip
It's all fun and games until someone mentions paint jobs
Getting a little better at pretending I can spot a sleeper
An extremely unofficial review of lap times
Following a very promising lead on garage space
On a mission to read a dyno chart with style points
Learning just enough about quarter miles to be annoying
Pretty sure turbo lag will be on the final
This might be the day I finally recognize an engine
Mentally preparing a slideshow about classic cars
Taking horsepower far too seriously for a hobby
I'm at the part where I pretend I can compare lap times
The unofficial fan club for test drives is now in session
Waiting for the part where engine sounds makes sense
Trying to park a supercar before I forget why
There goes my plan to spend less time on sports cars
The plot thickens around car interiors
My backup plan is to choose a dream car tomorrow
Some light detective work involving tire grip
I thought I understood paint jobs. Cute.
First I need to spot a sleeper. Then we celebrate.
My brain has reserved a whole shelf for lap times
Major development in the field of garage space
Giving myself partial credit for trying to read a dyno chart
Putting the rest of the world on hold for quarter miles
The saga of turbo lag continues
Rehearsing how to recognize an engine in my head
My calendar did not account for classic cars
My degree in horsepower is pending a snack break
Preparing to compare lap times with unreasonable confidence
Currently in the beginner division of test drives
Currently outnumbered by opinions on engine sounds
Attempting to park a supercar using vibes and a healthy respect for gravity
Opening a one-person debate about sports cars
Finding out where car interiors fits in the grand scheme of things
Building up the nerve to choose a dream car
There's a surprising amount of drama in tire grip
Giving paint jobs the attention my laundry deserves
I could spot a sleeper in theory. Heavy emphasis on theory.
'@ -split '\r?\n'
$phrases['video-aviation'] = @'
Watching tons of metal pull off a disappearing act
Learning how wings earn their keep
Catching a flight from the couch
Watching airplanes with unlimited legroom
The first rule of plane spotting is apparently complicated
A moment of silence for my old theory about wing shapes
Setting a personal best for time spent trying to decode pilot chatter
My calendar did not account for cloud layers
The jury is still deliberating on flight paths
Finding out how many steps it takes to tell a Boeing from an Airbus
A whole new appreciation for flight plans just dropped
The real mystery here is cockpit switches
Getting dangerously close to knowing how to read a flight chart
The unofficial fan club for jet engines is now in session
Taking notes on landing gear like there's prize money
Trying to spot a smooth landing like I meant to do it all along
Pretty sure runway lights will be on the final
Coffee in hand, landing techniques on the agenda
Preparing to explain lift with unreasonable confidence
I brought a snack to the discussion about air traffic control
Somewhere between curious and obsessed with airplane windows
Trying to recognize a runway on the first try for the fifth time
Taking a scenic detour through plane spotting
Tiny plot twist involving wing shapes
Who knew it took this much patience to decode pilot chatter?
Putting the rest of the world on hold for cloud layers
Finding out where flight paths fits in the grand scheme of things
Collecting increasingly specific advice on how to tell a Boeing from an Airbus
The saga of flight plans continues
Opening a one-person debate about cockpit switches
Turns out there's a trick to learning how to read a flight chart
Pondering jet engines with the intensity of a chess grandmaster
Major development in the field of landing gear
Rehearsing how to spot a smooth landing in my head
Collecting fun facts about runway lights like rare coins
Unexpected character development courtesy of landing techniques
Trying to explain lift without making it a whole thing
I can explain air traffic control right up until someone asks
One quick look at airplane windows, three hours ago
My imaginary coach says I can recognize a runway
The group project is plane spotting. The group is me.
I didn't expect to have a favorite part of wing shapes
One tiny breakthrough and I might actually decode pilot chatter
My inner critic has notes about cloud layers
The rabbit hole marked flight paths has a basement
I have a perfectly good reason to tell a Boeing from an Airbus. Probably.
I thought I understood flight plans. Cute.
I owe cockpit switches a formal apology
My plan to read a flight chart now has subplots
Happily losing track of time over jet engines
I have questions about landing gear and a suspicious amount of time
Working out how to spot a smooth landing the long way
Currently in the beginner division of runway lights
I could probably talk about landing techniques for eleven seconds
I could explain lift in theory. Heavy emphasis on theory.
There goes my plan to spend less time on air traffic control
Putting airplane windows on my imaginary exam
Sketching out a wildly optimistic plan to recognize a runway
I came for answers and stayed for plane spotting
I now know exactly one thing about wing shapes
On a mission to decode pilot chatter with style points
There's a surprising amount of drama in cloud layers
This side quest is sponsored by flight paths
Learning how to tell a Boeing from an Airbus without the dramatic soundtrack
A perfectly normal amount of interest in flight plans
The tiny details of cockpit switches have my full attention
I may have exaggerated my ability to read a flight chart
Today's special is jet engines with a side of confusion
Taking landing gear far too seriously for a hobby
I'd settle for knowing how to spot a smooth landing on weekends
My degree in runway lights is pending a snack break
Adding landing techniques to my trivia-night arsenal
Watching my plans to explain lift get more elaborate
Giving air traffic control a suspiciously thorough second look
Just found out airplane windows can start an argument
My inner optimist thinks I can recognize a runway
Attending a very informal seminar on plane spotting
Spending my last two brain cells on wing shapes
Hoping muscle memory knows how to decode pilot chatter
A brief obsession with cloud layers, now in overtime
I have officially underestimated flight paths
I'd like to tell a Boeing from an Airbus before the next ice age
An oddly satisfying moment for fans of flight plans
Some light detective work involving cockpit switches
Aiming to read a flight chart with minimal plot twists
Learning just enough about jet engines to be annoying
Waiting for the part where landing gear makes sense
Deciding whether I really need to spot a smooth landing
My inner nerd just discovered runway lights
My attention span made an exception for landing techniques
Making it look surprisingly difficult to explain lift
Learning the local dialect of air traffic control
At this rate I'll dream about airplane windows
First I need to recognize a runway. Then we celebrate.
Currently outnumbered by opinions on plane spotting
I blinked and now I have opinions on wing shapes
Today's stretch goal is to decode pilot chatter
Today I learned there's a wrong way to think about cloud layers
Suddenly fluent in three new terms for flight paths
This might be the day I finally tell a Boeing from an Airbus
'@ -split '\r?\n'
$phrases['video-wildlife'] = @'
Watching nature ignore the camera crew
Checking in on the neighbors with fur and feathers
Watching wildlife make its own rules
Taking a safari through the screen
My new personality is mostly safari sightings
I can explain wild animals right up until someone asks
Still trying to tell the twins apart
Filing trail cameras under things I suddenly care about
Trying to act casual about animal tracks
This might be the day I finally follow a migration
The group project is underwater creatures. The group is me.
Opening a one-person debate about bird calls
Step one in my plan to read animal tracks is looking confident
Making forest neighbors tomorrow's fun fact
No pop quiz on nature documentaries yet, thankfully
Making it look surprisingly difficult to identify a bird
Today I learned there's a wrong way to think about animal habits
Mentally preparing a slideshow about wildlife footage
Deciding whether I really need to recognize a call
Unexpected character development courtesy of animal camouflage
An extremely unofficial review of migration routes
My plan to spot hidden wildlife now has subplots
My best guess about safari sightings has been humbled
A brief obsession with wild animals, now in overtime
About to tell the twins apart, give or take a learning curve
Pondering trail cameras with the intensity of a chess grandmaster
The jury is still deliberating on animal tracks
My inner optimist thinks I can follow a migration
I have officially underestimated underwater creatures
I thought I understood bird calls. Cute.
Attempting to read animal tracks using vibes and a healthy respect for gravity
Somewhere between curious and obsessed with forest neighbors
The plot thickens around nature documentaries
I was told it would be easy to identify a bird
Tiny plot twist involving animal habits
A whole new appreciation for wildlife footage just dropped
Turns out there's a trick to learning how to recognize a call
Practicing my thoughtful nod during the bit about animal camouflage
There's a surprising amount of drama in migration routes
Setting a personal best for time spent trying to spot hidden wildlife
Somehow this counts as research into safari sightings
My brain has reserved a whole shelf for wild animals
Negotiating with my attention span to tell the twins apart
My five-minute phase with trail cameras continues
The saga of animal tracks continues
Trying to follow a migration like I meant to do it all along
An unscheduled deep dive into underwater creatures
Unexpectedly invested in the finer points of bird calls
Watching my plans to read animal tracks get more elaborate
I owe forest neighbors a formal apology
At this rate I'll dream about nature documentaries
Step two is to identify a bird. Still looking for step one.
Finding out where animal habits fits in the grand scheme of things
Who knew there were factions within the world of wildlife footage?
Finding out how many steps it takes to recognize a call
Currently in the beginner division of animal camouflage
This was supposed to be a quick look at migration routes
Rehearsing how to spot hidden wildlife in my head
Taking a scenic detour through safari sightings
Collecting fun facts about wild animals like rare coins
Giving myself partial credit for trying to tell the twins apart
Learning just enough about trail cameras to be annoying
A perfectly normal amount of interest in animal tracks
I may have exaggerated my ability to follow a migration
My degree in underwater creatures is pending a snack break
I have questions about bird calls and a suspicious amount of time
Trying to read animal tracks before I forget why
Updating my wildly inaccurate mental model of forest neighbors
Quietly rooting for a happy ending involving nature documentaries
Getting dangerously close to knowing how to identify a bird
My inner nerd just discovered animal habits
No one told me wildlife footage would have lore
I could recognize a call in theory. Heavy emphasis on theory.
I could probably talk about animal camouflage for eleven seconds
I didn't expect to have a favorite part of migration routes
Almost qualified to spot hidden wildlife with supervision
The unofficial verdict on safari sightings is still out
Following a very promising lead on wild animals
There's a nonzero chance I'll tell the twins apart today
Turns out there's homework on trail cameras
It's all fun and games until someone mentions animal tracks
Starting to suspect I can follow a migration
Making room in my brain for underwater creatures
Apparently bird calls can fill an entire afternoon
Getting a little better at pretending I can read animal tracks
Putting forest neighbors on my imaginary exam
There goes my plan to spend less time on nature documentaries
Who knew it took this much patience to identify a bird?
Forming a highly specific opinion about animal habits
Suddenly fascinated by the economics of wildlife footage
Preparing to recognize a call with unreasonable confidence
Considering a minor in animal camouflage
Today's detour involves migration routes
Aiming to spot hidden wildlife with minimal plot twists
Learning the local dialect of safari sightings
The tiny details of wild animals have my full attention
I'd like to tell the twins apart before the next ice age
An oddly satisfying moment for fans of trail cameras
Taking notes on animal tracks like there's prize money
The first few attempts to follow a migration were strictly for science
'@ -split '\r?\n'
$phrases['video-science'] = @'
Watching science settle a bet
Learning why the experiment needed goggles
Catching up on how the universe works
Following the evidence to the next video
Learning just enough about scientific theories to be annoying
Major development in the field of chemical reactions
Building up the nerve to repeat an experiment
I didn't expect to have a favorite part of molecules
An oddly satisfying moment for fans of quantum physics
It takes a village to teach me how to explain gravity
Quietly rooting for a happy ending involving particles
Coffee in hand, lab experiments on the agenda
I have a perfectly good reason to test a hypothesis. Probably.
The real mystery here is gravity
The jury is still deliberating on microscopes
Who knew it took this much patience to balance an equation?
I owe lab goggles a formal apology
Turns out there's homework on the periodic table
Finding out how many steps it takes to identify an element
Opening a one-person debate about magnetic fields
Attending a very informal seminar on experimental results
My imaginary coach says I can read a graph
Waiting for the part where scientific theories makes sense
Giving chemical reactions the attention my laundry deserves
My inner optimist thinks I can repeat an experiment
No one told me molecules would have lore
An extremely unofficial review of quantum physics
Collecting increasingly specific advice on how to explain gravity
Somewhere between curious and obsessed with particles
There's a surprising amount of drama in lab experiments
Getting a little better at pretending I can test a hypothesis
My new personality is mostly gravity
No pop quiz on microscopes yet, thankfully
The urge to balance an equation is winning
The saga of lab goggles continues
Some light detective work involving the periodic table
Step two is to identify an element. Still looking for step one.
Pondering magnetic fields with the intensity of a chess grandmaster
My five-minute phase with experimental results continues
Quietly figuring out how to read a graph
A whole new appreciation for scientific theories just dropped
Considering a minor in chemical reactions
My backup plan is to repeat an experiment tomorrow
Updating my wildly inaccurate mental model of molecules
Making room in my brain for quantum physics
Working out how to explain gravity the long way
I have officially underestimated particles
Suddenly fascinated by the economics of lab experiments
Rehearsing how to test a hypothesis in my head
The first rule of gravity is apparently complicated
I came for answers and stayed for microscopes
The equation balanced before I helped
The unofficial verdict on lab goggles is still out
My inner nerd just discovered the periodic table
Aiming to identify an element with minimal plot twists
Taking magnetic fields far too seriously for a hobby
My best guess about experimental results has been humbled
Trying to read a graph before the coffee wears off
The plot thickens around scientific theories
Here's where chemical reactions gets interesting
I was told it would be easy to repeat an experiment
Today's detour involves molecules
Making quantum physics tomorrow's fun fact
I could explain gravity in theory. Heavy emphasis on theory.
I now know exactly one thing about particles
It's all fun and games until someone mentions lab experiments
Step one in my plan to test a hypothesis is looking confident
Collecting fun facts about gravity like rare coins
Today I learned there's a wrong way to think about microscopes
Setting a personal best for time spent trying to balance an equation
Forming a highly specific opinion about lab goggles
One quick look at the periodic table, three hours ago
Trying to identify an element before I forget why
Just found out magnetic fields can start an argument
Practicing my thoughtful nod during the bit about experimental results
I'd settle for knowing how to read a graph on weekends
I could probably talk about scientific theories for eleven seconds
Taking a scenic detour through chemical reactions
Practicing how to repeat an experiment in case of trivia night
A moment of silence for my old theory about molecules
If anyone asks, I'm researching quantum physics
Negotiating with my attention span to explain gravity
Spending my last two brain cells on particles
Unexpected character development courtesy of lab experiments
Trying to test a hypothesis like I meant to do it all along
This was supposed to be a quick look at gravity
An unscheduled deep dive into microscopes
The quest to balance an equation just got a sequel
Finding out where lab goggles fits in the grand scheme of things
My attention span made an exception for the periodic table
I'd like to identify an element before the next ice age
Putting magnetic fields on my imaginary exam
The group project is experimental results. The group is me.
Deciding whether I really need to read a graph
I can explain scientific theories right up until someone asks
This side quest is sponsored by chemical reactions
My current side quest is to repeat an experiment
Putting the rest of the world on hold for molecules
The rabbit hole marked quantum physics has a basement
I may have exaggerated my ability to explain gravity
'@ -split '\r?\n'
$phrases['video-music'] = @'
Watching the song I came here to hear
Giving the replay button a workout
Letting YouTube handle the soundtrack
Checking out the visuals behind the vocals
My best guess about high notes has been humbled
The jury is still deliberating on earworms
Learning how to keep the beat without the dramatic soundtrack
I have officially underestimated encores
Somehow this counts as research into album covers
My inner optimist thinks I can play the riff
Collecting fun facts about piano chords like rare coins
My degree in drum fills is pending a snack break
Aiming to name that tune with minimal plot twists
Asking the big questions about song lyrics
Pretty sure catchy choruses will be on the final
Turns out there's a trick to learning how to hit the high note
Taking a scenic detour through live vocals
The real mystery here is bass lines
The quest to remember the lyrics just got a sequel
An extremely unofficial review of music videos
My inner critic has notes about guitar solos
It takes a village to teach me how to find the harmony
My new personality is mostly high notes
The group project is earworms. The group is me.
My plan to keep the beat now has subplots
The first rule of encores is apparently complicated
Putting the rest of the world on hold for album covers
Negotiating with my attention span to play the riff
Currently outnumbered by opinions on piano chords
The tiny details of drum fills have my full attention
I'm at the part where I pretend I can name that tune
I now know exactly one thing about song lyrics
Today I learned there's a wrong way to think about catchy choruses
On a mission to hit the high note with style points
Major development in the field of live vocals
The plot thickens around bass lines
About to remember the lyrics, give or take a learning curve
Unexpected character development courtesy of music videos
I brought a snack to the discussion about guitar solos
First I need to find the harmony. Then we celebrate.
A brief obsession with high notes, now in overtime
Today's detour involves earworms
Practicing how to keep the beat in case of trivia night
Practicing my thoughtful nod during the bit about encores
Taking album covers far too seriously for a hobby
One tiny breakthrough and I might actually play the riff
The unofficial fan club for piano chords is now in session
Trying to act casual about drum fills
Deciding whether I really need to name that tune
Just found out song lyrics can start an argument
I came for answers and stayed for catchy choruses
Pretty confident I can hit the high note in a montage
Attending a very informal seminar on live vocals
Somewhere between curious and obsessed with bass lines
Almost qualified to remember the lyrics with supervision
Coffee in hand, music videos on the agenda
Putting guitar solos on my imaginary exam
Taking the scenic route to learning how to find the harmony
I owe high notes a formal apology
My attention span made an exception for earworms
The first few attempts to keep the beat were strictly for science
Learning just enough about encores to be annoying
Taking notes on album covers like there's prize money
Watching my plans to play the riff get more elaborate
I thought I understood piano chords. Cute.
Investigating drum fills with absolutely no credentials
Step one in my plan to name that tune is looking confident
Making song lyrics tomorrow's fun fact
Here's where catchy choruses gets interesting
Quietly figuring out how to hit the high note
Apparently live vocals can fill an entire afternoon
Filing bass lines under things I suddenly care about
Sketching out a wildly optimistic plan to remember the lyrics
Updating my wildly inaccurate mental model of music videos
Some light detective work involving guitar solos
Getting dangerously close to knowing how to find the harmony
Waiting for the part where high notes makes sense
I can explain earworms right up until someone asks
Trying to keep the beat like I meant to do it all along
A perfectly normal amount of interest in encores
Adding album covers to my trivia-night arsenal
I'd settle for knowing how to play the riff on weekends
My brain has reserved a whole shelf for piano chords
The rabbit hole marked drum fills has a basement
I have a perfectly good reason to name that tune. Probably.
The saga of song lyrics continues
I didn't expect to have a favorite part of catchy choruses
The urge to hit the high note is winning
Quietly rooting for a happy ending involving live vocals
An oddly satisfying moment for fans of bass lines
There's a nonzero chance I'll remember the lyrics today
My inner nerd just discovered music videos
My five-minute phase with guitar solos continues
Trying to find the harmony before I forget why
Who knew there were factions within the world of high notes?
There goes my plan to spend less time on earworms
Step two is to keep the beat. Still looking for step one.
I have questions about encores and a suspicious amount of time
My calendar did not account for album covers
Learning to play the riff at the speed of trial and error
'@ -split '\r?\n'
$phrases['video-comedy'] = @'
Watching someone else stick the punchline
Doing field research for my next bad joke
Checking the laugh-to-minute ratio
Watching comedy with a straight face, barely
Coffee in hand, comedy sketches on the agenda
I came for answers and stayed for stand-up sets
Preparing to time a punchline with unreasonable confidence
I brought a snack to the discussion about deadpan delivery
I could probably talk about callbacks for eleven seconds
My punchline missed its landing
I didn't expect to have a favorite part of awkward pauses
Opening a one-person debate about comic timing
There's a nonzero chance I'll remember the funny part today
Currently in the beginner division of dad jokes
Spending my last two brain cells on bloopers
Who knew it took this much patience to keep a straight face?
My inner nerd just discovered punchlines
Just found out crowd work can start an argument
My plan to survive a roast now has subplots
Happily losing track of time over running gags
Waiting for the part where improvised chaos makes sense
Trying to spot a setup before I forget why
Apparently comedy sketches can fill an entire afternoon
The real mystery here is stand-up sets
I could time a punchline in theory. Heavy emphasis on theory.
At this rate I'll dream about deadpan delivery
My degree in callbacks is pending a snack break
Aiming to land a joke with minimal plot twists
The group project is awkward pauses. The group is me.
Here's where comic timing gets interesting
Pretty confident I can remember the funny part in a montage
There goes my plan to spend less time on dad jokes
A brief obsession with bloopers, now in overtime
The quest to keep a straight face just got a sequel
The plot thickens around punchlines
An extremely unofficial review of crowd work
I'd like to survive a roast before the next ice age
I now know exactly one thing about running gags
Following a very promising lead on improvised chaos
Taking the scenic route to learning how to spot a setup
My five-minute phase with comedy sketches continues
Filing stand-up sets under things I suddenly care about
Building up the nerve to time a punchline
Mentally preparing a slideshow about deadpan delivery
The tiny details of callbacks have my full attention
About to land a joke, give or take a learning curve
The first rule of awkward pauses is apparently complicated
Pretty sure comic timing will be on the final
Getting dangerously close to knowing how to remember the funny part
Collecting fun facts about dad jokes like rare coins
An oddly satisfying moment for fans of bloopers
Step two is to keep a straight face. Still looking for step one.
Unexpected character development courtesy of punchlines
No one told me crowd work would have lore
Working out how to survive a roast the long way
I owe running gags a formal apology
The saga of improvised chaos continues
Trying to spot a setup like I meant to do it all along
Attending a very informal seminar on comedy sketches
It's all fun and games until someone mentions stand-up sets
Finding out how many steps it takes to time a punchline
My best guess about deadpan delivery has been humbled
My new personality is mostly callbacks
Getting a little better at pretending I can land a joke
There's a surprising amount of drama in awkward pauses
Putting comic timing on my imaginary exam
Making it look surprisingly difficult to remember the funny part
Considering a minor in dad jokes
Somewhere between curious and obsessed with bloopers
My backup plan is to keep a straight face tomorrow
Tiny plot twist involving punchlines
Today's detour involves crowd work
Today's stretch goal is to survive a roast
Turns out there's homework on running gags
Major development in the field of improvised chaos
I'd settle for knowing how to spot a setup on weekends
The unofficial verdict on comedy sketches is still out
The rabbit hole marked stand-up sets has a basement
My imaginary coach says I can time a punchline
Today I learned there's a wrong way to think about deadpan delivery
I can explain callbacks right up until someone asks
Sketching out a wildly optimistic plan to land a joke
Taking awkward pauses far too seriously for a hobby
Learning the local dialect of comic timing
I may have exaggerated my ability to remember the funny part
No pop quiz on dad jokes yet, thankfully
I thought I understood bloopers. Cute.
I can probably keep a straight face if nobody watches
Somehow this counts as research into punchlines
I have questions about crowd work and a suspicious amount of time
Learning to survive a roast at the speed of trial and error
Giving running gags a suspiciously thorough second look
Investigating improvised chaos with absolutely no credentials
Almost qualified to spot a setup with supervision
A perfectly normal amount of interest in comedy sketches
This was supposed to be a quick look at stand-up sets
Setting a personal best for time spent trying to time a punchline
Adding deadpan delivery to my trivia-night arsenal
Suddenly fascinated by the economics of callbacks
Turns out there's a trick to learning how to land a joke
'@ -split '\r?\n'
$phrases['video-film'] = @'
Watching films get the frame-by-frame treatment
Taking a detour through movie land
Checking out the big screen on a smaller screen
Following the plot, popcorn pending
Coffee in hand, continuity errors on the agenda
Today's special is plot twists with a side of confusion
Working out how to explain the ending the long way
A moment of silence for my old theory about cinematography
My best guess about casting choices has been humbled
Getting a little better at pretending I can frame a scene
Somewhere between curious and obsessed with opening scenes
I thought I understood character arcs. Cute.
I'm at the part where I pretend I can recognize a cameo
A perfectly normal amount of interest in deleted scenes
My inner nerd just discovered background extras
Deciding whether I really need to follow the subplot
Turns out there's homework on movie trailers
My degree in special effects is pending a snack break
Trying to spot the twist before the coffee wears off
I now know exactly one thing about film scores
Just found out alternate endings can start an argument
One tiny breakthrough and I might actually catch a movie reference
Today's detour involves continuity errors
Taking plot twists far too seriously for a hobby
It takes a village to teach me how to explain the ending
The plot thickens around cinematography
If anyone asks, I'm researching casting choices
Watching my plans to frame a scene get more elaborate
A brief obsession with opening scenes, now in overtime
The unofficial verdict on character arcs is still out
Trying to recognize a cameo on the first try for the fifth time
Trying to act casual about deleted scenes
My new personality is mostly background extras
Turns out there's a trick to learning how to follow the subplot
I have questions about movie trailers and a suspicious amount of time
An unscheduled deep dive into special effects
Pretty confident I can spot the twist in a montage
Some light detective work involving film scores
Updating my wildly inaccurate mental model of alternate endings
Learning to catch a movie reference at the speed of trial and error
Taking a scenic detour through continuity errors
The first rule of plot twists is apparently complicated
Almost qualified to explain the ending with supervision
One quick look at cinematography, three hours ago
Learning the local dialect of casting choices
Today's stretch goal is to frame a scene
Collecting fun facts about opening scenes like rare coins
I brought a snack to the discussion about character arcs
I'd like to recognize a cameo before the next ice age
Making room in my brain for deleted scenes
The real mystery here is background extras
I could follow the subplot in theory. Heavy emphasis on theory.
My five-minute phase with movie trailers continues
I didn't expect to have a favorite part of special effects
Practicing how to spot the twist in case of trivia night
The saga of film scores continues
The group project is alternate endings. The group is me.
Giving myself partial credit for trying to catch a movie reference
Attending a very informal seminar on continuity errors
Somehow this counts as research into plot twists
There's a nonzero chance I'll explain the ending today
Currently outnumbered by opinions on cinematography
I owe casting choices a formal apology
Setting a personal best for time spent trying to frame a scene
No one told me opening scenes would have lore
Forming a highly specific opinion about character arcs
My inner optimist thinks I can recognize a cameo
Today I learned there's a wrong way to think about deleted scenes
I came for answers and stayed for background extras
Hoping muscle memory knows how to follow the subplot
I blinked and now I have opinions on movie trailers
Taking notes on special effects like there's prize money
Finding out how many steps it takes to spot the twist
Practicing my thoughtful nod during the bit about film scores
There's a surprising amount of drama in alternate endings
Building up the nerve to catch a movie reference
Pondering continuity errors with the intensity of a chess grandmaster
The unofficial fan club for plot twists is now in session
Step two is to explain the ending. Still looking for step one.
Unexpectedly invested in the finer points of cinematography
Adding casting choices to my trivia-night arsenal
My imaginary coach says I can frame a scene
Pretty sure opening scenes will be on the final
Considering a minor in character arcs
I have a perfectly good reason to recognize a cameo. Probably.
Suddenly fluent in three new terms for deleted scenes
An extremely unofficial review of background extras
My backup plan is to follow the subplot tomorrow
At this rate I'll dream about movie trailers
Suddenly fascinated by the economics of special effects
First I need to spot the twist. Then we celebrate.
Learning just enough about film scores to be annoying
Making alternate endings tomorrow's fun fact
Negotiating with my attention span to catch a movie reference
The rabbit hole marked continuity errors has a basement
Major development in the field of plot twists
Attempting to explain the ending using vibes and a healthy respect for gravity
Following a very promising lead on cinematography
Mentally preparing a slideshow about casting choices
Who knew it took this much patience to frame a scene?
'@ -split '\r?\n'
$phrases['video-sports'] = @'
Watching athletes do my cardio for me
Reviewing the play from my desk
Catching the action from the cheap seats
Watching sports with professional hindsight
My attention span made an exception for slow motion
The unofficial verdict on scoreboards is still out
It takes a village to teach me how to spot the foul
Today I learned there's a wrong way to think about highlight reels
No one told me last-minute wins would have lore
Trying to read the play on the first try for the fifth time
I thought I understood playoff odds. Cute.
Just found out winning streaks can start an argument
About to understand the rules, give or take a learning curve
It's all fun and games until someone mentions crowd reactions
My brain just opened another tab for team tactics
One tiny breakthrough and I might actually call the score
An extremely unofficial review of referee calls
Giving instant replays a suspiciously thorough second look
Trying to follow the ball before I forget why
The group project is underdogs. The group is me.
Somehow this counts as research into game highlights
I'd like to celebrate on cue before the next ice age
Attending a very informal seminar on slow motion
A whole new appreciation for scoreboards just dropped
First I need to spot the foul. Then we celebrate.
Currently in the beginner division of highlight reels
A moment of silence for my old theory about last-minute wins
Trying to read the play before the coffee wears off
Suddenly fluent in three new terms for playoff odds
I came for answers and stayed for winning streaks
Rehearsing how to understand the rules in my head
Considering a minor in crowd reactions
The jury is still deliberating on team tactics
Watching my plans to call the score get more elaborate
I now know exactly one thing about referee calls
A perfectly normal amount of interest in instant replays
I'm at the part where I pretend I can follow the ball
The saga of underdogs continues
I have officially underestimated game highlights
I could celebrate on cue in theory. Heavy emphasis on theory.
Apparently slow motion can fill an entire afternoon
Following a very promising lead on scoreboards
Step one in my plan to spot the foul is looking confident
One quick look at highlight reels, three hours ago
No pop quiz on last-minute wins yet, thankfully
Deciding whether I really need to read the play
Trying to act casual about playoff odds
Opening a one-person debate about winning streaks
I may have exaggerated my ability to understand the rules
I have questions about crowd reactions and a suspicious amount of time
Collecting fun facts about team tactics like rare coins
The first few attempts to call the score were strictly for science
An oddly satisfying moment for fans of referee calls
My brain has reserved a whole shelf for instant replays
Making it look surprisingly difficult to follow the ball
Making room in my brain for underdogs
My degree in game highlights is pending a snack break
Finding out how many steps it takes to celebrate on cue
I owe slow motion a formal apology
My inner critic has notes about scoreboards
I was told it would be easy to spot the foul
Taking a scenic detour through highlight reels
I can explain last-minute wins right up until someone asks
Collecting increasingly specific advice on how to read the play
Investigating playoff odds with absolutely no credentials
Putting winning streaks on my imaginary exam
Today's stretch goal is to understand the rules
Here's where crowd reactions gets interesting
My best guess about team tactics has been humbled
Getting dangerously close to knowing how to call the score
Suddenly fascinated by the economics of referee calls
An unscheduled deep dive into instant replays
I can probably follow the ball if nobody watches
Making underdogs tomorrow's fun fact
Today's special is game highlights with a side of confusion
On a mission to celebrate on cue with style points
Happily losing track of time over slow motion
The tiny details of scoreboards have my full attention
My current side quest is to spot the foul
If anyone asks, I'm researching highlight reels
The unofficial fan club for last-minute wins is now in session
Negotiating with my attention span to read the play
Updating my wildly inaccurate mental model of playoff odds
I could probably talk about winning streaks for eleven seconds
Working out how to understand the rules the long way
There's a surprising amount of drama in crowd reactions
My new personality is mostly team tactics
Pretty confident I can call the score in a montage
Spending my last two brain cells on referee calls
Mentally preparing a slideshow about instant replays
Starting to suspect I can follow the ball
Learning just enough about underdogs to be annoying
My inner nerd just discovered game highlights
Trying to celebrate on cue without making it a whole thing
The plot thickens around slow motion
Unexpectedly invested in the finer points of scoreboards
Setting a personal best for time spent trying to spot the foul
Taking notes on highlight reels like there's prize money
Who knew there were factions within the world of last-minute wins?
There's a nonzero chance I'll read the play today
'@ -split '\r?\n'
$phrases['video-technology'] = @'
Watching tech reviews to justify another gadget
Learning what the new buttons do
Checking out tomorrow's e-waste today
Window shopping in the tech aisle
My calendar did not account for product launches
This side quest is sponsored by benchmark charts
Step two is to stretch a battery charge. Still looking for step one.
Making room in my brain for software updates
Trying to act casual about tech specs
Quietly figuring out how to pick an upgrade
The plot thickens around wireless gear
Somewhere between curious and obsessed with shiny upgrades
Turns out there's a trick to learning how to compare specs
I owe smart devices a formal apology
Here's where screen sizes gets interesting
It takes a village to teach me how to decode a model number
The unofficial fan club for tech reviews is now in session
Turns out there's homework on battery life
My plan to spot a gimmick now has subplots
An unscheduled deep dive into new gadgets
Forming a highly specific opinion about charging cables
My imaginary coach says I can find the right adapter
Attending a very informal seminar on product launches
Considering a minor in benchmark charts
The urge to stretch a battery charge is winning
An oddly satisfying moment for fans of software updates
A brief obsession with tech specs, now in overtime
Who knew it took this much patience to pick an upgrade?
Coffee in hand, wireless gear on the agenda
A perfectly normal amount of interest in shiny upgrades
Finding out how many steps it takes to compare specs
Pretty sure smart devices will be on the final
Learning the local dialect of screen sizes
This might be the day I finally decode a model number
My inner nerd just discovered tech reviews
Apparently battery life can fill an entire afternoon
My inner optimist thinks I can spot a gimmick
I brought a snack to the discussion about new gadgets
Giving charging cables a suspiciously thorough second look
Making it look surprisingly difficult to find the right adapter
Putting product launches on my imaginary exam
Today's detour involves benchmark charts
One tiny breakthrough and I might actually stretch a battery charge
It's all fun and games until someone mentions software updates
A moment of silence for my old theory about tech specs
The quest to pick an upgrade just got a sequel
My degree in wireless gear is pending a snack break
My new personality is mostly shiny upgrades
Trying to compare specs without making it a whole thing
Learning just enough about smart devices to be annoying
Practicing my thoughtful nod during the bit about screen sizes
The first few attempts to decode a model number were strictly for science
Investigating tech reviews with absolutely no credentials
My attention span made an exception for battery life
Sketching out a wildly optimistic plan to spot a gimmick
My brain has reserved a whole shelf for new gadgets
I came for answers and stayed for charging cables
Step one in my plan to find the right adapter is looking confident
Finding out where product launches fits in the grand scheme of things
Happily losing track of time over benchmark charts
Trying to stretch a battery charge on the first try for the fifth time
Somehow this counts as research into software updates
I have officially underestimated tech specs
Attempting to pick an upgrade using vibes and a healthy respect for gravity
If anyone asks, I'm researching wireless gear
Suddenly fascinated by the economics of shiny upgrades
Getting dangerously close to knowing how to compare specs
Quietly rooting for a happy ending involving smart devices
Giving screen sizes the attention my laundry deserves
Collecting increasingly specific advice on how to decode a model number
My best guess about tech reviews has been humbled
The group project is battery life. The group is me.
There's a nonzero chance I'll spot a gimmick today
Waiting for the part where new gadgets makes sense
There's a surprising amount of drama in charging cables
Watching my plans to find the right adapter get more elaborate
Taking notes on product launches like there's prize money
Today's special is benchmark charts with a side of confusion
Aiming to stretch a battery charge with minimal plot twists
Taking a scenic detour through software updates
This was supposed to be a quick look at tech specs
Setting a personal best for time spent trying to pick an upgrade
The tiny details of wireless gear have my full attention
Who knew there were factions within the world of shiny upgrades?
Building up the nerve to compare specs
Taking smart devices far too seriously for a hobby
Adding screen sizes to my trivia-night arsenal
Learning how to decode a model number without the dramatic soundtrack
My five-minute phase with tech reviews continues
Opening a one-person debate about battery life
I could spot a gimmick in theory. Heavy emphasis on theory.
Just found out new gadgets can start an argument
Filing charging cables under things I suddenly care about
I'd settle for knowing how to find the right adapter on weekends
There goes my plan to spend less time on product launches
Updating my wildly inaccurate mental model of benchmark charts
About to stretch a battery charge, give or take a learning curve
Pondering software updates with the intensity of a chess grandmaster
Today I learned there's a wrong way to think about tech specs
Hoping muscle memory knows how to pick an upgrade
'@ -split '\r?\n'
$phrases['video-travel'] = @'
Touring the world without packing a charger
Taking a trip with zero baggage fees
Collecting destinations for a future itinerary
Watching travel videos from gate Couch
Forming a highly specific opinion about hotel views
I blinked and now I have opinions on train rides
Trying to pack a carry-on on the first try for the fifth time
My best guess about city maps has been humbled
A brief obsession with packing lists, now in overtime
I'd settle for knowing how to plan a detour on weekends
Finding out where walking tours fits in the grand scheme of things
Somewhere between curious and obsessed with airport snacks
Trying to pronounce a place name before I forget why
I have questions about travel plans and a suspicious amount of time
My new personality is mostly scenic routes
Trying to find a local cafe like I meant to do it all along
Pondering hidden gems with the intensity of a chess grandmaster
No one told me road trips would have lore
Getting dangerously close to knowing how to skip the tourist traps
Here's where local food gets interesting
Just found out tourist traps can start an argument
Step two is to read a transit map. Still looking for step one.
Turns out there's homework on hotel views
My brain has reserved a whole shelf for train rides
I can probably pack a carry-on if nobody watches
Unexpectedly invested in the finer points of city maps
Putting the rest of the world on hold for packing lists
I may have exaggerated my ability to plan a detour
Currently in the beginner division of walking tours
Opening a one-person debate about airport snacks
One tiny breakthrough and I might actually pronounce a place name
I didn't expect to have a favorite part of travel plans
The first rule of scenic routes is apparently complicated
Quietly figuring out how to find a local cafe
A moment of silence for my old theory about hidden gems
An extremely unofficial review of road trips
This might be the day I finally skip the tourist traps
I thought I understood local food. Cute.
Pretty sure tourist traps will be on the final
Almost qualified to read a transit map with supervision
It's all fun and games until someone mentions hotel views
The plot thickens around train rides
The quest to pack a carry-on just got a sequel
I can explain city maps right up until someone asks
Putting packing lists on my imaginary exam
Collecting increasingly specific advice on how to plan a detour
One quick look at walking tours, three hours ago
Trying to act casual about airport snacks
The first few attempts to pronounce a place name were strictly for science
The jury is still deliberating on travel plans
The unofficial fan club for scenic routes is now in session
Watching my plans to find a local cafe get more elaborate
I owe hidden gems a formal apology
Coffee in hand, road trips on the agenda
Learning how to skip the tourist traps without the dramatic soundtrack
My attention span made an exception for local food
I could probably talk about tourist traps for eleven seconds
Today's stretch goal is to read a transit map
A whole new appreciation for hotel views just dropped
The tiny details of train rides have my full attention
Taking the scenic route to learning how to pack a carry-on
Waiting for the part where city maps makes sense
Practicing my thoughtful nod during the bit about packing lists
Turns out there's a trick to learning how to plan a detour
Taking walking tours far too seriously for a hobby
If anyone asks, I'm researching airport snacks
Building up the nerve to pronounce a place name
Asking the big questions about travel plans
My inner nerd just discovered scenic routes
On a mission to find a local cafe with style points
There's a surprising amount of drama in hidden gems
Filing road trips under things I suddenly care about
Sketching out a wildly optimistic plan to skip the tourist traps
Taking notes on local food like there's prize money
Suddenly fascinated by the economics of tourist traps
Learning to read a transit map at the speed of trial and error
Giving hotel views the attention my laundry deserves
Somehow this counts as research into train rides
My backup plan is to pack a carry-on tomorrow
The group project is city maps. The group is me.
The unofficial verdict on packing lists is still out
Working out how to plan a detour the long way
I now know exactly one thing about walking tours
Quietly rooting for a happy ending involving airport snacks
My imaginary coach says I can pronounce a place name
Attending a very informal seminar on travel plans
My inner critic has notes about scenic routes
Preparing to find a local cafe with unreasonable confidence
My brain just opened another tab for hidden gems
Learning just enough about road trips to be annoying
Hoping muscle memory knows how to skip the tourist traps
Who knew there were factions within the world of local food?
The rabbit hole marked tourist traps has a basement
Finding out how many steps it takes to read a transit map
I have officially underestimated hotel views
Considering a minor in train rides
My current side quest is to pack a carry-on
Following a very promising lead on city maps
No pop quiz on packing lists yet, thankfully
Trying to plan a detour before the coffee wears off
'@ -split '\r?\n'
$phrases['video-fitness'] = @'
Watching a workout from the recovery position
Taking notes between imaginary sets
Learning proper form before leaving this chair
Watching someone make gravity look optional
Suddenly fluent in three new terms for personal bests
There's a surprising amount of drama in gym equipment
Practicing how to pace a run in case of trivia night
Pondering rep counts with the intensity of a chess grandmaster
Making core strength tomorrow's fun fact
The quest to count reps just got a sequel
My degree in warmups is pending a snack break
Giving stretching a suspiciously thorough second look
I may have exaggerated my ability to plan a workout
Coffee in hand, workout plans on the agenda
I owe proper form a formal apology
Aiming to hold a plank with minimal plot twists
Putting gym routines on my imaginary exam
Today I learned there's a wrong way to think about rest days
Learning how to finish a set without the dramatic soundtrack
Currently in the beginner division of leg day
Asking the big questions about cardio
Pretty confident I can stretch properly in a montage
My inner critic has notes about personal bests
Waiting for the part where gym equipment makes sense
My imaginary coach says I can pace a run
A moment of silence for my old theory about rep counts
Turns out there's homework on core strength
I'd settle for knowing how to count reps on weekends
A whole new appreciation for warmups just dropped
The saga of stretching continues
Learning to plan a workout at the speed of trial and error
My five-minute phase with workout plans continues
I came for answers and stayed for proper form
Trying to hold a plank like I meant to do it all along
Who knew there were factions within the world of gym routines?
My calendar did not account for rest days
Building up the nerve to finish a set
The group project is leg day. The group is me.
My brain has reserved a whole shelf for cardio
Setting a personal best for time spent trying to stretch properly
The unofficial fan club for personal bests is now in session
Taking gym equipment far too seriously for a hobby
I was told it would be easy to pace a run
Currently outnumbered by opinions on rep counts
My inner nerd just discovered core strength
One tiny breakthrough and I might actually count reps
I could probably talk about warmups for eleven seconds
Quietly rooting for a happy ending involving stretching
Getting a little better at pretending I can plan a workout
I thought I understood workout plans. Cute.
My attention span made an exception for proper form
The first few attempts to hold a plank were strictly for science
No pop quiz on gym routines yet, thankfully
This side quest is sponsored by rest days
Deciding whether I really need to finish a set
An oddly satisfying moment for fans of leg day
Updating my wildly inaccurate mental model of cardio
Almost qualified to stretch properly with supervision
I have questions about personal bests and a suspicious amount of time
Taking notes on gym equipment like there's prize money
Trying to pace a run without making it a whole thing
The first rule of rep counts is apparently complicated
One quick look at core strength, three hours ago
Negotiating with my attention span to count reps
Pretty sure warmups will be on the final
Spending my last two brain cells on stretching
Giving myself partial credit for trying to plan a workout
The tiny details of workout plans have my full attention
Filing proper form under things I suddenly care about
My inner optimist thinks I can hold a plank
Considering a minor in gym routines
I can explain rest days right up until someone asks
Attempting to finish a set using vibes and a healthy respect for gravity
An extremely unofficial review of leg day
Learning the local dialect of cardio
Making it look surprisingly difficult to stretch properly
Mentally preparing a slideshow about personal bests
The unofficial verdict on gym equipment is still out
Preparing to pace a run with unreasonable confidence
The jury is still deliberating on rep counts
Putting the rest of the world on hold for core strength
First I need to count reps. Then we celebrate.
A perfectly normal amount of interest in warmups
My new personality is mostly stretching
There's a nonzero chance I'll plan a workout today
At this rate I'll dream about workout plans
Unexpectedly invested in the finer points of proper form
I'm at the part where I pretend I can hold a plank
The plot thickens around gym routines
Finding out where rest days fits in the grand scheme of things
On a mission to finish a set with style points
The real mystery here is leg day
It's all fun and games until someone mentions cardio
The urge to stretch properly is winning
Major development in the field of personal bests
I brought a snack to the discussion about gym equipment
Starting to suspect I can pace a run
There goes my plan to spend less time on rep counts
My best guess about core strength has been humbled
Trying to count reps on the first try for the fifth time
'@ -split '\r?\n'
$phrases['video-animation'] = @'
Watching drawings get a move on
Studying the art of making pixels act
Catching a little frame-by-frame magic
Watching a sketch come to life
The rabbit hole marked walk cycles has a basement
The saga of cartoon physics continues
There's a nonzero chance I'll animate a walk today
Investigating anime openings with absolutely no credentials
The group project is hand-drawn frames. The group is me.
Step one in my plan to spot a hidden frame is looking confident
Asking the big questions about storyboards
The tiny details of character designs have my full attention
Preparing to time a bounce with unreasonable confidence
Considering a minor in animation timing
Practicing my thoughtful nod during the bit about keyframes
On a mission to sketch a pose with style points
There goes my plan to spend less time on background art
I have officially underestimated animated worlds
Pretty confident I can draw a character in a montage
Forming a highly specific opinion about facial expressions
Opening a one-person debate about stop motion
Who knew it took this much patience to bring a doodle to life?
My calendar did not account for walk cycles
Waiting for the part where cartoon physics makes sense
My inner optimist thinks I can animate a walk
I now know exactly one thing about anime openings
I brought a snack to the discussion about hand-drawn frames
First I need to spot a hidden frame. Then we celebrate.
Suddenly fluent in three new terms for storyboards
Taking character designs far too seriously for a hobby
Step two is to time a bounce. Still looking for step one.
Learning just enough about animation timing to be annoying
Some light detective work involving keyframes
Watching my plans to sketch a pose get more elaborate
I thought I understood background art. Cute.
I owe animated worlds a formal apology
I have a perfectly good reason to draw a character. Probably.
Apparently facial expressions can fill an entire afternoon
A brief obsession with stop motion, now in overtime
Almost qualified to bring a doodle to life with supervision
Currently outnumbered by opinions on walk cycles
Unexpected character development courtesy of cartoon physics
My current side quest is to animate a walk
An oddly satisfying moment for fans of anime openings
My best guess about hand-drawn frames has been humbled
Negotiating with my attention span to spot a hidden frame
Making storyboards tomorrow's fun fact
Putting the rest of the world on hold for character designs
Turns out there's a trick to learning how to time a bounce
Giving animation timing a suspiciously thorough second look
I came for answers and stayed for keyframes
Collecting increasingly specific advice on how to sketch a pose
The first rule of background art is apparently complicated
Learning the local dialect of animated worlds
Starting to suspect I can draw a character
Mentally preparing a slideshow about facial expressions
Putting stop motion on my imaginary exam
Setting a personal best for time spent trying to bring a doodle to life
An unscheduled deep dive into walk cycles
Pondering cartoon physics with the intensity of a chess grandmaster
Rehearsing how to animate a walk in my head
The jury is still deliberating on anime openings
Unexpectedly invested in the finer points of hand-drawn frames
The quest to spot a hidden frame just got a sequel
A whole new appreciation for storyboards just dropped
My degree in character designs is pending a snack break
I may have exaggerated my ability to time a bounce
My attention span made an exception for animation timing
A perfectly normal amount of interest in keyframes
I'd like to sketch a pose before the next ice age
Major development in the field of background art
My new personality is mostly animated worlds
One tiny breakthrough and I might actually draw a character
Following a very promising lead on facial expressions
A moment of silence for my old theory about stop motion
I could bring a doodle to life in theory. Heavy emphasis on theory.
At this rate I'll dream about walk cycles
Trying to act casual about cartoon physics
Giving myself partial credit for trying to animate a walk
Coffee in hand, anime openings on the agenda
Updating my wildly inaccurate mental model of hand-drawn frames
Learning to spot a hidden frame at the speed of trial and error
Here's where storyboards gets interesting
Attending a very informal seminar on character designs
It takes a village to teach me how to time a bounce
Today's detour involves animation timing
Turns out there's homework on keyframes
Trying to sketch a pose without making it a whole thing
I blinked and now I have opinions on background art
Collecting fun facts about animated worlds like rare coins
Working out how to draw a character the long way
The unofficial fan club for facial expressions is now in session
One quick look at stop motion, three hours ago
Today's stretch goal is to bring a doodle to life
Today's special is walk cycles with a side of confusion
Today I learned there's a wrong way to think about cartoon physics
I can probably animate a walk if nobody watches
Tiny plot twist involving anime openings
No pop quiz on hand-drawn frames yet, thankfully
Attempting to spot a hidden frame using vibes and a healthy respect for gravity
'@ -split '\r?\n'
$phrases['video-crafts'] = @'
Watching craft supplies find their purpose
Picking up a hobby one video at a time
Watching small details do all the work
Checking out the crafty side of YouTube
Just found out craft tables can start an argument
I owe sewing patterns a formal apology
Deciding whether I really need to fold a paper crane
Learning just enough about handmade gifts to be annoying
Making room in my brain for glitter
It takes a village to teach me how to cut a pattern
The first rule of thread colors is apparently complicated
Today's special is yarn stashes with a side of confusion
Starting to suspect I can control the glitter
My degree in glue guns is pending a snack break
Here's where ribbon choices gets interesting
I'd like to finish a craft project before the next ice age
Quietly rooting for a happy ending involving paper folds
Taking fabric scraps far too seriously for a hobby
Hoping muscle memory knows how to thread a needle
I didn't expect to have a favorite part of craft supplies
An extremely unofficial review of stitch counts
Taking the scenic route to learning how to count stitches
My five-minute phase with craft tables continues
Suddenly fascinated by the economics of sewing patterns
Almost qualified to fold a paper crane with supervision
Making handmade gifts tomorrow's fun fact
I have questions about glitter and a suspicious amount of time
Quietly figuring out how to cut a pattern
Today I learned there's a wrong way to think about thread colors
Turns out there's homework on yarn stashes
Setting a personal best for time spent trying to control the glitter
My best guess about glue guns has been humbled
A brief obsession with ribbon choices, now in overtime
Getting a little better at pretending I can finish a craft project
Coffee in hand, paper folds on the agenda
Considering a minor in fabric scraps
There's a nonzero chance I'll thread a needle today
Following a very promising lead on craft supplies
Giving stitch counts a suspiciously thorough second look
This might be the day I finally count stitches
Some light detective work involving craft tables
My new personality is mostly sewing patterns
Learning to fold a paper crane at the speed of trial and error
My attention span made an exception for handmade gifts
Waiting for the part where glitter makes sense
My backup plan is to cut a pattern tomorrow
Pretty sure thread colors will be on the final
Adding yarn stashes to my trivia-night arsenal
One tiny breakthrough and I might actually control the glitter
This was supposed to be a quick look at glue guns
Asking the big questions about ribbon choices
Watching my plans to finish a craft project get more elaborate
Taking notes on paper folds like there's prize money
The jury is still deliberating on fabric scraps
Step two is to thread a needle. Still looking for step one.
An unscheduled deep dive into craft supplies
The group project is stitch counts. The group is me.
Aiming to count stitches with minimal plot twists
My calendar did not account for craft tables
There's a surprising amount of drama in sewing patterns
Pretty confident I can fold a paper crane in a montage
Major development in the field of handmade gifts
Attending a very informal seminar on glitter
Getting dangerously close to knowing how to cut a pattern
I blinked and now I have opinions on thread colors
Collecting fun facts about yarn stashes like rare coins
Rehearsing how to control the glitter in my head
This side quest is sponsored by glue guns
It's all fun and games until someone mentions ribbon choices
Turns out there's a trick to learning how to finish a craft project
The unofficial verdict on paper folds is still out
Who knew there were factions within the world of fabric scraps?
First I need to thread a needle. Then we celebrate.
The tiny details of craft supplies have my full attention
I could probably talk about stitch counts for eleven seconds
Finding out how many steps it takes to count stitches
I came for answers and stayed for craft tables
Finding out where sewing patterns fits in the grand scheme of things
Learning how to fold a paper crane without the dramatic soundtrack
Spending my last two brain cells on handmade gifts
Putting the rest of the world on hold for glitter
Sketching out a wildly optimistic plan to cut a pattern
I now know exactly one thing about thread colors
Updating my wildly inaccurate mental model of yarn stashes
I can probably control the glitter if nobody watches
Mentally preparing a slideshow about glue guns
An oddly satisfying moment for fans of ribbon choices
My inner optimist thinks I can finish a craft project
The rabbit hole marked paper folds has a basement
At this rate I'll dream about fabric scraps
I'd settle for knowing how to thread a needle on weekends
My brain has reserved a whole shelf for craft supplies
A moment of silence for my old theory about stitch counts
Trying to count stitches on the first try for the fifth time
A whole new appreciation for craft tables just dropped
Unexpected character development courtesy of sewing patterns
Trying to fold a paper crane without making it a whole thing
My inner nerd just discovered handmade gifts
Pondering glitter with the intensity of a chess grandmaster
Trying to cut a pattern before the coffee wears off
'@ -split '\r?\n'
$phrases['video-home improvement'] = @'
Watching a weekend project turn into a month
Learning what lives behind the drywall
Taking renovation notes for a very brave future me
Watching a room get an upgrade
Finding out where wall anchors fits in the grand scheme of things
One quick look at room layouts, three hours ago
Rehearsing how to patch a wall in my head
The first rule of baseboards is apparently complicated
The tiny details of paint swatches have my full attention
Deciding whether I really need to fix a leak
Today's detour involves home repairs
Trying to act casual about tile patterns
On a mission to hang a shelf with style points
I thought I understood drywall dust. Cute.
Quietly rooting for a happy ending involving renovation plans
Quietly figuring out how to pick a paint color
No one told me kitchen cabinets would have lore
Attending a very informal seminar on remodel budgets
My inner optimist thinks I can find a wall stud
Pondering flooring samples with the intensity of a chess grandmaster
Practicing my thoughtful nod during the bit about leaky faucets
About to lay tile, give or take a learning curve
The plot thickens around wall anchors
An unscheduled deep dive into room layouts
Sketching out a wildly optimistic plan to patch a wall
A moment of silence for my old theory about baseboards
Following a very promising lead on paint swatches
Getting a little better at pretending I can fix a leak
An extremely unofficial review of home repairs
I brought a snack to the discussion about tile patterns
The urge to hang a shelf is winning
A brief obsession with drywall dust, now in overtime
I owe renovation plans a formal apology
Taking the scenic route to learning how to pick a paint color
My degree in kitchen cabinets is pending a snack break
Somewhere between curious and obsessed with remodel budgets
Today's stretch goal is to find a wall stud
The real mystery here is flooring samples
I can explain leaky faucets right up until someone asks
I could lay tile in theory. Heavy emphasis on theory.
I came for answers and stayed for wall anchors
The saga of room layouts continues
Starting to suspect I can patch a wall
I have officially underestimated baseboards
My new personality is mostly paint swatches
I can probably fix a leak if nobody watches
Putting the rest of the world on hold for home repairs
Making room in my brain for tile patterns
Step two is to hang a shelf. Still looking for step one.
Considering a minor in drywall dust
Making renovation plans tomorrow's fun fact
My plan to pick a paint color now has subplots
Spending my last two brain cells on kitchen cabinets
Today's special is remodel budgets with a side of confusion
Attempting to find a wall stud using vibes and a healthy respect for gravity
Giving flooring samples the attention my laundry deserves
My brain has reserved a whole shelf for leaky faucets
Trying to lay tile before the coffee wears off
A perfectly normal amount of interest in wall anchors
I have questions about room layouts and a suspicious amount of time
Preparing to patch a wall with unreasonable confidence
Waiting for the part where baseboards makes sense
There's a surprising amount of drama in paint swatches
Watching my plans to fix a leak get more elaborate
Unexpectedly invested in the finer points of home repairs
Tiny plot twist involving tile patterns
Setting a personal best for time spent trying to hang a shelf
I could probably talk about drywall dust for eleven seconds
Forming a highly specific opinion about renovation plans
My current side quest is to pick a paint color
Asking the big questions about kitchen cabinets
Giving remodel budgets a suspiciously thorough second look
The quest to find a wall stud just got a sequel
My brain just opened another tab for flooring samples
Taking leaky faucets far too seriously for a hobby
This might be the day I finally lay tile
Happily losing track of time over wall anchors
I blinked and now I have opinions on room layouts
Working out how to patch a wall the long way
Currently in the beginner division of baseboards
The rabbit hole marked paint swatches has a basement
Almost qualified to fix a leak with supervision
Unexpected character development courtesy of home repairs
My five-minute phase with tile patterns continues
Trying to hang a shelf before I forget why
Who knew there were factions within the world of drywall dust?
Somehow this counts as research into renovation plans
I'm at the part where I pretend I can pick a paint color
It's all fun and games until someone mentions kitchen cabinets
This was supposed to be a quick look at remodel budgets
Getting dangerously close to knowing how to find a wall stud
Taking notes on flooring samples like there's prize money
Learning the local dialect of leaky faucets
There's a nonzero chance I'll lay tile today
Turns out there's homework on wall anchors
My calendar did not account for room layouts
Collecting increasingly specific advice on how to patch a wall
This side quest is sponsored by baseboards
Currently outnumbered by opinions on paint swatches
The leak has relocated two inches to the left
'@ -split '\r?\n'
$phrases['video-DIY projects'] = @'
Watching a quick DIY project require twelve tools
Learning how to make it myself, eventually
Turning a DIY video into a hardware store trip
Watching someone build what I was going to buy
Today's special is hot glue with a side of confusion
My attention span made an exception for cardboard prototypes
There's a nonzero chance I'll make it from scratch today
At this rate I'll dream about scrap piles
Making room in my brain for homemade gadgets
Quietly figuring out how to read the instructions
There goes my plan to spend less time on upcycling
The real mystery here is project budgets
Who knew it took this much patience to reuse leftovers?
An oddly satisfying moment for fans of hardware runs
Unexpectedly invested in the finer points of weekend projects
Hoping muscle memory knows how to fix it with scraps
Coffee in hand, garage storage on the agenda
The tiny details of tool collections have my full attention
I can probably organize a garage if nobody watches
Investigating zip ties with absolutely no credentials
There's a surprising amount of drama in spare parts
Giving myself partial credit for trying to build a shelf
Attending a very informal seminar on hot glue
Learning just enough about cardboard prototypes to be annoying
Aiming to make it from scratch with minimal plot twists
I didn't expect to have a favorite part of scrap piles
Taking a scenic detour through homemade gadgets
I may have exaggerated my ability to read the instructions
The unofficial verdict on upcycling is still out
Suddenly fluent in three new terms for project budgets
I was told it would be easy to reuse leftovers
My calendar did not account for hardware runs
Suddenly fascinated by the economics of weekend projects
I'd settle for knowing how to fix it with scraps on weekends
The group project is garage storage. The group is me.
My brain just opened another tab for tool collections
Learning how to organize a garage without the dramatic soundtrack
Finding out where zip ties fits in the grand scheme of things
Giving spare parts the attention my laundry deserves
I could build a shelf in theory. Heavy emphasis on theory.
Some light detective work involving hot glue
I have officially underestimated cardboard prototypes
Getting a little better at pretending I can make it from scratch
I have questions about scrap piles and a suspicious amount of time
Apparently homemade gadgets can fill an entire afternoon
I have a perfectly good reason to read the instructions. Probably.
Happily losing track of time over upcycling
Forming a highly specific opinion about project budgets
Learning to reuse leftovers at the speed of trial and error
Pondering hardware runs with the intensity of a chess grandmaster
Mentally preparing a slideshow about weekend projects
Deciding whether I really need to fix it with scraps
The rabbit hole marked garage storage has a basement
My new personality is mostly tool collections
Today's stretch goal is to organize a garage
The jury is still deliberating on zip ties
If anyone asks, I'm researching spare parts
My current side quest is to build a shelf
Considering a minor in hot glue
Tiny plot twist involving cardboard prototypes
One tiny breakthrough and I might actually make it from scratch
Major development in the field of scrap piles
Following a very promising lead on homemade gadgets
Taking the scenic route to learning how to read the instructions
My inner critic has notes about upcycling
This side quest is sponsored by project budgets
Sketching out a wildly optimistic plan to reuse leftovers
The saga of hardware runs continues
Trying to act casual about weekend projects
Attempting to fix it with scraps using vibes and a healthy respect for gravity
Somewhere between curious and obsessed with garage storage
Quietly rooting for a happy ending involving tool collections
Trying to organize a garage on the first try for the fifth time
Spending my last two brain cells on zip ties
Making spare parts tomorrow's fun fact
Step two is to build a shelf. Still looking for step one.
Turns out there's homework on hot glue
I thought I understood cardboard prototypes. Cute.
It takes a village to teach me how to make it from scratch
Taking notes on scrap piles like there's prize money
My best guess about homemade gadgets has been humbled
Making it look surprisingly difficult to read the instructions
A brief obsession with upcycling, now in overtime
Currently outnumbered by opinions on project budgets
Leftovers are auditioning for a second dinner
I could probably talk about hardware runs for eleven seconds
Collecting fun facts about weekend projects like rare coins
Getting dangerously close to knowing how to fix it with scraps
Who knew there were factions within the world of garage storage?
Learning the local dialect of tool collections
Negotiating with my attention span to organize a garage
It's all fun and games until someone mentions zip ties
Opening a one-person debate about spare parts
Building up the nerve to build a shelf
This was supposed to be a quick look at hot glue
I brought a snack to the discussion about cardboard prototypes
My imaginary coach says I can make it from scratch
I now know exactly one thing about scrap piles
One quick look at homemade gadgets, three hours ago
Trying to read the instructions before I forget why
'@ -split '\r?\n'
$phrases['tutorial'] = @'
Pausing a tutorial to catch up with step one
Learning from someone who already made the mistakes
Rewinding the bit they called easy
Following along at my own playback speed
A brief obsession with the easy bit, now in overtime
My brain has reserved a whole shelf for step two
Aiming to pause at the right time with minimal plot twists
Filing unexplained clicks under things I suddenly care about
The group project is the pause button. The group is me.
Who knew it took this much patience to finish step one?
Suddenly fascinated by the economics of beginner mistakes
Today I learned there's a wrong way to think about expert shortcuts
Attempting to undo a shortcut using vibes and a healthy respect for gravity
The rabbit hole marked optional tools has a basement
Pondering the tricky part with the intensity of a chess grandmaster
Step one in my plan to find the right button is looking confident
I didn't expect to have a favorite part of step one
Giving tutorial speed the attention my laundry deserves
It takes a village to teach me how to catch up with the expert
Making room in my brain for missing instructions
Major development in the field of the final result
This might be the day I finally follow along
Somehow this counts as research into the easy bit
Taking a scenic detour through step two
I have a perfectly good reason to pause at the right time. Probably.
Giving unexplained clicks a suspiciously thorough second look
Tiny plot twist involving the pause button
Hoping muscle memory knows how to finish step one
Asking the big questions about beginner mistakes
Updating my wildly inaccurate mental model of expert shortcuts
Turns out there's a trick to learning how to undo a shortcut
Currently in the beginner division of optional tools
There goes my plan to spend less time on the tricky part
Today's stretch goal is to find the right button
Here's where step one gets interesting
Taking tutorial speed far too seriously for a hobby
Finding out how many steps it takes to catch up with the expert
This was supposed to be a quick look at missing instructions
My inner nerd just discovered the final result
Trying to follow along on the first try for the fifth time
My degree in the easy bit is pending a snack break
The tiny details of step two have my full attention
Collecting increasingly specific advice on how to pause at the right time
The unofficial verdict on unexplained clicks is still out
I brought a snack to the discussion about the pause button
Step one already needs a tutorial
A whole new appreciation for beginner mistakes just dropped
One quick look at expert shortcuts, three hours ago
Giving myself partial credit for trying to undo a shortcut
My calendar did not account for optional tools
Today's special is the tricky part with a side of confusion
Sketching out a wildly optimistic plan to find the right button
Happily losing track of time over step one
I have questions about tutorial speed and a suspicious amount of time
Learning how to catch up with the expert without the dramatic soundtrack
Putting missing instructions on my imaginary exam
Practicing my thoughtful nod during the bit about the final result
Working out how to follow along the long way
Learning the local dialect of the easy bit
Quietly rooting for a happy ending involving step two
I may have exaggerated my ability to pause at the right time
My new personality is mostly unexplained clicks
Considering a minor in the pause button
Making it look surprisingly difficult to finish step one
Learning just enough about beginner mistakes to be annoying
I can explain expert shortcuts right up until someone asks
Practicing how to undo a shortcut in case of trivia night
My five-minute phase with optional tools continues
The jury is still deliberating on the tricky part
My plan to find the right button now has subplots
Who knew there were factions within the world of step one?
It's all fun and games until someone mentions tutorial speed
Watching my plans to catch up with the expert get more elaborate
Suddenly fluent in three new terms for missing instructions
Unexpected character development courtesy of the final result
My imaginary coach says I can follow along
An oddly satisfying moment for fans of the easy bit
A perfectly normal amount of interest in step two
Almost qualified to pause at the right time with supervision
I now know exactly one thing about unexplained clicks
Adding the pause button to my trivia-night arsenal
I'd settle for knowing how to finish step one on weekends
Forming a highly specific opinion about beginner mistakes
The first rule of expert shortcuts is apparently complicated
Learning to undo a shortcut at the speed of trial and error
Taking notes on optional tools like there's prize money
An unscheduled deep dive into the tricky part
Trying to find the right button like I meant to do it all along
I could probably talk about step one for eleven seconds
My brain just opened another tab for tutorial speed
Trying to catch up with the expert before I forget why
I thought I understood missing instructions. Cute.
My attention span made an exception for the final result
Setting a personal best for time spent trying to follow along
The real mystery here is the easy bit
There's a surprising amount of drama in step two
Preparing to pause at the right time with unreasonable confidence
My best guess about unexplained clicks has been humbled
An extremely unofficial review of the pause button
On a mission to finish step one with style points
'@ -split '\r?\n'
$phrases['docs'] = @'
Reading the manual under protest
Looking for the example that actually compiles
Checking the docs for a second opinion
Hunting for the footnote that explains everything
Taking a scenic detour through missing examples
Coffee in hand, deprecated features on the agenda
Hoping muscle memory knows how to follow a reference
I have questions about release notes and a suspicious amount of time
My brain has reserved a whole shelf for syntax rules
I have a perfectly good reason to pronounce the acronym. Probably.
Turns out there's homework on configuration flags
Taking optional arguments far too seriously for a hobby
Giving myself partial credit for trying to decode the error
The unofficial verdict on error codes is still out
Practicing my thoughtful nod during the bit about API docs
Who knew it took this much patience to find a working example?
Forming a highly specific opinion about default settings
I brought a snack to the discussion about footnotes
Preparing to read the manual with unreasonable confidence
Attending a very informal seminar on version numbers
Finding out where the fine print fits in the grand scheme of things
Step one in my plan to understand the defaults is looking confident
Currently outnumbered by opinions on missing examples
Today's special is deprecated features with a side of confusion
Trying to follow a reference without making it a whole thing
Making room in my brain for release notes
Major development in the field of syntax rules
Attempting to pronounce the acronym using vibes and a healthy respect for gravity
Filing configuration flags under things I suddenly care about
The rabbit hole marked optional arguments has a basement
Step two is to decode the error. Still looking for step one.
The tiny details of error codes have my full attention
Putting API docs on my imaginary exam
That working example deserves a frame
I blinked and now I have opinions on default settings
There's a surprising amount of drama in footnotes
My imaginary coach says I can read the manual
I came for answers and stayed for version numbers
Somehow this counts as research into the fine print
First I need to understand the defaults. Then we celebrate.
My calendar did not account for missing examples
If anyone asks, I'm researching deprecated features
Building up the nerve to follow a reference
I didn't expect to have a favorite part of release notes
Suddenly fascinated by the economics of syntax rules
Watching my plans to pronounce the acronym get more elaborate
Giving configuration flags the attention my laundry deserves
Tiny plot twist involving optional arguments
Getting a little better at pretending I can decode the error
An oddly satisfying moment for fans of error codes
The unofficial fan club for API docs is now in session
The first few attempts to find a working example were strictly for science
Mentally preparing a slideshow about default settings
I have officially underestimated footnotes
I can probably read the manual if nobody watches
Giving version numbers a suspiciously thorough second look
I could probably talk about the fine print for eleven seconds
Deciding whether I really need to understand the defaults
Today I learned there's a wrong way to think about missing examples
Learning just enough about deprecated features to be annoying
Setting a personal best for time spent trying to follow a reference
My degree in release notes is pending a snack break
Considering a minor in syntax rules
Quietly figuring out how to pronounce the acronym
No one told me configuration flags would have lore
Apparently optional arguments can fill an entire afternoon
There's a nonzero chance I'll decode the error today
Investigating error codes with absolutely no credentials
My best guess about API docs has been humbled
The urge to find a working example is winning
Happily losing track of time over default settings
An extremely unofficial review of footnotes
My current side quest is to read the manual
The jury is still deliberating on version numbers
Putting the rest of the world on hold for the fine print
It takes a village to teach me how to understand the defaults
A moment of silence for my old theory about missing examples
Currently in the beginner division of deprecated features
Rehearsing how to follow a reference in my head
One quick look at release notes, three hours ago
Today's detour involves syntax rules
About to pronounce the acronym, give or take a learning curve
Learning the local dialect of configuration flags
Following a very promising lead on optional arguments
The quest to decode the error just got a sequel
The saga of error codes continues
Trying to act casual about API docs
Pretty confident I can find a working example in a montage
The real mystery here is default settings
I now know exactly one thing about footnotes
Aiming to read the manual with minimal plot twists
The plot thickens around version numbers
I can explain the fine print right up until someone asks
I'd settle for knowing how to understand the defaults on weekends
I thought I understood missing examples. Cute.
Quietly rooting for a happy ending involving deprecated features
Getting dangerously close to knowing how to follow a reference
The group project is release notes. The group is me.
A brief obsession with syntax rules, now in overtime
Making it look surprisingly difficult to pronounce the acronym
'@ -split '\r?\n'
$phrases['article'] = @'
Went looking for one fact, found a whole century
Reading the article behind the headline
Following the footnotes into the woods
Just one more Wikipedia detour
My inner nerd just discovered fun facts
Turns out there's homework on unfamiliar words
One tiny breakthrough and I might actually follow a citation
My brain has reserved a whole shelf for unnecessary context
Quietly rooting for a happy ending involving source citations
Step two is to read just one article. Still looking for step one.
Mentally preparing a slideshow about Wikipedia footnotes
My brain just opened another tab for reference lists
Turns out there's a trick to learning how to remember a fun fact
I thought I understood linked articles. Cute.
Following a very promising lead on historical trivia
Setting a personal best for time spent trying to find the original source
Tiny plot twist involving obscure facts
Today's special is related topics with a side of confusion
Attempting to win trivia night using vibes and a healthy respect for gravity
The unofficial fan club for background reading is now in session
A whole new appreciation for encyclopedia entries just dropped
Preparing to escape the footnotes with unreasonable confidence
Opening a one-person debate about fun facts
The plot thickens around unfamiliar words
Step one in my plan to follow a citation is looking confident
Suddenly fascinated by the economics of unnecessary context
Spending my last two brain cells on source citations
Pretty confident I can read just one article in a montage
Somewhere between curious and obsessed with Wikipedia footnotes
Making room in my brain for reference lists
I'm at the part where I pretend I can remember a fun fact
The real mystery here is linked articles
Unexpectedly invested in the finer points of historical trivia
Trying to find the original source before the coffee wears off
Here's where obscure facts gets interesting
Happily losing track of time over related topics
Watching my plans to win trivia night get more elaborate
It's all fun and games until someone mentions background reading
Investigating encyclopedia entries with absolutely no credentials
I'd settle for knowing how to escape the footnotes on weekends
Some light detective work involving fun facts
Taking notes on unfamiliar words like there's prize money
I could follow a citation in theory. Heavy emphasis on theory.
My attention span made an exception for unnecessary context
My best guess about source citations has been humbled
My current side quest is to read just one article
I didn't expect to have a favorite part of Wikipedia footnotes
An oddly satisfying moment for fans of reference lists
Giving myself partial credit for trying to remember a fun fact
Currently in the beginner division of linked articles
There goes my plan to spend less time on historical trivia
Following the footnotes back to the source
One quick look at obscure facts, three hours ago
Putting the rest of the world on hold for related topics
The first few attempts to win trivia night were strictly for science
The first rule of background reading is apparently complicated
Who knew there were factions within the world of encyclopedia entries?
Starting to suspect I can escape the footnotes
The rabbit hole marked fun facts has a basement
Putting unfamiliar words on my imaginary exam
About to follow a citation, give or take a learning curve
I came for answers and stayed for unnecessary context
A moment of silence for my old theory about source citations
Sketching out a wildly optimistic plan to read just one article
No one told me Wikipedia footnotes would have lore
Unexpected character development courtesy of reference lists
Getting dangerously close to knowing how to remember a fun fact
Updating my wildly inaccurate mental model of linked articles
The tiny details of historical trivia have my full attention
Rehearsing how to find the original source in my head
Major development in the field of obscure facts
Making related topics tomorrow's fun fact
Today's stretch goal is to win trivia night
Taking background reading far too seriously for a hobby
At this rate I'll dream about encyclopedia entries
I can probably escape the footnotes if nobody watches
This was supposed to be a quick look at fun facts
Giving unfamiliar words a suspiciously thorough second look
There's a nonzero chance I'll follow a citation today
Adding unnecessary context to my trivia-night arsenal
If anyone asks, I'm researching source citations
I have a perfectly good reason to read just one article. Probably.
The jury is still deliberating on Wikipedia footnotes
This side quest is sponsored by reference lists
My imaginary coach says I can remember a fun fact
Waiting for the part where linked articles makes sense
Pondering historical trivia with the intensity of a chess grandmaster
Deciding whether I really need to find the original source
I have questions about obscure facts and a suspicious amount of time
No pop quiz on related topics yet, thankfully
It takes a village to teach me how to win trivia night
Finding out where background reading fits in the grand scheme of things
A perfectly normal amount of interest in encyclopedia entries
Collecting increasingly specific advice on how to escape the footnotes
Forming a highly specific opinion about fun facts
I owe unfamiliar words a formal apology
My inner optimist thinks I can follow a citation
I have officially underestimated unnecessary context
Learning the local dialect of source citations
Who knew it took this much patience to read just one article?
'@ -split '\r?\n'
$phrases['code'] = @'
Negotiating a ceasefire with a bug
Writing code for future me to question
Trying to make the tests turn green
Giving a variable a better name than thing
Counting brackets for a living
Teaching the computer what I meant
Working out how to read my own code the long way
I have officially underestimated documentation
Today I learned there's a wrong way to think about console logs
My inner optimist thinks I can name a variable
The jury is still deliberating on code reviews
No pop quiz on missing brackets yet, thankfully
Attempting to merge a branch using vibes and a healthy respect for gravity
There's a surprising amount of drama in variable names
My five-minute phase with legacy code continues
I was told it would be easy to pass the tests
Filing bug reports under things I suddenly care about
My attention span made an exception for merge conflicts
Building up the nerve to fix a bug
Giving compiler errors the attention my laundry deserves
I came for answers and stayed for edge cases
I'd settle for knowing how to close a bracket on weekends
Adding unit tests to my trivia-night arsenal
The first rule of dependencies is apparently complicated
The first few attempts to read my own code were strictly for science
Unexpectedly invested in the finer points of documentation
Pondering console logs with the intensity of a chess grandmaster
Step one in my plan to name a variable is looking confident
Who knew there were factions within the world of code reviews?
Taking missing brackets far too seriously for a hobby
Trying to merge a branch without making it a whole thing
Major development in the field of variable names
Just found out legacy code can start an argument
The quest to pass the tests just got a sequel
My brain just opened another tab for bug reports
Currently outnumbered by opinions on merge conflicts
Pretty confident I can fix a bug in a montage
Putting the rest of the world on hold for compiler errors
There goes my plan to spend less time on edge cases
Watching my plans to close a bracket get more elaborate
The plot thickens around unit tests
An oddly satisfying moment for fans of dependencies
Trying to read my own code before the coffee wears off
Forming a highly specific opinion about documentation
Pretty sure console logs will be on the final
Rehearsing how to name a variable in my head
The rabbit hole marked code reviews has a basement
I didn't expect to have a favorite part of missing brackets
I have a perfectly good reason to merge a branch. Probably.
A brief obsession with variable names, now in overtime
Coffee in hand, bug reports on the agenda
Practicing how to pass the tests in case of trivia night
Here's where merge conflicts gets interesting
This was supposed to be a quick look at compiler errors
Step two is to fix a bug. Still looking for step one.
Learning just enough about edge cases to be annoying
The tiny details of unit tests have my full attention
I may have exaggerated my ability to close a bracket
Finding out where dependencies fits in the grand scheme of things
Today's detour involves documentation
Past me could have left a comment
Making room in my brain for console logs
Investigating code reviews with absolutely no credentials
Preparing to name a variable with unreasonable confidence
Unexpected character development courtesy of missing brackets
Suddenly fluent in three new terms for variable names
I can probably merge a branch if nobody watches
A moment of silence for my old theory about legacy code
My degree in bug reports is pending a snack break
Turns out there's a trick to learning how to pass the tests
My calendar did not account for merge conflicts
Mentally preparing a slideshow about compiler errors
Trying to fix a bug on the first try for the fifth time
The saga of edge cases continues
Collecting fun facts about unit tests like rare coins
Negotiating with my attention span to close a bracket
Practicing my thoughtful nod during the bit about dependencies
Making documentation tomorrow's fun fact
This might be the day I finally read my own code
I could probably talk about console logs for eleven seconds
Today's special is code reviews with a side of confusion
My backup plan is to name a variable tomorrow
At this rate I'll dream about missing brackets
I have questions about variable names and a suspicious amount of time
Who knew it took this much patience to merge a branch?
Giving legacy code a suspiciously thorough second look
No one told me bug reports would have lore
Taking the scenic route to learning how to pass the tests
Taking notes on merge conflicts like there's prize money
My inner critic has notes about compiler errors
Learning to fix a bug at the speed of trial and error
An extremely unofficial review of edge cases
I owe unit tests a formal apology
Giving myself partial credit for trying to close a bracket
The real mystery here is dependencies
Spending my last two brain cells on documentation
Making it look surprisingly difficult to read my own code
Taking a scenic detour through console logs
This side quest is sponsored by code reviews
Setting a personal best for time spent trying to name a variable
'@ -split '\r?\n'
$phrases['make'] = @'
Saving a file called final, again
Moving things two pixels to the left
Making a rough draft slightly less rough
Giving the undo button a little exercise
My five-minute phase with draft revisions continues
My inner nerd just discovered project deadlines
My plan to save the right version now has subplots
I didn't expect to have a favorite part of project files
I came for answers and stayed for small details
Trying to pick a font before the coffee wears off
My inner critic has notes about blank pages
The first rule of version numbers is apparently complicated
Watching my plans to make it look intentional get more elaborate
My attention span made an exception for creative decisions
Taking a scenic detour through fonts
It takes a village to teach me how to finish a draft
Unexpected character development courtesy of rough drafts
Today's special is alignment with a side of confusion
First I need to align two things. Then we celebrate.
Considering a minor in layout choices
Updating my wildly inaccurate mental model of finishing touches
Aiming to stop tweaking with minimal plot twists
It's all fun and games until someone mentions draft revisions
I have officially underestimated project deadlines
This might be the day I finally save the right version
I have questions about project files and a suspicious amount of time
Taking notes on small details like there's prize money
Rehearsing how to pick a font in my head
My new personality is mostly blank pages
The group project is version numbers. The group is me.
Trying to make it look intentional without making it a whole thing
Learning the local dialect of creative decisions
A whole new appreciation for fonts just dropped
Getting a little better at pretending I can finish a draft
The jury is still deliberating on rough drafts
There goes my plan to spend less time on alignment
Step two is to align two things. Still looking for step one.
Turns out there's homework on layout choices
The unofficial verdict on finishing touches is still out
Trying to stop tweaking like I meant to do it all along
Collecting fun facts about draft revisions like rare coins
Tiny plot twist involving project deadlines
I may have exaggerated my ability to save the right version
Trying to act casual about project files
No pop quiz on small details yet, thankfully
Finding out how many steps it takes to pick a font
Some light detective work involving blank pages
Somewhere between curious and obsessed with version numbers
Attempting to make it look intentional using vibes and a healthy respect for gravity
Adding creative decisions to my trivia-night arsenal
The rabbit hole marked fonts has a basement
My inner optimist thinks I can finish a draft
Finding out where rough drafts fits in the grand scheme of things
Who knew there were factions within the world of alignment?
I could align two things in theory. Heavy emphasis on theory.
Unexpectedly invested in the finer points of layout choices
At this rate I'll dream about finishing touches
Negotiating with my attention span to stop tweaking
Making room in my brain for draft revisions
Taking project deadlines far too seriously for a hobby
Hoping muscle memory knows how to save the right version
The plot thickens around project files
The saga of small details continues
Taking the scenic route to learning how to pick a font
Putting the rest of the world on hold for blank pages
My brain has reserved a whole shelf for version numbers
Step one in my plan to make it look intentional is looking confident
Practicing my thoughtful nod during the bit about creative decisions
No one told me fonts would have lore
I'm at the part where I pretend I can finish a draft
Happily losing track of time over rough drafts
Somehow this counts as research into alignment
I can probably align two things if nobody watches
Suddenly fascinated by the economics of layout choices
Opening a one-person debate about finishing touches
Learning how to stop tweaking without the dramatic soundtrack
Spending my last two brain cells on draft revisions
Attending a very informal seminar on project deadlines
My current side quest is to save the right version
A brief obsession with project files, now in overtime
Suddenly fluent in three new terms for small details
Practicing how to pick a font in case of trivia night
Giving blank pages a suspiciously thorough second look
Filing version numbers under things I suddenly care about
One tiny breakthrough and I might actually make it look intentional
Giving creative decisions the attention my laundry deserves
Currently outnumbered by opinions on fonts
The final draft has requested another draft
An unscheduled deep dive into rough drafts
Investigating alignment with absolutely no credentials
About to align two things, give or take a learning curve
Asking the big questions about layout choices
My calendar did not account for finishing touches
Giving myself partial credit for trying to stop tweaking
Learning just enough about draft revisions to be annoying
This was supposed to be a quick look at project deadlines
Learning to save the right version at the speed of trial and error
Forming a highly specific opinion about project files
I owe small details a formal apology
Today's stretch goal is to pick a font
'@ -split '\r?\n'
$phrases['play'] = @'
One more round until further notice
Testing the limits of my respawn privileges
Collecting loot and questionable decisions
Playing like the tutorial was optional
There goes my plan to spend less time on game mechanics
Making room in my brain for side quests
First I need to remember the controls. Then we celebrate.
Taking notes on inventory management like there's prize money
At this rate I'll dream about scoreboards
Aiming to finish a quest with minimal plot twists
The group project is game saves. The group is me.
Today's detour involves unlocked achievements
The urge to find rare loot is winning
Pondering respawns with the intensity of a chess grandmaster
Here's where boss fights gets interesting
My inner optimist thinks I can clear a level
I have officially underestimated loot drops
Giving leveling up a suspiciously thorough second look
That achievement took a very specific accident
Tiny plot twist involving skill points
My five-minute phase with quest markers continues
Starting to suspect I can beat the boss
Finding out where game mechanics fits in the grand scheme of things
A moment of silence for my old theory about side quests
Learning how to remember the controls without the dramatic soundtrack
Some light detective work involving inventory management
Somehow this counts as research into scoreboards
Who knew it took this much patience to finish a quest?
The saga of game saves continues
Practicing my thoughtful nod during the bit about unlocked achievements
Collecting increasingly specific advice on how to find rare loot
This side quest is sponsored by respawns
My calendar did not account for boss fights
I may have exaggerated my ability to clear a level
Forming a highly specific opinion about loot drops
Learning just enough about leveling up to be annoying
Attempting to unlock an achievement using vibes and a healthy respect for gravity
A whole new appreciation for skill points just dropped
I owe quest markers a formal apology
Trying to beat the boss before I forget why
I can explain game mechanics right up until someone asks
Putting the rest of the world on hold for side quests
Hoping muscle memory knows how to remember the controls
My brain has reserved a whole shelf for inventory management
A perfectly normal amount of interest in scoreboards
I have a perfectly good reason to finish a quest. Probably.
My best guess about game saves has been humbled
One quick look at unlocked achievements, three hours ago
Trying to find rare loot before the coffee wears off
The first rule of respawns is apparently complicated
Quietly rooting for a happy ending involving boss fights
I'm at the part where I pretend I can clear a level
If anyone asks, I'm researching loot drops
Spending my last two brain cells on leveling up
My backup plan is to unlock an achievement tomorrow
I thought I understood skill points. Cute.
Just found out quest markers can start an argument
Almost qualified to beat the boss with supervision
Suddenly fascinated by the economics of game mechanics
Learning the local dialect of side quests
Rehearsing how to remember the controls in my head
Putting inventory management on my imaginary exam
Coffee in hand, scoreboards on the agenda
Step two is to finish a quest. Still looking for step one.
Opening a one-person debate about game saves
Making unlocked achievements tomorrow's fun fact
Turns out there's a trick to learning how to find rare loot
The unofficial verdict on respawns is still out
Pretty sure boss fights will be on the final
Sketching out a wildly optimistic plan to clear a level
Suddenly fluent in three new terms for loot drops
It's all fun and games until someone mentions leveling up
Making it look surprisingly difficult to unlock an achievement
The rabbit hole marked skill points has a basement
The jury is still deliberating on quest markers
Setting a personal best for time spent trying to beat the boss
Attending a very informal seminar on game mechanics
Apparently inventory management can fill an entire afternoon
Practicing how to finish a quest in case of trivia night
Today's special is scoreboards with a side of confusion
This was supposed to be a quick look at game saves
Taking the scenic route to learning how to find rare loot
I now know exactly one thing about unlocked achievements
Turns out there's homework on respawns
Finding out how many steps it takes to clear a level
Filing boss fights under things I suddenly care about
The real mystery here is loot drops
One tiny breakthrough and I might actually unlock an achievement
Giving leveling up the attention my laundry deserves
Happily losing track of time over skill points
I can probably beat the boss if nobody watches
I didn't expect to have a favorite part of quest markers
An unscheduled deep dive into game mechanics
Trying to remember the controls like I meant to do it all along
My new personality is mostly side quests
I could probably talk about inventory management for eleven seconds
My current side quest is to finish a quest
Updating my wildly inaccurate mental model of scoreboards
An oddly satisfying moment for fans of game saves
Trying to find rare loot without making it a whole thing
'@ -split '\r?\n'
$phrases['idle'] = @'
Supervising numbers that can look after themselves
Waiting for infinity to hurry up
Watching the multiplier earn its keep
Letting the macro do the heavy lifting
Checking how many zeroes I own
Making circles for a living
Learning how to afford an upgrade without the dramatic soundtrack
The unofficial fan club for extra zeroes is now in session
Unexpected character development courtesy of idle gains
My current side quest is to automate the grind
My new personality is mostly Infinity Points
My best guess about prestige timers has been humbled
Practicing how to reach infinity in case of trivia night
Who knew there were factions within the world of absurd multipliers?
Today's special is passive income in imaginary coins with a side of confusion
Rehearsing how to optimize doing nothing in my head
Putting the rest of the world on hold for giant numbers
My brain has reserved a whole shelf for automated progress
I have a perfectly good reason to watch a number grow. Probably.
An oddly satisfying moment for fans of infinite upgrades
I didn't expect to have a favorite part of the next unlock
It takes a village to teach me how to add another zero
It's all fun and games until someone mentions spinning circles
Today's detour involves macro timing
My plan to afford an upgrade now has subplots
I owe extra zeroes a formal apology
Collecting fun facts about idle gains like rare coins
My imaginary coach says I can automate the grind
Making Infinity Points tomorrow's fun fact
There's a surprising amount of drama in prestige timers
Setting a personal best for time spent trying to reach infinity
Following a very promising lead on absurd multipliers
A whole new appreciation for passive income in imaginary coins just dropped
About to optimize doing nothing, give or take a learning curve
Happily losing track of time over giant numbers
An unscheduled deep dive into automated progress
Aiming to watch a number grow with minimal plot twists
The plot thickens around infinite upgrades
My five-minute phase with the next unlock continues
Learning to add another zero at the speed of trial and error
My inner nerd just discovered spinning circles
Taking notes on macro timing like there's prize money
I'm at the part where I pretend I can afford an upgrade
I have officially underestimated extra zeroes
Learning just enough about idle gains to be annoying
Who knew it took this much patience to automate the grind?
Currently in the beginner division of Infinity Points
Coffee in hand, prestige timers on the agenda
I'd settle for knowing how to reach infinity on weekends
I have questions about absurd multipliers and a suspicious amount of time
Apparently passive income in imaginary coins can fill an entire afternoon
I was told it would be easy to optimize doing nothing
Currently outnumbered by opinions on giant numbers
Quietly rooting for a happy ending involving automated progress
Trying to watch a number grow on the first try for the fifth time
The first rule of infinite upgrades is apparently complicated
I came for answers and stayed for the next unlock
Starting to suspect I can add another zero
Giving spinning circles a suspiciously thorough second look
No one told me macro timing would have lore
Quietly figuring out how to afford an upgrade
I can explain extra zeroes right up until someone asks
No pop quiz on idle gains yet, thankfully
Almost qualified to automate the grind with supervision
Adding Infinity Points to my trivia-night arsenal
Some light detective work involving prestige timers
Trying to reach infinity before the coffee wears off
Learning the local dialect of absurd multipliers
Mentally preparing a slideshow about passive income in imaginary coins
Trying to optimize doing nothing without making it a whole thing
Turns out there's homework on giant numbers
If anyone asks, I'm researching automated progress
My backup plan is to watch a number grow tomorrow
The saga of infinite upgrades continues
This side quest is sponsored by the next unlock
Negotiating with my attention span to add another zero
I blinked and now I have opinions on spinning circles
At this rate I'll dream about macro timing
The first few attempts to afford an upgrade were strictly for science
Considering a minor in extra zeroes
This was supposed to be a quick look at idle gains
Working out how to automate the grind the long way
Trying to act casual about Infinity Points
I could probably talk about prestige timers for eleven seconds
Watching my plans to reach infinity get more elaborate
Pondering absurd multipliers with the intensity of a chess grandmaster
Just found out passive income in imaginary coins can start an argument
Trying to optimize doing nothing before I forget why
Waiting for the part where giant numbers makes sense
Updating my wildly inaccurate mental model of automated progress
Step two is to watch a number grow. Still looking for step one.
Unexpectedly invested in the finer points of infinite upgrades
The group project is the next unlock. The group is me.
Today's stretch goal is to add another zero
A perfectly normal amount of interest in spinning circles
The rabbit hole marked macro timing has a basement
My inner optimist thinks I can afford an upgrade
The real mystery here is extra zeroes
My inner critic has notes about idle gains
First I need to automate the grind. Then we celebrate.
'@ -split '\r?\n'
$phrases['rhythm'] = @'
Giving one song the whole afternoon
Curating a soundtrack for sitting down
Looking for the perfect next track
Letting the bass handle morale
An unscheduled deep dive into playlists
There's a surprising amount of drama in choruses
One tiny breakthrough and I might actually skip the intro
Taking album tracks far too seriously for a hobby
The group project is headphones. The group is me.
Getting dangerously close to knowing how to find that track
Making room in my brain for repeat buttons
An extremely unofficial review of opening riffs
There's a nonzero chance I'll pick a song today
Asking the big questions about bass drops
Today's special is background music with a side of confusion
The playlist has more plot twists than expected
My brain just opened another tab for favorite songs
The jury is still deliberating on volume levels
My inner optimist thinks I can stay on beat
It's all fun and games until someone mentions drum solos
My degree in shuffle mode is pending a snack break
Taking the scenic route to learning how to sing the chorus
Somewhere between curious and obsessed with playlists
Pondering choruses with the intensity of a chess grandmaster
Aiming to skip the intro with minimal plot twists
Collecting fun facts about album tracks like rare coins
The real mystery here is headphones
The first few attempts to find that track were strictly for science
I thought I understood repeat buttons. Cute.
No one told me opening riffs would have lore
Learning to pick a song at the speed of trial and error
Forming a highly specific opinion about bass drops
Somehow this counts as research into background music
Trying to build a playlist before the coffee wears off
I now know exactly one thing about favorite songs
My brain has reserved a whole shelf for volume levels
The quest to stay on beat just got a sequel
Giving drum solos a suspiciously thorough second look
My new personality is mostly shuffle mode
Step two is to sing the chorus. Still looking for step one.
Just found out playlists can start an argument
Taking notes on choruses like there's prize money
Today's stretch goal is to skip the intro
Finding out where album tracks fits in the grand scheme of things
The saga of headphones continues
I may have exaggerated my ability to find that track
Apparently repeat buttons can fill an entire afternoon
I have questions about opening riffs and a suspicious amount of time
Trying to pick a song without making it a whole thing
No pop quiz on bass drops yet, thankfully
Quietly rooting for a happy ending involving background music
Collecting increasingly specific advice on how to build a playlist
If anyone asks, I'm researching favorite songs
A whole new appreciation for volume levels just dropped
My backup plan is to stay on beat tomorrow
I came for answers and stayed for drum solos
My inner critic has notes about shuffle mode
First I need to sing the chorus. Then we celebrate.
Currently in the beginner division of playlists
Some light detective work involving choruses
On a mission to skip the intro with style points
My five-minute phase with album tracks continues
I can explain headphones right up until someone asks
Trying to find that track like I meant to do it all along
Coffee in hand, repeat buttons on the agenda
Here's where opening riffs gets interesting
My current side quest is to pick a song
Today I learned there's a wrong way to think about bass drops
Putting background music on my imaginary exam
The urge to build a playlist is winning
Giving favorite songs the attention my laundry deserves
The tiny details of volume levels have my full attention
I can probably stay on beat if nobody watches
Learning just enough about drum solos to be annoying
Opening a one-person debate about shuffle mode
About to sing the chorus, give or take a learning curve
Happily losing track of time over playlists
A brief obsession with choruses, now in overtime
Quietly figuring out how to skip the intro
Attending a very informal seminar on album tracks
The unofficial fan club for headphones is now in session
Negotiating with my attention span to find that track
Currently outnumbered by opinions on repeat buttons
Waiting for the part where opening riffs makes sense
Sketching out a wildly optimistic plan to pick a song
Mentally preparing a slideshow about bass drops
Filing background music under things I suddenly care about
Hoping muscle memory knows how to build a playlist
Tiny plot twist involving favorite songs
Following a very promising lead on volume levels
Practicing how to stay on beat in case of trivia night
Trying to act casual about drum solos
My calendar did not account for shuffle mode
Learning how to sing the chorus without the dramatic soundtrack
Unexpectedly invested in the finer points of playlists
Making choruses tomorrow's fun fact
I have a perfectly good reason to skip the intro. Probably.
Investigating album tracks with absolutely no credentials
My inner nerd just discovered headphones
This might be the day I finally find that track
'@ -split '\r?\n'
$phrases['social'] = @'
Catching up on three conversations at once
Finding the right emoji for the occasion
Reading the chat lore
Checking what happened while I blinked
My degree in animated stickers is pending a snack break
I blinked and now I have opinions on typing indicators
I was told it would be easy to pick an emoji
Currently in the beginner division of inside jokes
Suddenly fascinated by the economics of perfect emojis
Trying to catch up on chat before the coffee wears off
A perfectly normal amount of interest in unread messages
An extremely unofficial review of chat etiquette
This might be the day I finally find the right GIF
My calendar did not account for reply timing
Happily losing track of time over chat reactions
The first few attempts to send a quick reply were strictly for science
Taking conversation threads far too seriously for a hobby
Major development in the field of group chat lore
Finding out how many steps it takes to remember the punchline
My brain has reserved a whole shelf for memes
Pretty sure notification badges will be on the final
Turns out there's a trick to learning how to follow the conversation
Today I learned there's a wrong way to think about animated stickers
Learning the local dialect of typing indicators
Trying to pick an emoji on the first try for the fifth time
The group project is inside jokes. The group is me.
No one told me perfect emojis would have lore
Quietly figuring out how to catch up on chat
An unscheduled deep dive into unread messages
Somehow this counts as research into chat etiquette
Pretty confident I can find the right GIF in a montage
My inner critic has notes about reply timing
My best guess about chat reactions has been humbled
Learning to send a quick reply at the speed of trial and error
Who knew there were factions within the world of conversation threads?
I can explain group chat lore right up until someone asks
Trying to remember the punchline like I meant to do it all along
At this rate I'll dream about memes
Today's special is notification badges with a side of confusion
Giving myself partial credit for trying to follow the conversation
Tiny plot twist involving animated stickers
One quick look at typing indicators, three hours ago
Almost qualified to pick an emoji with supervision
Putting inside jokes on my imaginary exam
Following a very promising lead on perfect emojis
My backup plan is to catch up on chat tomorrow
Currently outnumbered by opinions on unread messages
Making chat etiquette tomorrow's fun fact
My imaginary coach says I can find the right GIF
I came for answers and stayed for reply timing
Unexpected character development courtesy of chat reactions
Setting a personal best for time spent trying to send a quick reply
A brief obsession with conversation threads, now in overtime
Coffee in hand, group chat lore on the agenda
My plan to remember the punchline now has subplots
I have questions about memes and a suspicious amount of time
Giving notification badges a suspiciously thorough second look
I can probably follow the conversation if nobody watches
A moment of silence for my old theory about animated stickers
Giving typing indicators the attention my laundry deserves
About to pick an emoji, give or take a learning curve
The rabbit hole marked inside jokes has a basement
Attending a very informal seminar on perfect emojis
Chat moved three topics while I blinked
I brought a snack to the discussion about unread messages
Putting the rest of the world on hold for chat etiquette
Today's stretch goal is to find the right GIF
Some light detective work involving reply timing
The jury is still deliberating on chat reactions
I may have exaggerated my ability to send a quick reply
There goes my plan to spend less time on conversation threads
I didn't expect to have a favorite part of group chat lore
Learning how to remember the punchline without the dramatic soundtrack
Updating my wildly inaccurate mental model of memes
My inner nerd just discovered notification badges
Building up the nerve to follow the conversation
I owe animated stickers a formal apology
Unexpectedly invested in the finer points of typing indicators
There's a nonzero chance I'll pick an emoji today
Trying to act casual about inside jokes
I could probably talk about perfect emojis for eleven seconds
The quest to catch up on chat just got a sequel
Spending my last two brain cells on unread messages
My attention span made an exception for chat etiquette
Collecting increasingly specific advice on how to find the right GIF
I now know exactly one thing about reply timing
Opening a one-person debate about chat reactions
My inner optimist thinks I can send a quick reply
Practicing my thoughtful nod during the bit about conversation threads
The tiny details of group chat lore have my full attention
Trying to remember the punchline before I forget why
Considering a minor in memes
Quietly rooting for a happy ending involving notification badges
One tiny breakthrough and I might actually follow the conversation
The unofficial fan club for animated stickers is now in session
Here's where typing indicators gets interesting
Starting to suspect I can pick an emoji
Collecting fun facts about inside jokes like rare coins
The real mystery here is perfect emojis
Sketching out a wildly optimistic plan to catch up on chat
'@ -split '\r?\n'
$phrases['other'] = @'
Keeping the keyboard company
Clicking around with a loose sense of purpose
Taking the scenic route through the desktop
Trying to remember why I opened this window
Today I learned there's a wrong way to think about the mouse pointer
Giving menu options the attention my laundry deserves
Trying to remember the shortcut on the first try for the fifth time
The first rule of desktop clutter is apparently complicated
I could probably talk about window layouts for eleven seconds
There's a nonzero chance I'll organize the desktop today
Currently in the beginner division of spare pixels
If anyone asks, I'm researching keyboard shortcuts
Finding out how many steps it takes to pick a window
Today's special is computer time with a side of confusion
Putting desktop icons on my imaginary exam
My current side quest is to find the cursor
I now know exactly one thing about open windows
Trying to act casual about screen space
Turns out there's a trick to learning how to finish one thing
A moment of silence for my old theory about the taskbar
An oddly satisfying moment for fans of loading bars
I'm at the part where I pretend I can find the right menu
My inner nerd just discovered the mouse pointer
An unscheduled deep dive into menu options
Making it look surprisingly difficult to remember the shortcut
Following a very promising lead on desktop clutter
Updating my wildly inaccurate mental model of window layouts
Collecting increasingly specific advice on how to organize the desktop
This side quest is sponsored by spare pixels
Happily losing track of time over keyboard shortcuts
Preparing to pick a window with unreasonable confidence
The real mystery here is computer time
Making room in my brain for desktop icons
Building up the nerve to find the cursor
Major development in the field of open windows
I brought a snack to the discussion about screen space
My plan to finish one thing now has subplots
The rabbit hole marked the taskbar has a basement
Unexpectedly invested in the finer points of loading bars
Deciding whether I really need to find the right menu
Forming a highly specific opinion about the mouse pointer
The tiny details of menu options have my full attention
I could remember the shortcut in theory. Heavy emphasis on theory.
Just found out desktop clutter can start an argument
Somehow this counts as research into window layouts
Trying to organize the desktop without making it a whole thing
Investigating spare pixels with absolutely no credentials
Today's detour involves keyboard shortcuts
About to pick a window, give or take a learning curve
A whole new appreciation for computer time just dropped
Spending my last two brain cells on desktop icons
Hoping muscle memory knows how to find the cursor
I came for answers and stayed for open windows
My calendar did not account for screen space
Quietly figuring out how to finish one thing
Coffee in hand, the taskbar on the agenda
I owe loading bars a formal apology
I'd like to find the right menu before the next ice age
I have questions about the mouse pointer and a suspicious amount of time
A brief obsession with menu options, now in overtime
Aiming to remember the shortcut with minimal plot twists
Practicing my thoughtful nod during the bit about desktop clutter
Learning just enough about window layouts to be annoying
On a mission to organize the desktop with style points
Somewhere between curious and obsessed with spare pixels
The unofficial fan club for keyboard shortcuts is now in session
Rehearsing how to pick a window in my head
My brain has reserved a whole shelf for computer time
The plot thickens around desktop icons
Learning how to find the cursor without the dramatic soundtrack
The unofficial verdict on open windows is still out
My new personality is mostly screen space
Sketching out a wildly optimistic plan to finish one thing
No one told me the taskbar would have lore
Putting the rest of the world on hold for loading bars
I may have exaggerated my ability to find the right menu
Quietly rooting for a happy ending involving the mouse pointer
The group project is menu options. The group is me.
I was told it would be easy to remember the shortcut
Some light detective work involving desktop clutter
Learning the local dialect of window layouts
Trying to organize the desktop like I meant to do it all along
Apparently spare pixels can fill an entire afternoon
My inner critic has notes about keyboard shortcuts
I'd settle for knowing how to pick a window on weekends
I have officially underestimated computer time
Currently outnumbered by opinions on desktop icons
Negotiating with my attention span to find the cursor
My degree in open windows is pending a snack break
Collecting fun facts about screen space like rare coins
My inner optimist thinks I can finish one thing
Opening a one-person debate about the taskbar
One quick look at loading bars, three hours ago
This might be the day I finally find the right menu
Considering a minor in the mouse pointer
Asking the big questions about menu options
My backup plan is to remember the shortcut tomorrow
Adding desktop clutter to my trivia-night arsenal
Suddenly fluent in three new terms for window layouts
One tiny breakthrough and I might actually organize the desktop
'@ -split '\r?\n'
$phrases['video-blacksmithing'] = @'
One forge video away from pricing anvils
Watching a horseshoe take a career change
This hammer solo has a pretty good beat
I came for the sparks and stayed for the scrollwork
The blacksmith said "quick project" three sunsets ago
Adding an anvil to my cart just to see the shipping
My headphones are getting a proper hammering
Watching steel go through its rebellious phase
Somebody give that power hammer a record deal
The forge is glowing and so is my screen
Trying to guess what this railroad spike wants to be
I have a favorite pair of forge tongs now
Watching the world's loudest jewelry maker bend iron
Today's forecast calls for scattered hammer blows
The blade reveal deserves its own drumroll
This anvil has better timing than my drummer
Taking a front row seat at the iron ballet
Just me and a blacksmith with 47 identical hammers
My knowledge of steel ends at "ooh, shiny"
The forge cam is my fireplace channel
That billet has been through a lot this episode
Watching a blacksmith make a tool to make another tool
Found the heavy metal section of YouTube. It's anvils.
I finally understand why smiths wear out one sleeve first
Waiting for the Damascus pattern like it's a season finale
The hammer gets top billing but the anvil carries the show
My favorite genre is glowing metal turning into useful stuff
Watching a leaf emerge from a stubborn piece of iron
Wondering if the blacksmith is hiring a shop dog
Considering a forge purely for the winter heating
I thought a fuller was someone who ate all the forge snacks
Bladesmithing videos have ruined ordinary spoons for me
Checking whether my desk has an anvil weight limit
Watching a blacksmith put the twist in a plot twist
That forged rose has a rather impressive shelf life
No subtitles needed for this much power hammer enthusiasm
The camera loves the sparks but I'm here for the hinges
Learning to recognize a smith by the sound of the shop
That hot steel has better posture than I do
One more forge tour and I'll know where everything goes
My algorithm just took up blacksmithing
Watching an old file come out of retirement as a blade
Rooting for the underdog in the hammer rack
The blade's getting polished and so is the cinematography
This blacksmith makes iron look suspiciously like taffy
The anvil sings exactly one note and I respect that
Every forge video doubles my imaginary workshop budget
Waiting for the smith to say what we're making
Watching the coal budget go up in smoke
A whole afternoon of blacksmithing and my hands are spotless
The quench tank just got a standing ovation
My new favorite sound is a blacksmith saying "that'll do"
Taking bets on the final weight of this forged door knocker
Watching a smith convince steel to grow a tail
I can't believe I'm this invested in a handmade nail
Steel at sunset or a forge close-up? Hard to tell
That blade's mirror finish just revealed the camera crew
The forge fan is doing a convincing jet engine impression
Nothing says handmade like 800 tiny hammer marks
Saw a blacksmith's tool wall and felt very underprepared
Watching the world's least portable anvil collection grow
This bladesmith has more patience than my entire family tree
The smith's hammer rack has its own seating chart
Waiting for the tiny maker's mark on that giant blade
This forge video has everything except a volume knob
Somewhere between iron ore and an heirloom
The smith calls it scrap and I call it next week's episode
Watching a belt grinder eat its way through the budget
Anvils are looking like a long-term commitment
That blacksmith just made a better hook than this video title
Trying to pick a favorite layer of Damascus steel
The forge bellows have entered the chat
I put on a forge video and now every drawer needs new handles
This farrier makes custom shoes for a very picky crowd
Watching a copper accent steal the whole bladesmithing show
Even the bottle opener gets the royal treatment at this forge
The iron scrolls are getting fancier than my handwriting
Watching the smith make tongs with a suspicious lack of tongs
The shop tour just reached the anvil's extended family
Another day, another impossible choice between forge videos
My imaginary smithy already needs an extension
I clicked for the sword and now I'm obsessed with the pommel
This blacksmith has a hammer for every possible mood
Admiring the world's most overqualified forged coat rack
The forge is the only thing working overtime around here
Just witnessed a very dramatic close-up of a blade bevel
Glued to the screen for the great anvil restoration
This smith's idea of a small project weighs more than my chair
Giving the forged candlestick a completely unsolicited ten
That quench hiss belongs on a relaxation playlist
The hot iron is getting more screen time than the host
Watching a blade get dressed up in fancy wood
Blacksmithing makes a strong case for owning a barn
I've become emotionally attached to a lump of tool steel
The smith finally finished the jig, so the project can start
Trying to spot the exact frame where steel becomes art
That's a lot of hammering for one very lucky garden gate
Forged by hand, admired from a swivel chair
The blade is finished and my suggested videos are all anvils
Clocking out of my unpaid shift as forge spectator
'@ -split '\r?\n'
$phrases['video'] = @'
I clicked for context. Now I need more context.
Letting autoplay take the wheel
The thumbnail raised a fair question
My watch history is an improv exercise
Just me and a suspiciously specific recommendation
I'm here to see if the red arrow was justified
The algorithm and I are on speaking terms again
A quick video before I do the thing
The intro ended and so did my lunch break
I came here to copy a link. That was ages ago.
Rewinding to hear the bit I talked over
That pause was for dramatic snack retrieval
Wait, was that in the background the whole time?
Giving the progress bar a little pep talk
I have no idea how we got to part seven
Watching a stranger explain why this matters
I would like to thank whoever added chapters
Just checking if the last ten seconds change everything
There's a whole community for this, apparently
My eyebrows have been up since the cold open
Trying to catch the exact frame where it went sideways
All caught up on something I just learned existed
The comments promised it gets good
The YouTube rabbit hole has excellent lighting
Turns out the trailer was the short version
I meant to skim this. Then the narrator got invested.
Serving jury duty in the comments section
My snack is gone and the video hasn't started
At this point the loading circle is the main character
This recommendation came out of left field and nailed it
Bringing a very critical eye to the replay button
Enjoying a brief intermission between responsibilities
Someone spent six months making my next twelve minutes
A little quality time with the space bar
I paused it so they wouldn't have to wait for me
Speeding through the slow bit at a dignified 1.25x
I see why they saved that for the end
Collecting timestamps like souvenirs
I'm on the edge of a fairly comfortable chair
Another satisfied customer of the back ten seconds button
A plot twist just earned this video full screen
Watching the long version of a very short answer
Can't leave now. They just brought out a diagram.
My Watch Later list has entered its archival era
I'm giving this narrator the benefit of the doubt
Full screen, empty schedule, questionable judgment
The recommended sidebar makes a compelling case
I've opened a second video to fact-check the first
I'm a few seconds behind my own subtitles
Going back for the joke I missed while laughing
Trying to guess the ending from the runtime
The algorithm rolled a twenty
Moved the mouse and summoned the entire player
The sound quality says basement. The editing says cinema.
I owe my headphones an apology for that intro
The progress bar suggests there's more to this story
One of those videos you end up describing at dinner
Watching a ten-minute answer to a yes-or-no question
A video so good I forgot to check the comments
I didn't know I needed a close-up until I got one
My favorite part is the cut to complete silence
Taking the scenic route to the point
The captions and the narrator have competing theories
I'm here for the payoff and possibly the outtakes
Today's screening was selected by a mysterious committee
The sequel started while I was looking for the remote
The words "it gets weirder" bought another five minutes
Apparently I have a favorite channel now
I will absolutely remember this until someone asks
Upgrading this video from background noise to front row
Trying to read a tiny caption before the cut
Learning more than the thumbnail bargained for
Somebody put a lot of effort into that two-second joke
Five stars for the unnecessary slow motion
YouTube just played a very good wild card
Always nice when the title gets explained halfway through
Waiting for the cursor to leave the screen
The credits are rolling and so are my questions
I've seen this clip three times and I'm still in suspense
Setting a personal best for consecutive cold opens
My attention span has agreed to a short extension
Studying the ancient art of skipping precisely one ad
I picked the video. The video picked my afternoon.
This is going straight into the group chat in my head
The tiny preview square spoiled the surprise
Investigating a thumbnail under laboratory snack conditions
Looks like the director's cut of my five-minute break
I accidentally became the target audience
Watching a perfectly good plan meet the jump cut
That sound effect deserves its own credit
Technically I'm still on the first video if I keep rewinding
Skipped the intro and immediately got lost
YouTube suggested this with remarkable confidence
Watching the reason someone bought a second camera
I don't know the backstory yet, but I'm picking a side
The narrator said "briefly" with twelve chapters left
Front row at a very small screening
I opened this tab yesterday and the moment has finally come
One more replay for the people in the back. Mostly me.
I'll be right back after this completely unrelated video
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
$liveFormats = @(
    'Watching {0} live with the confidence of someone off camera'
    'Here for {0}, staying for the unscheduled plot twists'
    'The {0} stream has a very opinionated orchestra pit'
    'Learning {0} from the cheapest seat in the house'
    'A front-row seat to {0} and absolutely no responsibilities'
    'Watching {0} like my advice could reach them in time'
    'A quick peek at {0} has entered its second act'
    'The {0} stream is live and my to-do list is buffering'
    'Watching {0} with a professional level of hindsight'
    'My contribution to this {0} stream is one extra viewer'
    'Clocked in for the unpaid {0} commentary shift'
    'Live {0} with a side of questionable predictions'
    'Watching {0} unfold one unexpected detour at a time'
    'Auditioning for most invested lurker on the {0} stream'
    'My {0} expertise begins and ends at the play button'
    'Live from my chair, somebody else is doing {0}'
    'Watching {0} with all the pressure of a houseplant'
    'The {0} stream has successfully derailed my evening'
    'Watching {0} and pretending I saw that coming'
    'Just me and a few of my closest strangers watching {0}'
    'Came for {0}. Somehow I have a favorite emote now.'
    'The {0} stream is my background noise. I stopped doing the foreground thing.'
    'Watching {0} live so I can say I was there before the clip'
    'Somewhere in the {0} audience, nodding like I know the lore'
    'I blinked during {0} and missed an entire character arc'
    'The {0} stream has taken custody of my second monitor'
    'Tuned into {0} just in time to ask what happened'
    'Watching {0} with my finger hovering over the popcorn'
    'My seat at the {0} stream came with a laundry pile'
    'The {0} stream has been renewed for one more snack'
    'Attending a live seminar on {0} where the syllabus is vibes'
    'I have a theory about {0}. The stream is rapidly disproving it.'
    'Doing a little fieldwork in the wilds of the {0} chat'
    'Live {0} is the reason my tea needs reheating'
    'I put {0} on for five minutes. The clock has filed an objection.'
    'Watching {0} like a sports dad in a folding chair'
    'The {0} stream is a podcast until something loud happens'
    'This {0} stream really rewards people who know what just happened'
    'Taking a ringside seat for {0} with zero risk of getting tagged in'
    'The {0} stream is live. My schedule is now a rough draft.'
    'Making the {0} viewer count one harder to divide evenly'
    'Watching {0} while my snack makes a guest appearance on the keyboard'
    'Somewhere between learning {0} and collecting reaction faces'
    'The {0} stream has a laugh track. It''s me.'
    'Getting the director''s cut of {0} before the director knows the ending'
    'I know just enough about {0} to gasp at the right time'
    'Watching {0} and giving my monitor excellent advice'
    'The most suspenseful part of {0} is deciding when to grab water'
    'I''m here for {0} and the occasional unscripted chair squeak'
    'Watching {0} live, which apparently means I can''t skip to the good bit'
    'Taking the scenic route through the {0} stream'
    'This {0} stream is one good moment away from a highlight reel'
    'Found a {0} stream and accidentally joined a tiny civilization'
    'Trying to pick up {0} through sheer proximity to the screen'
    'The {0} stream has me reading emotes like ancient hieroglyphs'
    'Watching {0} with a snack budget that exceeds my qualifications'
    'I know how this {0} stream ends. Eventually.'
    'Lurking at the {0} stream with the subtlety of a second browser tab'
    'Watching {0} and mentally editing the recap'
    'I got here late, but the {0} stream seems to be in its third subplot'
    'Giving the {0} stream the occasional approving eyebrow raise'
    'The {0} stream gets my full attention until the microwave beeps'
    'Live {0} is a lot easier from this end of the internet'
    'Taking in {0} from a VIP seat I had to assemble myself'
    'The stream delay on {0} gives me time to be wrong twice'
    'A quiet evening of {0} punctuated by loud opinions from my chair'
    'Watching {0} live and rooting for the Wi-Fi'
    'The {0} stream is a group project and I brought the snacks'
    'Catching {0} in its natural habitat, complete with loading circles'
    'I came to watch {0} and stayed to see if the plan works'
    'Filling a very important vacancy in the {0} peanut gallery'
    'Watching {0} while the rest of my tabs wait their turn'
    'Nobody on this {0} stream can hear me say "I knew it"'
    'Settling into {0} like it''s season six and I know the cast'
    'The {0} stream has a hold on me and a lien on my free time'
    'Watching {0} at the only speed live allows'
    'Learning the rules of {0} by watching everyone debate them'
    'Tuned into a {0} stream and instantly forgot why I opened the browser'
    'If {0} has a pop quiz, I''m sitting behind someone smart'
    'The {0} stream went full screen. That''s how you know it''s serious.'
    'I have a very good feeling about the next eleven seconds of {0}'
    'Watching {0} with an imaginary headset and a very real bowl of chips'
    'The {0} stream is currently winning the battle for my headphones'
    'My {0} commentary is available exclusively to the furniture'
    'Watching {0} and trying to work out which jokes predate me'
    'The {0} stream has officially outlasted my phone battery'
    'Here to witness the exact moment {0} goes off script'
    'Just joined the {0} stream. Everyone seems to be in on something.'
    'I picked the {0} stream and it picked my bedtime'
    'Watching {0} live for the rare chance to miss a joke in real time'
    'The {0} stream is my excuse to call this an educational break'
    'Watching {0} with subtitles provided by my imagination'
    'Sending a silent standing ovation to the {0} stream, still seated'
    'The {0} stream came highly recommended by my lack of other plans'
    'Working on my timing as the offscreen audience for {0}'
    'I turned on {0} for company and now I''m following the plot'
    'The {0} stream is live and my pause button is having an identity crisis'
    'Collecting stories that start with "So I was watching {0} live..."'
    'I took a snack break and the {0} stream invented three new memes'
    'The best part of live {0} is nobody can spoil the next minute'
)
$liveExtras = @{
 'blacksmithing'=@('The forge is live and chat is backseat hammering','Watching hot steel get roasted in real time','Front row at the anvil, safely outside the spark radius','Live blacksmithing. My headphones have become a bell.')
 'Minecraft'=@('Watching a live zoning dispute between a builder and a creeper','One block closer to a perfectly reasonable megabase','Live from the mines, still no diamonds on my end','Watching someone else take the risk of digging straight down')
 'cooking'=@('Watching dinner happen live on the wrong side of the screen','Live cooking, still waiting for the tasting link','Watching a chef feed everyone except the viewers')
 'painting'=@('Watching a blank canvas lose ground in real time','Live painting with a very vocal peanut gallery','Watching a brush pull off what my undo button never could')
 'chess'=@('Watching a chess clock slowly become the main character','Found the best move three moves too late','Live chess, where my predictions go to retire')
 'Just Chatting'=@('Watching a quick story develop a full cinematic universe','Live podcast with a scrolling jury','Keeping up with the conversation one missed tangent at a time')
 'gaming'=@('Playing the important role of spectator with perfect hindsight','Live gameplay and my hands are nowhere near the controller','Backseat gaming with the microphone off')
}
$phrases['stream'] = @(
    'Just here to see what gets clipped'
    'One quick stream before I lose track of time'
    'Watching the internet improvise in real time'
    'In the front row with my mic responsibly muted'
    'Professional lurker, amateur timekeeper'
    'My favorite part of live TV is the lack of a plan'
    'Waiting for the moment everyone will timestamp'
    'Watching a five-minute detour turn into a stream tradition'
    'Attending a live event in my finest house clothes'
    'A witness to the next inside joke'
    'The stream is live. My productivity is on standby.'
    'Spectating from the snack section'
    'Taking a very active role in doing nothing live'
    'Watching the highlights before they know it'
    'I joined mid-story and now I need the prequel'
    'Here for the unscripted bonus features'
    'Getting my daily allowance of live chaos'
    'One more minute in stream time'
    'Watching a livestream with excellent seats and no parking fees'
    'The live audience has gained one very quiet member'
    'I showed up for the stream and stayed for the chair'
    'Currently enrolled in Advanced Lurking'
    'Watching a loading wheel perform live'
    'The streamer took a break. The chair has excellent stage presence.'
    'Came for five minutes, got promoted to regular'
    'I blinked and missed an entire era of stream lore'
    'Running a one-person watch party with catering'
    'I have no idea what the emotes mean, but I agree'
    'A live demonstration of why my chores can wait'
    'Watching a perfectly good plan meet a live audience'
    'Practicing my shocked face for the highlight reel'
    'Caught the exact second the plan left the building'
    'No spoilers, even the host doesn''t know what happens next'
    'Trying to pause a livestream out of habit'
    'The stream delay gives me time to think of worse jokes'
    'Found a livestream with a better plot than my afternoon'
    'The snack intermission has become part of the broadcast'
    'I picked a side before I learned the rules'
    'Emotional support viewer reporting for duty'
    'I''m just here to find out why everyone is yelling'
    'This is my third goodbye to the same stream'
    'The host said last one. We both know better.'
    'Getting my steps in by pacing during the buffering'
    'Watching a stream within easy reach of the fridge'
    'Back by popular demand from absolutely nobody'
    'Live coverage of my rapidly cooling coffee'
    'I came in during the recap and still need a recap'
    'Testing the limits of the phrase just passing through'
    'Every stream needs someone to quietly miss the point'
    'Rooting for the person trying to fix the audio'
    'Current stream quality measured in snacks per hour'
    'No ticket, no line, somehow still late'
    'My seat has lumbar support and a fantastic view of the chaos'
    'Waiting for the stream to explain its own title'
    'This started as background noise. Now I''m leaning forward.'
    'The stream has earned both earbuds'
    'I have a theory and no intention of posting it'
    'My screen time report is going to have questions'
    'Collecting context clues like a very slow detective'
    'I was here before the technical difficulties'
    'Waiting for the inevitable microphone check'
    'I''ve seen three starting soon screens and I believe in this one'
    'Running on stream delay and leftover coffee'
    'Cheering politely from several seconds in the past'
    'Watching live events become yesterday''s memes'
    'I joined at the exact wrong time to understand anything'
    'The best seat in the house came with a charging cable'
    'Sitting through the credits in case the streamer comes back'
    'My imaginary channel points are doing great'
    'Predicting the next plot twist with an impressive losing streak'
    'I''ve invested too much time to miss the anticlimax'
    'The stream is still going and so is my excuse'
    'Part of a studio audience spread across several time zones'
    'Enjoying the director''s cut before anyone finds an editor'
    'Watching the rough draft of tomorrow''s highlight reel'
    'Finding out how long a quick announcement can actually be'
    'My attention span just signed a one-stream contract'
    'Keeping the viewer count warm'
    'The stream has a schedule. I have a comfortable chair.'
    'Taking the scenic route to closing this tab'
    'The best part of live entertainment is the missing context'
    'I left for water and came back to a different genre'
    'Developing strong opinions about an event I joined halfway through'
    'Here to see if the host remembers what we were doing'
    'I''m several minutes behind and emotionally right on time'
    'Waiting for the promised return of the original topic'
    'It''s a live mystery and the mystery is why I''m still awake'
    'Surprisingly invested in a stranger''s side quest'
    'My watch party has reached maximum capacity at one'
    'Watching the exact opposite of a well-rehearsed production'
    'Getting a backstage pass to a very public tangent'
    'The broadcast is live and my snacks are on backorder'
    'I brought enough enthusiasm for at least half an emote'
    'Officially too invested to switch tabs'
    'Watching a stream turn a minor inconvenience into a season finale'
    'I missed the setup but the payoff looks expensive'
    'My favorite recurring character is the mute button'
    'Hoping the next five minutes explain the previous thirty'
    'I got here just in time for the extended farewell tour'
    'Witnessing the birth of a joke I''ll have to explain badly'
)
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
    $key='stream-'+$label
    if (!$phrases.ContainsKey($key)) {
        $phrases[$key] = @(foreach ($template in $liveFormats) { $template -f $label })
        if ($liveExtras.ContainsKey($label)) { $phrases[$key] += $liveExtras[$label] }
    }
    return $key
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
function Test-StatusWindow {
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
function Sync-ChromeTopic {
    $script:chromeTopic=$script:chromeSource=''
    if(!('ChromeCaption' -as [type])){return}
    $id=''
    if($options.ChromeCC -and $options.AI -and $options.Titles -and !$options.Paused -and !$badSettings -and $specificity -gt 0){
        if($recapPage -and !$recapPage.Embedded -and [EhkoRecap]::Sharing($recapPage.Channel)){
            if($recapPage.Kick){
                $playing=[KickView]::Read($options.Display)
                if($playing -and $playing[2] -eq '1' -and ('kick.'+$playing[1]) -ceq $recapPage.Channel){$id=$recapPage.Channel}
            }elseif($recapPage.Window -eq [PhraseWindow]::GetForegroundWindow()){$id=$recapPage.Channel}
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
function Get-CurrentPool {
    $script:watchPage=$false
    $script:fullscreenGame=$null
    $script:youtubePlaying=$null
    $script:youtubeConnected=$false
    $script:twitchGame=''
    $script:recapPage=$null
    $script:sampleWindow = [IntPtr]::Zero
    try {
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
        if($options.Titles){
            $kickView=[KickView]::Read($options.Display)
            if($kickView -and $kickView[2] -eq '1'){
                $kickPool=Get-KickPool $kickView
                if($kickPool){return $kickPool}
            }
            $live=[CaptionSignal]::Read()
            if($live -and [EhkoRecap]::Sharing($live[0])){
                $script:sampleWindow=[intptr]([long]$live[1])
                $script:recapPage=@{Embedded=$true;Window=$script:sampleWindow;Channel=$live[0]}
                $game=[EhkoRecap]::Game($live[0])
                if($game){return Get-TwitchGamePool $game}
                return 'stream'
            }
        }
        if($options.Titles){
            $yt=[YouTubeInput]::Read()
            $script:youtubeConnected=($null -ne $yt)
            if($yt -and $yt[0] -eq $options.Display -and $yt[2] -and ![PhraseWindow]::TwitchWindow([PhraseWindow]::GetForegroundWindow())){
                $script:youtubePlaying=$yt
                return Get-YouTubePool $yt
            }
        }
        $stream=Get-BackgroundStream
        if($stream){return $stream}
        if($options.Titles -and $kickView){
            $kickPool=Get-KickPool $kickView
            if($kickPool){return $kickPool}
        }
        if($options.Titles -and $yt -and $yt[0] -eq $options.Display -and $yt[2]){
            $script:youtubePlaying=$yt
            return Get-YouTubePool $yt
        }
        $script:twitchGame=''
        [uint32]$owner = 0
        $window = [PhraseWindow]::GetForegroundWindow()
        if (![PhraseWindow]::ActiveOnSelected($window)) { return 'hold' }
        $script:sampleWindow = $window
        $null = [PhraseWindow]::GetWindowThreadProcessId($window, [ref]$owner)
        if ($owner) {
            $process = [Diagnostics.Process]::GetProcessById($owner)
            try { if ($process.ProcessName -eq "EHKOAI") { return "panel" }; $pool = Get-Pool $process.ProcessName; if ($pool -eq "wander") { return Get-PagePool $window }; return $pool } finally { $process.Dispose() }
        }
    } catch { }
    return 'hold'
}
$remaining = @{}
function Select-Phrase([string]$pool, [string]$previous) {
    if (!$remaining.ContainsKey($pool) -or !$remaining[$pool].Count) {
        $deck = [System.Collections.Generic.Stack[string]]::new()
        foreach ($line in ($phrases[$pool] | Get-Random -Count $phrases[$pool].Count)) { $deck.Push($line) }
        if ($deck.Peek() -eq $previous) {
            $a=$deck.Pop()
            $b=$deck.Pop()
            $deck.Push($a)
            $deck.Push($b)
        }
        $remaining[$pool]=$deck
    }
    return $remaining[$pool].Pop()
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
if ($Preview) {
    foreach ($key in $phrases.Keys) { Select-Phrase $key '' }
    return
}
if (!$AppId) { $AppId = Read-Host 'Public Discord Application ID' }
if ($AppId -notmatch '^[0-9]{15,22}$') { throw 'Enter the numeric Application ID only.' }
. "$PSScriptRoot\Control.ps1"
$aiReady=$false
$aiModuleLoaded=$false
$source='library'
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
        $grace=$null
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
                $grace=$null; Wait-ForControl 2; continue
            }
            $pool = Get-CurrentPool
            $eligible=Test-EligibleActivity $pool
            Update-ActivityTimeout $eligible
            if ($pool -eq 'panel') { $grace=$null; $engineState='Panel in focus'; Wait-ForControl 2; continue }
            if ($CheckFirstUpdate) {
                Write-Output ("Title topic matched: " + ($pool -like 'video-*' -or $pool -like 'stream-*'))
                Write-Output ("Stream detected: " + ($pool -like 'stream*'))
                Write-Output ("Page skipped: " + ($pool -in 'hold','wander'))
                if ($pool -like 'stream*' -or [datetime]::UtcNow -gt $checkUntil) { $CheckFirstUpdate = $false }
            }
            if (!$eligible) {
                $grace=$null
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
            $source='library'
            if (Sync-EhkoSettings) {continue}
            $gameBlocked=$options.AI -and $aiReady -and $options.GamePause -and ($pool -in 'play','idle' -or [EhkoCpu]::GameRunning() -or [EhkoCpu]::BusyWindow())
            $pool=Resolve-EhkoPool $pool
            if($script:fullscreenGame -and $specificity -eq 2){$script:spotTopic=$script:fullscreenGame.Name}
            if($recapPage -and $specificity -gt 0){$script:spotTopic=$twitchGame}
            $theme=if($recapPage){[EhkoRecap]::Read($recapPage.Channel)}else{-1}
            Sync-ChromeTopic
            Sync-MatchedLive
            $chromeInput=$chromeTopic
            $captionTopic=if($recapPage){$chromeInput}else{''}
            $preferAI=$options.AI -and !$gameBlocked
            if($preferAI -and !$grace){$grace=[Diagnostics.Stopwatch]::StartNew()}
            $script:ytCue=''
            $script:waitingForGame=$false
            $phrase='';$joke=''
            $eventLine=''
            if($eventChannel -and $recapPage.Channel -eq $eventChannel -and $specificity -gt 0 -and $sharedPage.Channel -eq $eventChannel){
                $pulse=[EhkoRecap]::Pulse($eventChannel)
                if($pulse -and $pulse[0] -eq $eventStamp -and (Test-StreamEvent $pulse $lastSeen $script:lastEventSent ([datetime]::UtcNow.Ticks))){
                    $eventLine=Get-StreamEventLine $pulse[1]
                }
            }
            $script:eventChannel=''
            if($eventLine){
                $phrase=$eventLine
                $source='event'
                $captionTopic='';$clues='';$grace=$null
                if($specificity -eq 2 -and $theme -ge 0){$phrase=($recapPage.Channel -replace '^kick\.','')+' | '+$phrase}
            }elseif($theme -ge 0){
                $script:generatedTopic=''
                $clues=if($specificity -gt 0){[EhkoRecap]::Hints($recapPage.Channel,$theme)}else{''}
                # Display the strongest screened mention even when the model returns a broad label.
                $named=''
                if($clues -and $avoid -and $clues.Split(',')[0] -notmatch $avoid){$named=$clues.Split(',')[0]}
                if($aiModuleLoaded -and $preferAI){
                    try{$joke=Select-EhkoPhrase 'stream' $last $theme -Clues $named -Game $twitchGame -Caption $captionTopic -DeliveryChannel $recapPage.Channel}catch{$joke=''}
                }
                $phrase=[EhkoRecap]::Compose($recapPage.Channel,$specificity,$theme,$sentCount,$twitchGame,$joke,$named)
                if($phrase -eq $last){$phrase=[EhkoRecap]::Compose($recapPage.Channel,$specificity,$theme,($sentCount+1),$twitchGame,'',$named)}
                $source=if($joke -and $phrase.EndsWith($joke)){'recapAI'}else{'recap'}
            }elseif ($aiModuleLoaded -and $preferAI) {
                try { $phrase=Select-EhkoPhrase $pool $last -NoLibrary -Game $twitchGame -Caption $captionTopic } catch { $phrase='' }
                if(!$phrase){$source='library'}
            }
            if($theme -lt 0 -and $phrase -and !$eventLine){
                $candidate=$phrase
                if($recapPage -and $specificity -gt 0 -and $twitchGame){
                    if($phrase.IndexOf($twitchGame,[StringComparison]::OrdinalIgnoreCase) -lt 0){$phrase="$twitchGame | $phrase"}
                }else{$phrase=Format-EhkoPhrase $phrase}
                if($phrase.Length -gt 128 -or !$phrase.Contains($candidate)){$source='library';$phrase=''}
            }
            $script:waitLimit=if($recapPage -and $lastSeen -and (!$options.Groq -or $groqWait -gt [datetime]::UtcNow.Ticks)){15.0}else{60.0}
            $remainingSeconds=Get-AiGraceRemaining $preferAI ($source -in 'local','recapAI','event') $grace.Elapsed.TotalSeconds $script:waitLimit
            if($remainingSeconds -gt 0){
                $script:titleHint='';$script:originalHeadline=''
                $engineState="Waiting for AI "+[Math]::Ceiling($remainingSeconds)+"s"
                # AI completion wakes this wait immediately. Avoid traversing the browser while it runs.
                $poll=if($script:waitingForGame){2.0}else{12.0}
                if(!$batch -and $nextRun -gt [datetime]::UtcNow){
                    $poll=[Math]::Min($poll,[Math]::Max(0.5,($nextRun-[datetime]::UtcNow).TotalSeconds))
                }
                Wait-ForControl ([Math]::Min($poll,$remainingSeconds)) -WakeOnAI
                continue
            }
            if($theme -lt 0 -and !$phrase){
                $source='library'
                $phrase=Select-Phrase $pool $last
                if($recapPage -and $specificity -gt 0 -and $twitchGame){
                    if($phrase.IndexOf($twitchGame,[StringComparison]::OrdinalIgnoreCase) -lt 0){$phrase="$twitchGame | $phrase"}
                    if($phrase.Length -gt 128){$phrase=if($recapPage.Kick){"Watching $twitchGame on Kick"}else{"Watching $twitchGame on Twitch"}}
                }else{$phrase=Format-EhkoPhrase $phrase}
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
            if($eventLine){
                $verify=[EhkoRecap]::Pulse($recapPage.Channel)
                if(!$verify -or $verify[0] -ne $eventStamp -or !(Test-RecapPage $recapPage)){continue}
            }
            if($theme -ge 0 -and [EhkoRecap]::Read($recapPage.Channel) -ne $theme){Wait-ForControl 1;continue}
            if($theme -ge 0 -and $clues -and [EhkoRecap]::Hints($recapPage.Channel,$theme) -ne $clues){Wait-ForControl 1;continue}
            if($chromeInput -and $source -in 'local','recapAI'){
                Sync-ChromeTopic
                if($chromeInput -cne $chromeTopic -or ![ChromeCaption]::Verify($chromeSource,$chromeInput)){Wait-ForControl 1;continue}
            }
            if($matchedLive){
                $fresh=Get-MatchedLive ([YouTubeInput]::Read()) $recapPage.Channel
                if($fresh.key -cne $matchedLive.key){Wait-ForControl 1;continue}
            }
            $confirmed=Start-StatusPages $phrase
            $grace=$null
            Write-Output ('{0:O} Activity accepted. Phrase display confirmed: {1}. Source: {2}' -f [DateTime]::UtcNow,$confirmed,$source)
            if ($confirmed) {
                $script:shownMatch=$matchedLive
                $refill=$false
                if($source -eq 'recapAI' -and $script:pendingSlot){
                    Confirm-EhkoJoke $joke
                    $refill=(!$batch -and (Get-EhkoQueued) -le $refillAt)
                }
                $videoRefill=$false
                if($script:youtubePlaying -and $source -eq 'local' -and $script:pendingSlot){
                    Confirm-EhkoJoke $candidate
                    $videoRefill=(!$batch -and (Get-EhkoQueued) -le $refillAt)
                }
                $last=$phrase
                if(($recapPage -and $presenceSession.heading) -or $recapPage.Kick -or $theme -ge 0 -or ($captionTopic -and $source -eq 'local')){$script:sharedPage=@{Channel=$recapPage.Channel};$script:sharedMode=$specificity}
                else{$script:sharedPage=$null}
                $sentCount++
                if ($source -in 'local','recapAI') { $aiCount++ }
                $shownSource=if($theme -ge 0){$source+':'+$recapPage.Channel.ToLowerInvariant()+':'+(($theme -shr 8) -band 3)}else{$source}
                if($recapPage.Kick -and $theme -lt 0){$shownSource=if($source -eq 'local'){'kickAI'}else{'kick'}}
                if($recapPage.Kick -and $captionTopic -and $source -eq 'recapAI'){$shownSource=$shownSource.Replace('recapAI:','recapAICC:')}
                if($recapPage.Kick -and $captionTopic -and $source -eq 'local'){$shownSource='kickCC'}
                if($script:youtubePlaying){$shownSource=if($source -eq 'local' -and $script:ytCue){'youtubeCC'}elseif($source -eq 'local'){'youtubeAI'}else{'youtube'}}
                if($source -eq 'recapAI' -and $generatedMood -and $specificity -gt 0){$shownSource+=':'+$generatedMood}
                if($eventLine){
                    $script:lastEventSent=[datetime]::UtcNow.Ticks
                    $script:sharedPage=@{Channel=$recapPage.Channel};$script:sharedMode=$specificity
                    $shownSource=if($recapPage.Kick){'kickEvent'}else{'twitchEvent'}
                }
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
                        $null=Select-EhkoPhrase -RefillOnly $pool $last -NoLibrary
                    }catch{}finally{$script:titleHint='';$script:originalHeadline=''}
                }
                if($refill -and $options.Groq -and $groqWait -le [datetime]::UtcNow.Ticks -and !$chromeInput -and !$recapPage.Kick -and [EhkoRecap]::Read($recapPage.Channel) -eq $theme){
                    # Start a refill during the display interval. The next send rechecks the live context.
                    try{$null=Select-EhkoPhrase -RefillOnly 'stream' $last $theme -Clues $named -Game $twitchGame -Caption $captionTopic -DeliveryChannel $recapPage.Channel}catch{}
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
