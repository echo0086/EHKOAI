const fs=require("node:fs"),vm=require("node:vm"),assert=require("node:assert/strict");
const id="Abcdefghijk",events={},messages=[];
let now=10000,blocked=false,ad=false,privateBadge=false,related=false,overlay=false,visible=false;
const port={onMessage:{addListener(fn){this.send=fn}},onDisconnect:{addListener(){}},postMessage(x){messages.push(x)}};
const window={addEventListener(){}};window.top=window;
const video={paused:false,ended:false,readyState:4,seeking:false,currentTime:10,duration:12345,playbackRate:1,volume:1,
 closest(q){return q==="#movie_player"?area:q.includes(".ad-showing")&&ad?{}:null}};
const area={
 querySelectorAll(q){
   if(q.startsWith("video"))return [{...video,paused:true},video];
   if(q.includes("ad-player"))return overlay?[{getClientRects:()=>visible?[1]:[]}]:[];
   if(q.includes("badge"))return privateBadge?[{closest:()=>related?{}:null}]:[];
   return [];
 },
 querySelector(q){return q.includes("h1")?{textContent:"Example public video"}:q===".ytp-live-badge"?{getClientRects:()=>[1]}:null}
};
const document={title:"Example public video - YouTube",hidden:false,hasFocus:()=>true,
 addEventListener(k,f){events[k]=f},querySelector(q){return !blocked&&q.includes(id)?area:null}};
const ctx={URL,window,document,location:{href:"https://www.youtube.com/watch?v="+id},screen:{availLeft:0,availWidth:1280,availTop:0,availHeight:720},
 Date:{now:()=>now},setTimeout(){},getComputedStyle:()=>({visibility:"visible",opacity:"1"}),
 chrome:{extension:{inIncognitoContext:false},runtime:{id:"test",connect:()=>port}},ehkoLiveChat:()=>({clear:()=>-1}),EHKO_TOPICS:[]};
vm.runInNewContext(fs.readFileSync("YouTube/player.js","utf8"),ctx);
function read(){port.onMessage.send({enabled:true});return messages.at(-1)}
assert.equal(read().live,true);
overlay=true;assert.equal(read().id,id);
visible=true;assert.equal(read().hold,"advert");
visible=false;ad=true;assert.equal(read().hold,"advert");ad=false;
privateBadge=true;assert.equal(read().hold,"restricted");related=true;assert.equal(read().id,id);
video.paused=true;assert.equal(read().hold,"paused");video.paused=false;
events["yt-navigate-start"]();assert.equal(read().hold,"navigation");
now+=5000;blocked=true;assert.equal(read().hold,"loading");blocked=false;assert.equal(read().id,id);
document.title="Other video";assert.equal(read().hold,"metadata");document.title="Example public video";
now+=17000;assert.equal(read().hold,"stalled");video.currentTime++;assert.equal(read().id,id);
console.log("YouTube playback, DVR, stale overlays, active ads, privacy, navigation, stalls and recovery passed");
