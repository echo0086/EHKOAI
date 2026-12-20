const box=document.querySelector("#cc");
chrome.storage.local.get({captions:true}).then(v=>box.checked=v.captions);
box.addEventListener("change",()=>chrome.storage.local.set({captions:box.checked}));
