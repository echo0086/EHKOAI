const fs=require("node:fs"),vm=require("node:vm"),assert=require("node:assert/strict");
const hook=()=>({addListener(fn){this.invoke=fn}});
let state,report;
const port={onMessage:hook(),onDisconnect:hook(),postMessage(x){state=x}};
const window={addEventListener(){}};
let paused=false;
const label=value=>({getClientRects:()=>[1],closest:()=>null,getAttribute:()=>value});
const fake={window,top:window,chrome:{extension:{inIncognitoContext:false},runtime:{id:"x",connect:()=>port}},
location:{pathname:"/forge-school"},screen:{availLeft:0,availTop:0,availWidth:1080,availHeight:720},
document:{addEventListener(){},getElementById:()=>({getAttribute:()=> "dialog",getClientRects:()=>[1],querySelectorAll:()=>[{textContent:"Streak: 7 days",matches:()=>true},{textContent:"67% towards Lvl 42",matches:()=>false}]}),hidden:false,hasFocus:()=>true,title:"Forge",querySelector:()=>({getAttribute:()=> "profile",paused,readyState:4,getClientRects:()=>[1]}),
querySelectorAll:()=>[{...label("Level 888"),closest:()=>true},label("Level 42"),label("Watch streak: 7 days")]}};
vm.runInNewContext(fs.readFileSync("YouTube/kick.js","utf8"),fake);
const read=()=>port.onMessage.invoke({enabled:true});read();
assert.equal(state.channel,"forge-school");assert.equal(state.level,42);assert.equal(state.progress,67);assert.equal(state.streak,7);
paused=true;read();assert.equal(state,null);paused=false;
fake.location.pathname="/settings";read();assert.equal(state,null);
fake.location.pathname="/forge-school";fake.document.title="casino";read();assert.equal(state,null);
fake.document.title="Forge";fake.document.hidden=true;read();assert.equal(state.focus,false);
const native={onDisconnect:hook(),onMessage:hook(),postMessage:x=>report=x};
const connect=hook();
const browser={setInterval:()=>1,clearInterval(){},chrome:{action:{onClicked:hook(),setBadgeText(){},setTitle(){},setBadgeBackgroundColor(){}},runtime:{onConnect:connect,connectNative:()=>native},storage:{local:{get:()=>({then(fn){fn({enabled:true,captions:true})}})},onChanged:hook()}}};
vm.runInNewContext(fs.readFileSync("YouTube/worker.js","utf8"),browser);
const kick={sender:{tab:{},frameId:0,url:"https://kick.com/forge-school"},name:"kick",onMessage:hook(),onDisconnect:hook(),postMessage(){}};
connect.invoke(kick);kick.onMessage.invoke(state);
assert.equal(report.kick[0].level,42);assert.equal(report.kick[0].title,"forge-school");assert.equal(report.playing.length,0);
console.log("Kick playback, viewer-only badges, filtered pages and platform routing passed");
