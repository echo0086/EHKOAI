(() => {
  if (chrome.extension.inIncognitoContext || window.top !== window) return;
  let port, active = true, enabled = false, navigationUntil = 0, last = "", lastTime = 0, moved = 0;
  const chat=ehkoLiveChat(EHKO_TOPICS);
  let chatId="";
  function sample() {
    if (!enabled) return null;
    if (Date.now()<navigationUntil) return {hold:"navigation"};
    const url = new URL(location.href);
    const shorts = url.pathname.startsWith("/shorts/");
    const id = shorts ? url.pathname.split("/")[2] : url.pathname === "/watch" ? url.searchParams.get("v") : url.pathname.startsWith("/live/") ? url.pathname.split("/")[2] : "";
    if (!id || !/^[\w-]{11}$/.test(id)) return {hold:"page"};
    const area = document.querySelector(shorts ? "ytd-reel-video-renderer[is-active]" : 'ytd-watch-flexy[video-id="'+id+'"]');
    if (!area) return {hold:"loading"};
    const showing = el => !!el.getClientRects().length && getComputedStyle(el).visibility!=="hidden" && getComputedStyle(el).opacity!=="0";
    const players=[...area.querySelectorAll("video.html5-main-video")].filter(v=>!v.closest("ytd-compact-video-renderer,ytd-video-preview,ytd-rich-item-renderer,ytd-thumbnail"));
    const video=players.find(v=>v.closest("#movie_player")&&!v.paused&&!v.ended) || players.find(v=>!v.paused&&!v.ended) || players[0];
    if (!video) return {hold:"loading"};
    if (video.paused || video.ended) return {hold:"paused"};
    if (video.readyState<2 || video.seeking) return {hold:"buffering"};
    const player=video.closest("#movie_player")||area;
    if (video.closest(".ad-showing,.ad-interrupting") || [...player.querySelectorAll(".ytp-ad-player-overlay:not([hidden])")].some(showing)) return {hold:"advert"};
    const labels=area.querySelectorAll('ytd-badge-supported-renderer [aria-label*="private" i], .badge-style-type-members-only, .badge-style-type-unlisted');
    if ([...labels].some(el=>!el.closest("ytd-compact-video-renderer,ytd-rich-item-renderer,ytd-playlist-panel-video-renderer,#related"))) return {hold:"restricted"};
    const heading = area.querySelector(shorts ? "h2, .ytShortsVideoTitleViewModelShortsVideoTitle, #video-title" :
      "ytd-watch-metadata h1, h1.ytd-watch-metadata, #title h1, h1.title");
    const title = heading?.textContent?.replace(/\s+/g," ").trim();
    if (!title) return {hold:"metadata"};
    if (title.length > 200 || /porn|nsfw|xxx|18\s*\+|adult only|erotic|nudity|onlyfans|sexual|private video|members only|unlisted/i.test(title)) return {hold:"restricted"};
    if (!shorts && !document.title.replace(/\s+/g," ").includes(title)) return {hold:"metadata"};
    if (id !== last || lastTime !== video.currentTime) moved = Date.now();
    last = id; lastTime = video.currentTime;
    if (Date.now()-moved > 16000) return {hold:"stalled"};
    // DVR streams can have a finite duration. The live control is a sibling of the video.
    const badge=area.querySelector(".ytp-live-badge");
    const live = video.duration === Infinity || !!video.closest(".ytp-live") ||
      !!(badge&&badge.getClientRects().length&&getComputedStyle(badge).visibility!=="hidden");
    // Limit author lookup to the current video's owner, never recommendations or chat.
    const owner=area.querySelector(shorts
      ? "ytd-channel-name a, .ytReelChannelBarViewModelChannelName a, #channel-name a, yt-reel-channel-bar-view-model a[href^='/@']"
      : "ytd-watch-metadata #owner #channel-name a, #upload-info #channel-name a, ytd-video-owner-renderer #channel-name a");
    const channel=(owner?.textContent||"").replace(/\s+/g," ").trim().replace(/^@/,"");
    const remaining=!live && Number.isFinite(video.duration) && video.playbackRate>0
      ? Math.max(0,Math.min(2147483647,Math.floor((video.duration-video.currentTime)/video.playbackRate))) : -1;
    return {remaining, id, title, channel:channel.length<=60?channel:"", live, chat:live&&id===chatId?chat.read(area,id):chat.clear(), focus:document.hasFocus() && !document.hidden,
      visible:!document.hidden, sound:!video.muted && video.volume > 0,
      x:Math.round(screen.availLeft+screen.availWidth/2),y:Math.round(screen.availTop+screen.availHeight/2)};
  }
  function report() {
    if (!port) return;
    try { const state=sample(); if(!state||state.hold)chat.clear(); port.postMessage(state); } catch { chat.clear();try {port.postMessage({hold:"unavailable"})} catch {} }
  }
  function connect() {
    if (!active || !chrome.runtime?.id) return;
    try {
      const p = port = chrome.runtime.connect({name:"youtube"});
      p.onMessage.addListener(msg => {enabled = msg.enabled; chatId=msg.chatId||""; if(!enabled||!chatId)chat.clear(); report()});
      p.onDisconnect.addListener(() => {
        void chrome.runtime.lastError;
        if (port===p) {port=null;if(active)setTimeout(connect,4000)}
      });
    } catch {}
  }
  document.addEventListener("seeking",()=>{chat.clear();report()},true);
  for(const name of ["playing","pause","ended","volumechange","visibilitychange","loadedmetadata","seeked","ratechange"])
    document.addEventListener(name,report,true);
  for(const name of ["focus","blur","resize"]) window.addEventListener(name,report);
  document.addEventListener("yt-navigate-start",()=>{navigationUntil=Date.now()+4000;report()});
  document.addEventListener("yt-navigate-finish",()=>{navigationUntil=0;report();setTimeout(report,700)});
  window.addEventListener("pagehide",()=>{active=false;chat.clear();port?.disconnect();port=null});
  window.addEventListener("pageshow",()=>{active=true;if(!port)connect()});
  connect();
})();
