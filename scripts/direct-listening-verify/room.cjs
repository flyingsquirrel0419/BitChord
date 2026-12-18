// Run from the repository root. Default to loopback signalling. With --cloud,
// use the shipped page and public PeerJS service with a synthetic room only.
const { PeerServer } = require("peer");
const puppeteer = require("puppeteer-core");
const { randomBytes, randomUUID } = require("node:crypto");
const { pathToFileURL } = require("node:url");
const assert = require("node:assert/strict");
const cloud = process.argv.includes("--cloud");
const url = pathToFileURL("AppleApp/Resources/DirectListening/index.html").href;

async function test() {
    if (!cloud) PeerServer({ host: "127.0.0.1", port: 19181, path: "/" });
    const browser = await puppeteer.launch({
        executablePath: process.env.CHROME || "/usr/bin/google-chrome"
    });
    try {
        const secret = randomBytes(32).toString("base64");
        const room = "bc-" + randomUUID();
        async function open(host, key, target = room, name = '') {
            const page = await browser.newPage();
            await page.evaluateOnNewDocument(useCloud => {
                window.events = [];
                window.webkit = {messageHandlers: {direct: {postMessage(m) {
                    events.push(m);
                    if (m.event === "loaded" && !useCloud) {
                        const Original = window.Peer;
                        window.Peer = class extends Original {
                            constructor(id, options) {
                                super(id, {...options, host:"127.0.0.1", port:19181, secure:false, config:{iceServers:[]}});
                            }
                        };
                    }

                }}}};
            }, cloud);
            if (!cloud) await page.setBypassCSP(true);
            await page.goto(url);
            if (host !== null) {
                const link = name ? "bitchord://direct/"+target+"#"+Buffer.from(key,"base64").toString("base64url") : "";
                await page.evaluate((...args)=>start(...args),target,key,host,name ? 2 : 99,name,link);
            }
            return page;
        }
        const wait = (page, name, count = 1) => page.waitForFunction(
            (name,n) => events.filter(m => m.event === name).length >= n,
            {polling:100, timeout:25000}, name, count);
        const missing = await open(false, secret, "bc-" + randomUUID());
        await wait(missing, "failed");
        assert.equal(await missing.evaluate(() => events.find(m => m.event === "failed").reason), "peer-unavailable");
        await missing.close();
        const host = await open(true, secret);
        await wait(host, "ready");
        const guest = await open(false, secret);
        await wait(host, "joined");
        await host.evaluate(() => {
            publish("state", {playing:true, position:32, songs:[]});
            for(let i=0;i<3;i++) publish("audio",String(i));
        });
        await wait(guest, "audio", 3);
        assert.deepEqual(await guest.evaluate(() => events.filter(m=>m.event==="audio").map(m=>m.value)),["0","1","2"]);
        assert(await guest.evaluate(() => events.some(m => m.event==="state" && m.value.position===32)));
        await guest.evaluate(() => control({action:"next"}));
        await wait(host,"control");
        const edits = [{action:"move",offset:2,destination:1,revision:randomUUID()},
                       {action:"remove",offset:1,revision:randomUUID()}];
        await guest.evaluate(edits => edits.forEach(control), edits);
        await wait(host,"control",3);
        assert.deepEqual(await host.evaluate(()=>events.filter(m=>m.event==="control").slice(1).map(m=>m.value)), edits);
        await host.evaluate(() => setLocked(true));
        await wait(guest,"locked",2);
        await guest.evaluate(edits => edits.forEach(control), edits);
        await new Promise(r=>setTimeout(r,300));
        assert.equal(await host.evaluate(()=>events.filter(m=>m.event==="control").length),3);
        await host.evaluate(() => setLocked(false));
        await wait(guest,"locked",3);
        await guest.evaluate(() => offer());
        await wait(host,"offer");
        await host.evaluate(() => switchSource(events.find(m=>m.event==="offer").id));
        await wait(guest,"source");
        assert(await guest.evaluate(()=>events.find(m=>m.event==="source").local));
        await guest.evaluate(()=>publish("audio","guest"));
        await wait(host,"audio");
        await guest.evaluate(()=>publish("notice","missing"));
        await wait(host,"notice");
        await host.evaluate(()=>control({action:"pause"}));
        await wait(guest,"control");
        await guest.evaluate(()=>returnSource());
        await wait(host,"source",2);
        const wrong = await open(false, randomBytes(32).toString("base64"));
        await wait(wrong, "failed");
        assert(!await wrong.evaluate(() => events.some(m => m.event === "state")));
        assert.equal(await host.evaluate(() => events.filter(m => m.event === "joined").length), 1);
        assert(await guest.evaluate(() => events.some(m => m.event === "connecting") &&
            events.some(m => m.event === "channel")));
        if (!cloud) {
            async function browse() {
                const page = await open(null);
                await page.evaluate(()=>browseRooms());
                await wait(page,"directory");
                const result = await page.evaluate(()=>events.find(m=>m.event==="directory"));
                await page.close();
                return result;
            }
            assert.equal((await browse()).result,"empty");
            // One real guest plus 97 reserved connections. Test the host limit
            // without opening another 98 Chrome tabs.
            assert.deepEqual(await host.evaluate(()=>{
                const slots=[];
                for (let i=0;i<98;i++) {
                    const handlers={};
                    const c={on:(event,fn)=>handlers[event]=fn, close(){},send(msg){this.result=msg;}};
                    wireRoom(c);
                    handlers.open();
                    slots.push({c,handlers});
                }
                const result=[listeners.size,slots[97].c.result];
                for (const slot of slots) slot.handlers.close?.();
                return [...result,listeners.size];
            }),[98,"full",1]);
            const id = "open-"+randomUUID();
            const a = await open(true,secret,id,"First");
            await wait(a,"listing");
            const b = await open(true,randomBytes(32).toString("base64"),"open-"+randomUUID(),"Second");
            await b.waitForFunction(()=>events.some(m=>m.event==="listing" && m.value),{polling:100});
            assert.deepEqual((await browse()).rows.map(r=>r.name).sort(),["First","Second"]);
            const g = await open(false,secret,id);
            await wait(g,"count");
            assert(await g.evaluate(()=>locked || events.some(m=>m.event==="locked" && m.value)));
            assert.deepEqual(await g.evaluate(()=>events.find(m=>m.event==="count").value),{count:2,limit:2});
            const extra = await open(false,secret,id);
            await wait(extra,"failed");
            assert.equal(await extra.evaluate(()=>events.find(m=>m.event==="failed").reason),"full");
            await g.close();
            await wait(a,"left");
            assert.equal((await browse()).rows.find(r=>r.id===id).count,1);
            await a.close();
            await b.waitForFunction(()=>events.filter(m=>m.event==="listing").slice(-2).map(m=>m.value).join()==="false,true",{polling:100});
            assert.deepEqual((await browse()).rows.map(r=>r.name),["Second"]);
        }
        await host.close();
        await wait(guest, "failed");
        assert(["closed","timeout","webrtc"].includes(await guest.evaluate(() => events.find(m => m.event === "failed").reason)));
        console.log("WebRTC room checks passed", cloud ? "(PeerJS Cloud)" : "(loopback)");
    } finally {
        await browser.close();
    }
}
test().then(() => process.exit(0), error => { console.error(error); process.exit(1); });
