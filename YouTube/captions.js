// Independent per video. Keep only recent catalog matches and their playback times.
function ehkoCaptionTracker(terms){
  const dictionary=new Map(terms.map((t,i)=>[t,i]));
  const seen=new Map();
  let videoId="", primary=-1, lockUntil=0, prev=new Set(), lastAt=0, lastCue=0;
  function clear(){seen.clear();prev.clear();videoId="";primary=-1;lockUntil=0;lastAt=0;lastCue=0}
  function read(area,video,id,kick=false){
    const now=Date.now();
    if(id!==videoId || now-lastAt>45000){clear();videoId=id}
    lastAt=now;
    const button=kick?null:area.querySelector('.ytp-subtitles-button');
    let text="",showing=false;
    if(kick&&area){
      // Only subtitle renderers inside this player, never comments or page text.
      for(const node of area.querySelectorAll('[class~="@container/captions"], .vjs-text-track-display .vjs-text-track-cue, .plyr__captions .plyr__caption, .shaka-text-container, [data-testid="player-captions"], [data-testid="player-subtitles"], [data-a-target="player-captions"]')){
        if(!node.getClientRects().length||node.closest('[hidden],[aria-hidden="true"],[role="log"]'))continue;
        const visible=node.innerText??node.textContent??"";
        text+=" "+visible.slice(0,512);
        if(text.length>=1024)break;
      }
    }
    if(button && button.getAttribute("aria-pressed")!=="true"){clear();return []}
    if(button){
      for(const node of area.querySelectorAll(".ytp-caption-window-container .ytp-caption-segment, .caption-window .ytp-caption-segment")){
        if(text.length>=1024)break;
        text+=" "+node.textContent.slice(0,512);
      }
    }
    if(!text.trim())for(const track of Array.from(video.textTracks||[])){
      if(track.mode!=="showing" || !["subtitles","captions"].includes(track.kind))continue;
      if(kick&&track.language&&!/^en(?:g)?(?:-|$)/i.test(track.language))continue;
      showing=true;
      for(const cue of Array.from(track.activeCues||[]).slice(0,4))text+=" "+String(cue.text||"").slice(0,256);
    }
    if(kick&&text.trim())lastCue=now;
    // Kick removes its overlay in pauses between cues.
    if(!button&&!text.trim()&&!(kick&&(showing||now-lastCue<15000))){clear();return []}
    const hits=new Set();
    for(const part of text.slice(0,1024).toLowerCase().split(/[^a-z\s-]+/)){
      const words=part.trim().split(/[\s-]+/);
      for(let j=0;j<words.length;j++){
        for(let n=Math.min(words.length-j,3);n>0;n--){
          const idx=dictionary.get(words.slice(j,j+n).join(" "));
          if(idx!==undefined){hits.add(idx);j+=n-1;break}
        }
      }
    }
    for(const [k,item] of seen)if(now-item.at>=45000)seen.delete(k);
    for(const k of hits){
      if(prev.has(k))continue;
      const item=seen.get(k);
      if(!item && seen.size>=96)continue;
      seen.set(k,{at:now,n:item?Math.min(6,item.n*Math.pow(0.5,(now-item.at)/18000)+1):1});
    }
    prev=hits;
    const score=k=>seen.get(k).n*Math.pow(0.5,(now-seen.get(k).at)/18000)*(1+0.55*(terms[k].split(" ").length-1));
    const ranked=[...seen.keys()].sort((a,b)=>score(b)-score(a));
    if(!ranked.length){primary=-1;return []}
    if(!seen.has(primary)||now>=lockUntil){primary=ranked[0];lockUntil=now+30000}
    const selected=[primary];
    for(const k of ranked){
      if(selected.length===3)break;
      if(!selected.some(x=>(" "+terms[x]+" ").includes(" "+terms[k]+" ")||(" "+terms[k]+" ").includes(" "+terms[x]+" ")))selected.push(k);
    }
    return selected;
  }
  return {read,clear,recent:()=>lastCue>0&&Date.now()-lastCue<15000};
}
