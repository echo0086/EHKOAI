// Inspect public live chat only after the desktop confirms both matching shared feeds.
// Keep catalog IDs and timestamps only. Existing messages are not evidence of recent chat.
function ehkoLiveChat(catalog){
  const index=new Map(catalog.map((term,i)=>[term,i]));
  let video="",frame=null,seen=new WeakSet(),votes=[];
  function clear(){video="";frame=null;seen=new WeakSet();votes=[];return -1}
  function read(area,id){
    try{
      const box=area.querySelector("ytd-live-chat-frame iframe#chatframe");
      if(!box||!box.getClientRects().length||!box.contentDocument)return clear();
      const doc=box.contentDocument,url=new URL(doc.URL);
      if(url.origin!=="https://www.youtube.com"||url.pathname!=="/live_chat")return clear();
      // YouTube also embeds live chat using a continuation instead of a v parameter.
      if(url.searchParams.has("v")){
        if(url.searchParams.get("v")!==id)return clear();
      }else if(!url.searchParams.has("continuation")||area.getAttribute("video-id")!==id)return clear();
      const first=video!==id||doc!==frame;
      if(first){clear();video=id;frame=doc}
      const now=Date.now();
      votes=votes.filter(v=>now-v.time<30000);
      for(const row of [...doc.querySelectorAll("yt-live-chat-text-message-renderer")].slice(-80)){
        if(seen.has(row))continue;
        seen.add(row);
        if(first||row.hasAttribute("is-deleted"))continue;
        const text=row.querySelector("#message")?.textContent||"";
        if(!text||text.length>300||/@|https?:|www\.|\d{7}/i.test(text))continue;
        const words=text.toLowerCase().match(/[a-z]+/g)||[];
        outer:for(let n=Math.min(5,words.length);n>0;n--){
          for(let i=0;i+n<=words.length;i++){
            const term=words.slice(i,i+n).join(" ");
            if(term.length>=3&&/^[a-z ]{3,40}$/.test(term)&&index.has(term)){
              votes.push({topic:index.get(term),time:now});break outer;
            }
          }
        }
      }
      const counts=new Map();let best=-1,high=1;
      for(const {topic} of votes){
        const count=(counts.get(topic)||0)+1;counts.set(topic,count);
        if(count>high){high=count;best=topic}
      }
      return best;
    }catch{return clear()}
  }
  return {read,clear};
}
