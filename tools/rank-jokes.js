const fs=require('fs')
const groups=require('./index-jokes.js')
const norm=s=>s.toLowerCase().replace(/[^a-z0-9]/g,'')
const posts=new Map()
for(const j of JSON.parse(fs.readFileSync(process.argv[2],'utf8'))){
 const key=norm(j.title+j.body)
 if(j.title && j.body && j.score>0 && j.score>(posts.get(key)?.score||0)) posts.set(key,j)
}
const terms=new Map()
for(const [group,words] of Object.entries(groups)){
 for(const word of new Set(words.split(' '))){
  if(!terms.has(word))terms.set(word,[])
  terms.get(word).push(group)
 }
}
// Conservative automated screening before ranking. The app never posts corpus text.
const fragments=new RegExp([
  String.raw`fuck|porn|shit|nigg|fagg|vibrat|circumcis|autis|israel|syria|buddh|german|cigarette|syndrome|masturb`,
  String.raw`genital|incest|condom|molest|terror|lesbi|fetish|breast|erotic|erect|scrot|orgasm|cocaine|nazi|prostit`,
  String.raw`dammit|swastik|semen`
].join('|'),'i')
const blocked=[
  String.raw`911|abortion|abuse|abuse\w*|abusive|account|addict|address|adult|africa\w*|aids|alcohol|alcoholic`,
  String.raw`allah|amputee|anal|anus|anxiety|arab|asian|ass|ass\w*|assistant|atheist|attack|baby|balls|bang|bank`,
  String.raw`baptist|bastard|beaten|beating|beer|beers|behead|bible|bitch|bitch\w*|black|blind|blond\w*|blonde`,
  String.raw`blondes|blood|bloody|blowjob|bodies|bomb|bomb\w*|bombs|boner|boob|boob\w*|boobies|boobs|booze|boyfriend`,
  String.raw`bra|breast\w*|brothel|brutal|buddha|butt\w*|butts|buy|cancer|carcass|carpet|casino|catholic\w*|catholics`,
  String.raw`channel|cheat\w*|child|children|china|chinese|christian\w*|church|circumcision|click|clinton|cocaine`,
  String.raw`cock\w*|coffin|condom\w*|contact|cop|cops|corpse|crack|crackhead|crap|credit|crucifix|cruel|crypto`,
  String.raw`cum|daddy|damn|dark|dating|dead|deaf|death|democrat|denmark|depressed|depression|devil|diabetes|diagnosis`,
  String.raw`diarrhea|dick\w*|dictator|dictatorship|died?|disability|disabled|discord|disease|divorce|dm|doctor`,
  String.raw`domestic|donate|download|drown|drugs|drugs?|drunk|drunken|dumb|dying|ebola|edit|election|email|erect\w*`,
  String.raw`executed|fag|fart\w*|fat|female|feminist|follow|fuck\w*|funeral|gambling|gay|gays|gender|genocide`,
  String.raw`ghostbusters|girl|girl\w*|girls|god|gore|gun|gun\w*|hang|hanged|hanging|hangman|hangover|harass|hate\w*`,
  String.raw`heaven|hell|heroin|hillary|hindu|hitler|ho|holocaust|homeless|homo\w*|homophobia|homosexual|hooker`,
  String.raw`husband|husbands|identity|idiot|idiots|ignore|illegal|immigrant|india\w*|instructions?|intercourse`,
  String.raw`invest|isis|jail|japan\w*|jesus|jew\w*|jewish|jews|jihad|jokes?|kicked|kid\w*|kill\w*|killed|killing`,
  String.raw`leak|lesbian|lgbt|liver|loan|login|maid|males?|medical|men|message|meth|mexic\w*|mexican|midget|molestation`,
  String.raw`mom|money|moses|mother|murder|murder\w*|muslim\w*|muslims|naked|nazi\w*|nazis|nsfw|nud\w*|obama|obese`,
  String.raw`oc|onlyfans|orgasm\w*|orphan|orphan\w*|osama|overdose|pakistan|panties|panty|password|passwords?`,
  String.raw`pastor|patients?|pedo|pedophile|pee|penis|phone|piracy|piss\w*|police|political|politician|politicians`,
  String.raw`politics|poo|poop\w*|poor|pope|porn|porn\w*|pregnancy|pregnant|president|priest|priests|prison|private`,
  String.raw`prompt|prostitute|punchline|pussy|putin|rac\w*|race|racis\w*|racism|racist|rape|rape\w*|reddit\w*`,
  String.raw`refugee|religion|repost\w*|republican|retard|retard\w*|rum|russia\w*|satan|school shooting|secret`,
  String.raw`sell|send|sex\w*|sexy|shit\w*|shoot\w*|shooting|shootout|shot|sick|sign in|slave|slave\w*|slaves`,
  String.raw`slut\w*|smok\w*|smoking|soldier|spank|spanking|sperm|spouse|stabbing|stalkers?|std|stoned|strip|stripper`,
  String.raw`stupid|subscribe|suicid\w*|suicidal|suicide|system|terror\w*|terrorist\w*|terrorists|thong|tits|toilet`,
  String.raw`token|torture|toxic|tragedy|trans\w*|trump|twin towers|ugly|underwear|undress|upvote\w*|urgent|usernames?`,
  String.raw`vaccine|vagina|vagina\w*|violence|violent|virgin|vodka|vomit|wallet|war|weapon|weed|whiskey|whisky`,
  String.raw`white|whore|wife|wine|woman|women|womens`
].join('|')
const exclude=new RegExp(String.raw`https?|www\.|@|\d{3}|\b(?:${blocked})s?\b`,'i')
const unique=new Map()
for(const row of JSON.parse(fs.readFileSync(process.argv[3],'utf8').replace(/^\uFEFF/,''))){
 const text=row.full_joke.replace(/\s+/g,' ').trim()
 const key=norm(text),post=posts.get(key)
 if(!post || text.length>160 || text.length<24 || fragments.test(text) || exclude.test(text) || !/^[a-z"“][a-z0-9 ,'"“”‘’.?!:;()-]+$/i.test(text) || /[?]$/.test(text))continue
 const tags={}
 for(const t of text.toLowerCase().match(/[a-z]+/g)||[]){
  for(const g of terms.get(t)||[])if(!tags[g])tags[g]=t
 }
 if(!Object.keys(tags).length)continue
 const form=post.title.includes('?')?'riddle':/\b(but|instead|except|until)\b/i.test(post.body)?'reversal':/\b(I|my)\b/i.test(post.title)?'confession':'observation'
 unique.set(key,{score:post.score,id:post.id,form,tags,text})
}
const items=[...unique.values()].sort((a,b)=>b.score-a.score||a.id.localeCompare(b.id)).slice(0,1000)
if(items.length!==1000)throw Error('Only '+items.length)
console.log(items.length,items.at(-1).score,Object.keys(groups).filter(g=>!items.some(i=>i.tags[g])))
fs.writeFileSync('jokes/top-1000.json','[\n'+items.map((j,i)=>JSON.stringify({rank:i+1,...j})).join(',\n')+'\n]\n')
