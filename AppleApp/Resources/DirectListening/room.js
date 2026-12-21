// Signalling sees the room identifier, never the invitation key.
// A two-sided nonce binds each encrypted packet to a single channel.
"use strict";
const notify = data => window.webkit.messageHandlers.direct.postMessage(data);
const encode = text => new TextEncoder().encode(text);
const pack = bytes => btoa(String.fromCharCode(...bytes));
const unpack = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));
let peer, key, host, outgoing, health;
const listeners = new Set();
let capacity=99, isPublic=false;
let source = null, locked = false, permission;
const random = () => pack(crypto.getRandomValues(new Uint8Array(16)));
async function seal(value, direction) {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const bytes = await crypto.subtle.encrypt({name:"AES-GCM", iv, additionalData:encode(direction)},
        key, encode(JSON.stringify(value)));
    return pack(iv) + pack(new Uint8Array(bytes));
}
async function openPacket(wire, direction) {
    if (typeof wire !== "string" || wire.length > 32000) throw Error();
    const data = await crypto.subtle.decrypt({name:"AES-GCM", iv:unpack(wire.slice(0,16)),
        additionalData:encode(direction)}, key, unpack(wire.slice(16)));
    return JSON.parse(new TextDecoder().decode(data));
}
function fail(reason) {
    if (!peer) return;
    const old = peer;
    peer = null;
    clearInterval(health);
    stopListing?.();
    old.destroy();
    notify({event:"failed", reason});
}
// Serialize encryption and decryption so commands cannot overtake one another.
// Drop late audio instead of letting it delay controls indefinitely.
let audioDrops = 0;
function send(c, type, value) {
    if (!c?.open || !c.session || (host && !c.verified)) return;
    if (type === "audio" && (c.queued > 4 || c.dataChannel?.bufferedAmount > 24000)) {
        if (++audioDrops === 1) notify({event:"audioDrops",count:1});
        return;
    }
    c.queued++;
    const seq = ++c.sent;
    c.tx = c.tx.then(async () => {
        if (!c.open) return;
        c.send(await seal({seq,type,value},(host ? "down" : "up")+c.session));
    }).catch(() => c.close()).finally(() => c.queued--);
}
function broadcast(type, value) {
    for (const c of listeners) if (c !== source) send(c,type,value);
}
function switchSource(id) {
    if (!host) return;
    const next = id ? [...listeners].find(c => c.slot === id && c.requested) : null;
    if (id && !next) return;
    source = next;
    notify({event:"source",local:!source});
    for (const c of listeners) {
        const token = c === source ? c.requested : "";
        c.requested = null;
        send(c,"source",token);
    }
}
function decline(id) {
    const c = [...listeners].find(c => c.slot === id);
    if (c) {
        c.requested = null;
        send(c,"declined",true);
    }
}
function setLocked(value) {
    if (!host) return;
    locked = value;
    if (locked && source) switchSource("");
    for (const c of listeners) {
        if (locked && c.requested) decline(c.slot);
        send(c,"locked",locked);
    }
}
function offer() {
    if (host) return;
    permission = random();
    send(outgoing,"offer",permission);
}
function returnSource() {
    if (host) switchSource("");
    else { permission = null; send(outgoing,"return",true); }
}
function control(value) {
    if (host) {
        if (source) send(source,"control",value);
        else notify({event:"control",value});
    } else send(outgoing,"control",value);
}
function publish(type,value) {
    if (host) {
        if (!source) broadcast(type,value);
    } else send(outgoing,type,value);
}
function receive(c,type,value) {
    if (host) {
        if (type === "offer" && typeof value === "string" && value.length === 24) {
            if (locked || [...listeners].some(other => other.requested)) {
                send(c,"declined",true);
                return;
            }
            c.requested=value;
            notify({event:"offer",id:c.slot});
        } else if (type === "return") {
            c.requested=null;
            if (source === c) switchSource("");
            else notify({event:"withdraw",id:c.slot});
        }
        else if (type === "control" && !locked && c !== source) {
            const now = performance.now();
            if (now - c.lastControl >= 1000) {
                c.lastControl = now;
                c.controls = 0;
            }
            if (++c.controls > 12) return;
            control(value);
        } else if (c === source && (type === "audio" || type === "state" || type === "notice")) {
            notify({event:type,value});
            broadcast(type,value);
        }
    } else {
        if (type === "declined") {
            permission=null;
            notify({event:"declined"});
        } else if (type === "source") {
            if (value && (!permission || permission !== value)) { returnSource(); return; }
            permission = null;
            notify({event:"source",local:!!value});
        } else if (type === "count" || type === "locked" || type === "control" || type === "state" || type === "audio" || type === "notice") {
            notify({event:type,value});
        }
    }
}
function occupancy() {
    return 1+[...listeners].filter(c=>c.verified).length;
}
function updateCount() {
    broadcast("count",{count:occupancy(),limit:capacity});
    if (source) send(source,"count",{count:occupancy(),limit:capacity});
}
function wireRoom(c) {
    if (host) {
        if (listeners.size >= capacity-1) {
            c.on("open",()=>{ c.send("full"); setTimeout(()=>c.close(),500); });
            return;
        }
        listeners.add(c);
    } else outgoing = c;
    const slot=random();
    Object.assign(c,{slot,tx:Promise.resolve(),queued:0,sent:0,received:0,lastControl:-Infinity});
    let rx=Promise.resolve(),closed=false,waiting=0;
    let seen=performance.now();
    const watchdog=setInterval(() => {
        if (performance.now()-seen > 15000) drop("timeout");
        else if (c.session) send(c,"ping",0);
    },3000);
    function drop(reason) {
        if (closed) return;
        closed=true;
        clearInterval(watchdog);
        listeners.delete(c);
        if (source === c) switchSource("");
        if (host && c.verified) { notify({event:"left",id:slot}); updateCount(); }
        c.close();
        if (!host) fail(reason);
    }
    c.on("close",()=>drop("closed"));
    c.on("error",()=>drop("webrtc"));
    c.on("open",async () => {
        if (!host) {
            notify({event:"channel"});
            try { c.send(await seal(slot,"hello")); } catch { drop("invalid"); }
        }
    });
    c.on("data", wire => {
        if (++waiting > 80) return drop("invalid");
        rx=rx.then(async () => {
            if (closed) return;
            if (!host && !c.session && wire==="full") return drop("full");
            if (!c.session) {
                if (host) {
                    const guest=await openPacket(wire,"hello");
                    if (typeof guest !== "string" || guest.length!==24 || closed) return drop("invalid");
                    c.send(await seal(slot,"welcome"+guest));
                    c.session=guest+slot;
                } else {
                    const server=await openPacket(wire,"welcome"+slot);
                    if (typeof server !== "string" || server.length!==24 || closed) return drop("invalid");
                    c.session=slot+server;
                    send(c,"ack",true);
                    notify({event:"joined"});
                }
                return;
            }
            const {seq,type,value}=await openPacket(wire,(host?"up":"down")+c.session);
            if (closed || seq !== ++c.received) return drop("invalid");
            seen=performance.now();
            if (host && !c.verified) {
                if (type !== "ack") return drop("invalid");
                c.verified=true;
                notify({event:"joined"});
                send(c,"locked",locked);
                updateCount();
            } else if (type!=="ping") receive(c,type,value);
        }).catch(()=>drop("invalid")).finally(()=>waiting--);
    });
}
async function start(room, secret, hosting, limit=99, name="", link="") {
    capacity=Number.isInteger(limit)?Math.min(99,Math.max(2,limit)):99;
    isPublic=room.startsWith("open-");
    locked=isPublic;
    host = hosting;
    key = await crypto.subtle.importKey("raw",unpack(secret),"AES-GCM",false,["encrypt","decrypt"]);
    const options=peerOptions();
    peer = new Peer(host ? room : "bc-"+crypto.randomUUID(),options);
    peer.on("error", error => {
        // A failed outbound directory connection must never end a live room.
        if (host && isPublic && ["peer-unavailable","webrtc"].includes(error.type)) return;
        fail(error.type);
    });
    peer.on("close", () => fail("socket-closed"));
    peer.on("disconnected",() => {
        if (!host && outgoing?.open) return;
        if (peer) peer.reconnect();
    });
    peer.on("connection",c => host ? wireRoom(c) : c.close());
    peer.on("open",() => {
        if (host) {
            notify({event:"ready"});
            if (isPublic && !stopListing) advertiseRoom(peer,()=>({name,link,limit:capacity,count:occupancy()}));
        }
        else if (!outgoing) {
            notify({event:"connecting"});
            wireRoom(peer.connect(room,{serialization:"json",reliable:true}));
        }
    });
    health = setInterval(() => {
        if (audioDrops > 1) notify({event:"audioDrops",count:audioDrops - 1});
        audioDrops = 0;
        if (host && peer?.disconnected) fail("socket-closed");
    },15000);
}
notify({event:"loaded"});
