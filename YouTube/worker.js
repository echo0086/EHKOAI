const tabs=new Map();
let chatId="", enabled=false, native=null, retry=0, seq=0, monitor=null;
function badge(text, title) {
  chrome.action.setBadgeText({text});
  chrome.action.setTitle({title:"EHKOAI · "+title});
  chrome.action.setBadgeBackgroundColor({color:text==="!"?"#A33243":"#27605D"});
}
function waiting(){
  const reasons={navigation:"Changing videos",page:"Waiting for a video page",loading:"Waiting for the player",metadata:"Checking video title",paused:"Playback paused or ended",buffering:"Buffering or seeking",advert:"Ad playing",restricted:"Privacy filter",stalled:"Playback stopped advancing",unavailable:"Player unavailable"};
  for(const tab of tabs.values()){
    if(tab.kick||Date.now()-tab.seen>=13000)continue;
    if(tab.data)return "Check selected display and desktop settings";
    if(Object.hasOwn(reasons,tab.hold))return reasons[tab.hold];
  }
  return "Waiting for playback";
}
function publish() {
  if (!tabs.size) {
    const old=native;native=null;old?.disconnect();
    badge(enabled?"":"OFF",enabled?"Waiting for playback":"Click to resume");return;
  }
  if (!native && Date.now()>=retry) {
    const link=native=chrome.runtime.connectNative("com.ehkoai.youtube");
    link.onDisconnect.addListener(()=>{
      void chrome.runtime.lastError;
      if(native===link){native=null;retry=Date.now()+10000;badge("!","Desktop connection unavailable. Start EHKOAI.")}
    });
    link.onMessage.addListener(msg=>{
      if(native!==link)return;
      chatId=enabled&&typeof msg.chatId==="string"?msg.chatId:"";
      badge(!enabled?"OFF":msg.active||msg.kick?"ON":"",!enabled?"Click to resume":msg.active||msg.kick?"Reporting playback · Click to pause":waiting()+" · Click to pause");
    });
  }
  if(!native)return;
  const list=enabled?[...tabs.values()].filter(x=>!x.kick && x.data && Date.now()-x.seen<13000)
    .sort((a,b)=>Number(b.data.focus)-Number(a.data.focus)||Number(b.data.sound)-Number(a.data.sound)||
       Number(b.data.visible)-Number(a.data.visible)||b.order-a.order)
    .slice(0,12).map(x=>({remaining:Number.isSafeInteger(x.data.remaining)?x.data.remaining:-1,id:/^[\w-]{11}$/.test(x.data.id)?x.data.id:"",title:x.data.title,channel:typeof x.data.channel==="string"?x.data.channel.slice(0,60):"",live:x.data.live,x:x.data.x,y:x.data.y,chat:Number.isInteger(x.data.chat)?x.data.chat:-1})):[];
  const kick=enabled?[...tabs.values()].filter(x=>x.kick&&x.data&&Date.now()-x.seen<13000)
    .sort((a,b)=>Number(b.data.focus)-Number(a.data.focus)||b.order-a.order).slice(0,10)
    .map(({data:d})=>({title:d.channel,x:d.x,y:d.y,focus:!!d.focus,level:d.level,progress:d.progress,streak:d.streak})):[];
  native.postMessage({playing:list,kick});
}
function request() {
  for(const p of tabs.keys()){try{p.postMessage({enabled,chatId})}catch{}}
  publish();
}
chrome.runtime.onConnect.addListener(port=>{
  const kick=port.name==="kick"&&/^https:\/\/(www\.)?kick\.com\//.test(port.sender?.url||"");
  if(port.sender?.tab?.incognito || port.sender?.frameId!==0 ||
    (!kick&&(port.name!=="youtube"||!port.sender?.url?.startsWith("https://www.youtube.com/")))){port.disconnect();return}
  const tab={kick,seen:0,data:null,order:0};tabs.set(port,tab);
  port.onMessage.addListener(data=>{
    if(!tabs.has(port))return;
    tab.hold=data?.hold;
    if(!enabled || !data || (kick?!/^[a-z0-9_-]{1,25}$/.test(data.channel||""):typeof data.title!=="string" || data.title.length>200)) data=null;
    if(data && (!tab.data || data.channel!==tab.data.channel || data.title!==tab.data.title || data.focus&&!tab.data.focus)) tab.order=++seq;
    tab.seen=Date.now();tab.data=data;publish();
  });
  port.onDisconnect.addListener(()=>{
    tabs.delete(port);publish();
    if(!tabs.size){clearInterval(monitor);monitor=null}
  });
  if(!monitor)monitor=setInterval(request,5500);
  port.postMessage({enabled,chatId});
});
chrome.action.onClicked.addListener(async()=>{
  enabled=!enabled;
  if(!enabled)chatId="";
  if(!enabled)for(const tab of tabs.values())tab.data=null;
  await chrome.storage.local.set({enabled});request();
});
chrome.storage.local.get({enabled:true}).then(pref=>{enabled=pref.enabled;request()});
