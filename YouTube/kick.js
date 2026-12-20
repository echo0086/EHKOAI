// Only public channel playback and explicitly labelled viewer badges. No chat, cookies or account APIs.
(()=>{
 if(window!==top||chrome.extension.inIncognitoContext)return;
 let port,active=true,allowed=false;
 // The signed-in viewer's profile menu is rendered in a portal outside the header.
 let level=-1,progress=-1,streak=-1;
 function readProfile(){
  const trigger=document.querySelector('header button[aria-haspopup="dialog"][aria-expanded="true"]:has(img)');
  const dialog=trigger&&document.getElementById(trigger.getAttribute('aria-controls'));
  if(!dialog||dialog.getAttribute('role')!=='dialog'||!dialog.getClientRects().length)return;
  for(const e of dialog.querySelectorAll('span')){
   const text=e.textContent.trim();if(text.length>60)continue;
   const s=e.matches('span.sr-only')&&text.match(/^Streak:\s*(\d{1,6}) days?$/i);
   const p=text.match(/^(\d{1,3}(?:\.\d+)?)%\s+towards?\s+Lvl\s+(\d{1,6})$/i);
   if(s)streak=+s[1];
   if(p&&+p[1]<=100){progress=Math.floor(+p[1]);level=+p[2]}
  }
 }
 document.addEventListener('click',event=>{
  if(event.target.closest?.('header button[aria-haspopup="dialog"]')){
   for(const ms of [300,1100,2600])setTimeout(()=>{if(active&&port&&allowed)readProfile()},ms)
  }
 },true);
 function sample(){
  const m=location.pathname.match(/^\/([a-z0-9_-]{1,25})\/?$/i);
  if(!m||/^(?:settings|dashboard|browse|categories|following|search|clips|videos|feed|subscriptions|wallet|login|signup|messages|account|moderator|popout|drops|casino|slots|gambling|adult|nsfw)$/i.test(m[1]))return null;
  const v=document.querySelector('video');
  if(!v||v.paused||v.ended||v.readyState<2||!v.getClientRects().length)return null;
  if(/porn|nsfw|casino|gambling|onlyfans|18\s*\+|adult only|slots\b/i.test(document.title))return null;
  readProfile();
  return {channel:m[1].toLowerCase(),focus:document.hasFocus()&&!document.hidden,
   x:Math.round(screen.availLeft+screen.availWidth/2),y:Math.round(screen.availTop+screen.availHeight/2),
   level,progress,streak};
 }
 function connect(){
  if(!active||!chrome.runtime?.id)return;
  try{const p=port=chrome.runtime.connect({name:'kick'});
   p.onMessage.addListener(({enabled})=>{allowed=enabled;if(!enabled)level=progress=streak=-1;try{p.postMessage(enabled?sample():null)}catch{p.postMessage(null)}});
   p.onDisconnect.addListener(()=>{void chrome.runtime.lastError;port=null;if(active)setTimeout(connect,5000)});
  }catch{}
 }
 window.addEventListener('pagehide',()=>{active=false;port?.disconnect()});
 window.addEventListener('pageshow',()=>{active=true;if(!port)connect()});
 connect();
})();
