// Public hosts elect a temporary directory by claiming the same PeerJS ID.
// It holds only live public listings. Browsers make a one-shot request and
// close. Private rooms never contact it and have a separate ID namespace.
"use strict";
const directoryID = "bitchord-public-rooms-v1";
const peerOptions = () => ({secure:true, config:{iceServers:[{urls:"stun:stun.l.google.com:19302"}]}});
let stopListing, stopBrowse;
function publicRow(row, id) {
    if (!row || !/^open-[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(id) ||
        typeof row.link !== "string" || !row.link.startsWith("bitchord://direct/"+id+"#") ||
        !/^[A-Za-z0-9_-]{43}$/.test(row.link.split("#")[1]) || row.link.length !== 103 ||
        typeof row.name !== "string" || !row.name.trim() || row.name.length>80 ||
        !Number.isInteger(row.limit) || row.limit<2 || row.limit>99 ||
        !Number.isInteger(row.count) || row.count<1 || row.count>row.limit) return null;
    return {id, name:row.name, link:row.link, limit:row.limit, count:row.count};
}
function advertiseRoom(owner, info) {
    if (!publicRow(info(),owner.id)) return;
    let stopped=false, attempt=0, shutdown;
    stopListing=()=>{ stopped=true; shutdown?.(); };
    function elect() {
        if (stopped) return;
        const candidate=new Peer(directoryID,peerOptions());
        let channel, timer, leader=false, done=false, lastAck=performance.now();
        const entries=new Map();
        const live=()=>!done && !stopped;
        const status=value=>notify({event:"listing",value});
        shutdown=()=>{
            done=true;
            clearInterval(timer);
            channel?.close();
            candidate.destroy();
        };
        function retry() {
            if (!live()) return;
            shutdown();
            status(false);
            setTimeout(elect, 1200+Math.random()*1800+Math.min(++attempt,5)*600);
        }
        function serve(c) {
            if (!live() || !leader) { c.close(); return; }
            let last=performance.now(), mode=null;
            const expiry=setInterval(()=>{
                if (performance.now()-last>16000) { release(); c.close(); }
            },4000);
            function release() {
                clearInterval(expiry);
                if (entries.get(c.peer)?.c===c) entries.delete(c.peer);
            }
            c.on("close",release);
            c.on("error",release);
            c.on("data",msg=>{
                if (!live() || !c.open) return;
                if (!mode && msg==="list") {
                    mode="read";
                    const rows=[publicRow(info(),owner.id), ...Array.from(entries.values(),v=>v.row)];
                    for (let i=0;i<rows.length;i+=30) c.send({rows:rows.slice(i,i+30),end:i+30>=rows.length});
                    setTimeout(()=>c.close(),2000);
                    return;
                }
                const row=publicRow(msg,c.peer);
                if (mode==="read" || !row) { c.close(); return; }
                mode="write";
                last=performance.now();
                entries.set(c.peer,{c,row});
                c.send("listed");
            });
        }
        candidate.on("connection",serve);
        candidate.on("open",()=>{
            if (!live()) return;
            leader=true;
            attempt=0;
            status(true);
        });
        candidate.on("error",e=>{
            if (!live()) return;
            if (e.type!=="unavailable-id" || leader || channel) { retry(); return; }
            channel=owner.connect(directoryID,{serialization:"json",reliable:true});
            if (!channel) { retry(); return; }
            channel.on("open",()=>{ if (live()) channel.send(info()); });
            channel.on("data",msg=>{
                if (live() && msg==="listed") {
                    lastAck=performance.now();
                    attempt=0;
                    status(true);
                }
            });
            channel.on("close",retry);
            channel.on("error",retry);
        });
        candidate.on("disconnected",()=>{ if (leader) retry(); });
        timer=setInterval(()=>{
            if (!live() || leader) return;
            if (performance.now()-lastAck>15000) retry();
            else if (channel?.open) channel.send(info());
        },4000);
    }
    elect();
}

function browseRooms() {
    stopBrowse?.();
    const reader=new Peer("reader-"+crypto.randomUUID(),peerOptions());
    const rows=new Map();
    let done=false;
    const timer=setTimeout(()=>finish("offline"),14000);
    function finish(result) {
        if (done) return;
        done=true;
        clearTimeout(timer);
        reader.destroy();
        if (result) notify({event:"directory",result,rows:result==="ok"?[...rows.values()]:[]});
    }
    stopBrowse=()=>finish(null);
    reader.on("error",e=>finish(e.type==="peer-unavailable"?"empty":"offline"));
    reader.on("connection",c=>c.close());
    reader.on("open",()=>{
        const c=reader.connect(directoryID,{serialization:"json",reliable:true});
        if (!c) { finish("offline"); return; }
        c.on("open",()=>c.send("list"));
        c.on("error",()=>finish("offline"));
        c.on("close",()=>finish("offline"));
        c.on("data",msg=>{
            if (!Array.isArray(msg?.rows) || msg.rows.length>30) { finish("offline"); return; }
            for (const item of msg.rows) {
                const row=publicRow(item,item?.id);
                if (row) rows.set(row.id,row);
            }
            if (msg.end===true) finish("ok");
        });
    });
}
