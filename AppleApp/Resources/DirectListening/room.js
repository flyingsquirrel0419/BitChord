// Signalling sees the room identifier, never the invitation key.
// Guests request fresh snapshots; a random challenge binds each response
// to one outstanding request even across app launches and clock changes.
"use strict";
const notify = data => window.webkit.messageHandlers.direct.postMessage(data);
const encode = text => new TextEncoder().encode(text);
const pack = bytes => btoa(String.fromCharCode(...bytes));
const unpack = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));
let peer, key, host, outgoing, poll, health, lastReply;
const listeners = new Set(), pending = new Map();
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
    clearInterval(poll);
    clearInterval(health);
    old.destroy();
    notify({event:"failed", reason});
}
function accept(c) {
    if (!host || listeners.size >= 9) { c.close(); return; }
    listeners.add(c);
    let verified = false, last = -Infinity;
    const timeout = setTimeout(() => drop(), 12000);
    function drop() {
        if (!listeners.delete(c)) return;
        clearTimeout(timeout);
        c.close();
        if (verified) notify({event:"left"});
    }
    c.on("close", drop);
    c.on("error", drop);
    c.on("data", async wire => {
        try {
            if (performance.now() - last < 150) return;
            last = performance.now();
            const nonce = await openPacket(wire,"request");
            if (!c.open || typeof nonce !== "string" || nonce.length !== 24) return drop();
            if (!verified) {
                clearTimeout(timeout);
                verified = true;
                notify({event:"joined"});
            }
            // Ask Swift for the current position only when a listener needs it.
            notify({event:"request", id:c.connectionId, nonce});
        } catch { drop(); }
    });
}
async function reply(id, nonce, snapshot) {
    const c = [...listeners].find(x => x.connectionId === id);
    if (!c?.open) return;
    const wire = await seal({nonce, snapshot},"state");
    if (c.open) c.send(wire);
}
function follow(c) {
    outgoing = c;
    c.on("error", () => fail("webrtc"));
    c.on("close", () => fail("closed"));
    c.on("open", () => {
        notify({event:"channel"});
        lastReply = performance.now();
        const request = async () => {
            if (!peer || !c.open || performance.now()-lastReply > 12000) return fail("timeout");
            const nonce = pack(crypto.getRandomValues(new Uint8Array(16)));
            pending.set(nonce,performance.now());
            try { c.send(await seal(nonce,"request")); } catch { fail("webrtc"); }
        };
        poll = setInterval(request,750);
        request();
    });
    c.on("data", async wire => {
        try {
            const {nonce,snapshot} = await openPacket(wire,"state");
            const start = pending.get(nonce);
            if (start === undefined) return;
            for (const [n,t] of pending) if (t <= start) pending.delete(n);
            const rtt = performance.now()-start;
            if (rtt > 3000) return;
            lastReply = performance.now();
            notify({event:"state",snapshot,rtt});
        } catch { fail("invalid"); }
    });
}
async function start(room, secret, hosting) {
    host = hosting;
    key = await crypto.subtle.importKey("raw",unpack(secret),"AES-GCM",false,["encrypt","decrypt"]);
    const options = {secure:true, config:{iceServers:[{urls:"stun:stun.l.google.com:19302"}]}};
    peer = new Peer(host ? room : "bc-"+crypto.randomUUID(),options);
    peer.on("error", error => fail(error.type));
    peer.on("close", () => fail("socket-closed"));
    peer.on("disconnected",() => {
        if (!host && outgoing?.open) return;
        if (peer) peer.reconnect();
    });
    peer.on("connection",accept);
    peer.on("open",() => {
        if (host) notify({event:"ready"});
        else if (!outgoing) {
            notify({event:"connecting"});
            follow(peer.connect(room,{serialization:"json",reliable:true}));
        }
    });
    health = setInterval(() => {
        if (host && peer?.disconnected) fail("socket-closed");
    },15000);
}
notify({event:"loaded"});
