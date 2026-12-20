(() => {
  if (chrome.extension.inIncognitoContext || window.top !== window) return;
  let port, active = true, enabled = false, navigating = false, last = "", lastTime = 0, moved = 0;
  const captions=ehkoCaptionTracker(EHKO_TOPICS);
  let cc=false,readAt=0;
  function sample() {
    if (!enabled || navigating) return null;
    const url = new URL(location.href);
    const shorts = url.pathname.startsWith("/shorts/");
    const id = shorts ? url.pathname.split("/")[2] : url.pathname === "/watch" ? url.searchParams.get("v") : url.pathname.startsWith("/live/") ? url.pathname.split("/")[2] : "";
    if (!id || !/^[\w-]{11}$/.test(id)) return null;
    const area = document.querySelector(shorts ? "ytd-reel-video-renderer[is-active]" : "ytd-watch-flexy");
    if (!area || (!shorts && area.getAttribute("video-id") !== id)) return null;
    const video = area.querySelector("video.html5-main-video");
    if (!video || video.paused || video.ended || video.readyState < 2 || video.seeking ||
        video.closest(".ad-showing,.ad-interrupting") || area.querySelector(".ytp-ad-player-overlay:not([hidden])")) return null;
    if (area.querySelector('ytd-badge-supported-renderer [aria-label*="private" i], .badge-style-type-members-only, .badge-style-type-unlisted')) return null;
    const heading = area.querySelector(shorts ? "h2, .ytShortsVideoTitleViewModelShortsVideoTitle, #video-title" :
      "ytd-watch-metadata h1, h1.ytd-watch-metadata, #title h1, h1.title");
    const title = heading?.textContent?.replace(/\s+/g," ").trim();
    if (!title || title.length > 200 || /porn|nsfw|xxx|18\s*\+|adult only|erotic|nudity|onlyfans|sexual|private video|members only|unlisted/i.test(title)) return null;
    if (!shorts && !document.title.replace(/\s+/g," ").includes(title)) return null;
    if (id !== last || lastTime !== video.currentTime) moved = Date.now();
    last = id; lastTime = video.currentTime;
    if (Date.now()-moved > 16000) return null;
    const live = video.duration === Infinity || !!video.closest(".ytp-live");
    // Limit author lookup to the current video's owner, never recommendations or chat.
    const owner=area.querySelector(shorts
      ? "ytd-channel-name a, .ytReelChannelBarViewModelChannelName a, #channel-name a, yt-reel-channel-bar-view-model a[href^='/@']"
      : "ytd-watch-metadata #owner #channel-name a, #upload-info #channel-name a, ytd-video-owner-renderer #channel-name a");
    const channel=(owner?.textContent||"").replace(/\s+/g," ").trim().replace(/^@/,"");
    const remaining=!live && Number.isFinite(video.duration) && video.playbackRate>0
      ? Math.max(0,Math.min(2147483647,Math.floor((video.duration-video.currentTime)/video.playbackRate))) : -1;
    return {remaining, id, title, channel:channel.length<=60?channel:"", live, topics:cc?captions.read(area,video,id):[], focus:document.hasFocus() && !document.hidden,
      visible:!document.hidden, sound:!video.muted && video.volume > 0,
      x:Math.round(screen.availLeft+screen.availWidth/2),y:Math.round(screen.availTop+screen.availHeight/2)};
  }
  function report() {
    if (!port) return;
    try { const state=sample(); if(!state)captions.clear(); port.postMessage(state); } catch { captions.clear();try {port.postMessage(null)} catch {} }
  }
  function connect() {
    if (!active || !chrome.runtime?.id) return;
    try {
      const p = port = chrome.runtime.connect({name:"youtube"});
      p.onMessage.addListener(msg => {enabled = msg.enabled; cc=msg.cc===true; if(!enabled||!cc)captions.clear(); report()});
      p.onDisconnect.addListener(() => {
        void chrome.runtime.lastError;
        if (port===p) {port=null;if(active)setTimeout(connect,4000)}
      });
    } catch {}
  }
  document.addEventListener("timeupdate",()=>{
    if(!enabled || !cc || Date.now()-readAt<1200)return;
    readAt=Date.now();
    try{if(!sample())captions.clear()}catch{captions.clear()}
  },true);
  document.addEventListener("seeking",()=>{captions.clear();report()},true);
  for(const name of ["playing","pause","ended","volumechange","visibilitychange","loadedmetadata","seeked","ratechange"])
    document.addEventListener(name,report,true);
  for(const name of ["focus","blur","resize"]) window.addEventListener(name,report);
  document.addEventListener("yt-navigate-start",()=>{navigating=true;report()});
  document.addEventListener("yt-navigate-finish",()=>{navigating=false;report();setTimeout(report,700)});
  window.addEventListener("pagehide",()=>{active=false;captions.clear();port?.disconnect();port=null});
  window.addEventListener("pageshow",()=>{active=true;if(!port)connect()});
  connect();
})();
