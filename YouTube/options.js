const kick=document.querySelector("#kick");
chrome.storage.local.get({kickCaptions:true}).then(v=>kick.checked=v.kickCaptions===true);
kick.addEventListener("change",()=>chrome.storage.local.set({kickCaptions:kick.checked}));
const box=document.querySelector("#cc");
chrome.storage.local.get({captions:true}).then(v=>box.checked=v.captions);
box.addEventListener("change",()=>chrome.storage.local.set({captions:box.checked}));
