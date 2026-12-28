/* Rebuild the offline inspiration index from taivop/joke-dataset reddit_jokes.json.
   Only fixed topic labels, structural tags and numeric scores may enter the app. */
const fs = require('fs')
const groups = {
 default:'coffee pizza cheese bread clock chocolate banana potato egg chicken fish book library music dog banana computer pencil bicycle tree mirror light elephant phone',
 deadpan:'calendar clock office meeting job boss desk work homework math accounting science bank book paper traffic weather',
 dad:'dad father son daughter pun puns math spelling grammar joke school chicken cheese bread fish',
 sarcastic:'boss work job office meetings phone internet email computer coffee traffic weather',
 wholesome:'puppy dog kitten grandma grandpa baby cookie gift smile flower friend bear hug',
 grumpy:'alarm morning monday coffee traffic weather rain work job parking noise neighbors phone',
 chaos:'duck chicken banana cheese potato dinosaur clown circus elephant monkey cow squirrel penguin egg',
 hype:'coach team gym running race exercise training gold champion winner medal sports football',
 pirate:'pirate pirates ship boat captain sea treasure ocean island parrot gold fish fishing water sail',
 noir:'detective mystery case clue missing secret shadow light dark coffee rain door night hat',
 wizard:'wizard magic spell dragon castle fairy knight king queen frog genie wish wand ring',
 robot:'robot computer code software programmer machine internet phone keyboard calculator mouse data battery science math',
 sport:'football soccer basketball baseball tennis golf player coach game race team ball running sports',
 news:'news headline reporter newspaper television weather radio forecast media announcement report',
 nature:'bear deer bird fish duck frog lion tiger elephant forest tree penguin cow bee rabbit whale squirrel',
 space:'space astronaut planet moon sun earth star mars alien aliens rocket gravity universe galaxy light',
 retro:'arcade game games level score coins computer screen player keyboard mouse button mario video',
 newyear:'midnight resolution resolutions calendar countdown year january',
 mlk:'volunteer community service kindness helping neighbor',
 valentine:'valentine valentines roses chocolate date love heart flowers',
 presidents:'president presidents presidential election vote voting',
 patrick:'leprechaun clover luck lucky gold rainbow green',
 easter:'easter bunny rabbit chocolate egg eggs',
 mothers:'mother mom moms mum flowers gift breakfast',
 memorial:'memory memories remember flowers tribute',
 juneteenth:'freedom celebration community family picnic',
 fathers:'dad father dads fathers joke gift grill',
 fourth:'fireworks july independence parade grill flag barbecue',
 labor:'work job weekend vacation monday holiday office',
 halloween:'halloween ghost skeleton pumpkin vampire zombie witch monster candy',
 veterans:'salute medal parade veteran veterans uniform',
 thanksgiving:'thanksgiving turkey pie dinner family pumpkin potatoes',
 christmas:'christmas santa reindeer gifts present tree snow elf'
}
module.exports=groups
if(require.main!==module)return
const ranked = require(require('path').resolve(process.argv[2]))
 .filter(j => j.score>=100 && j.title.length+j.body.length<=160 && j.title && j.body)
 .sort((a,b)=>b.score-a.score)
const terms = new Set(Object.values(groups).join(' ').split(' '))
const best = new Map()
for(const {title,body,score} of ranked){
 const tokens=(title+' '+body).toLowerCase().match(/[a-z]+/g)||[]
 const form=title.includes('?')?'riddle':/\b(but|instead|except|until)\b/i.test(body)?'reversal':/\b(I|my)\b/i.test(title)?'confession':'observation'
 for(const term of tokens){
   if(terms.has(term)&&!best.has(term))best.set(term,{score,form})
 }
}
const lines=[]
for(const [key,words] of Object.entries(groups)){
 const matches=[...new Set(words.split(' '))].filter(t=>best.has(t)).sort((a,b)=>best.get(b).score-best.get(a).score)
 const unique=new Set()
 const items=matches.filter(t=>{const n=best.get(t).score;if(unique.has(n))return false;unique.add(n);return true}).slice(0,10)
 if(!items.length)throw Error(key)
 lines.push("    "+key+"='"+items.map(t=>t+':'+best.get(t).form+':'+best.get(t).score).join(' ')+"'")
}
const file='LocalAI.ps1'
const s=fs.readFileSync(file,'utf8')
const block='$script:ratedTopics=@{'+(s.includes('\r\n')?'\r\n':'\n')+lines.join(s.includes('\r\n')?'\r\n':'\n')+(s.includes('\r\n')?'\r\n':'\n')+'}'
if(!s.includes('$script:ratedTopics=@{'))throw Error('Missing index')
fs.writeFileSync(file,s.replace(/\$script:ratedTopics=@\{[^}]*\}/,()=>block))
