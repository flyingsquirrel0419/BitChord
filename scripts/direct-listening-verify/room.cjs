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
        async function open(host, key, target = room) {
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
                    if (m.event === "request") {
                        reply(m.id, m.nonce, {playing:true, position:32, songs:[]});
                    }
                }}}};
            }, cloud);
            if (!cloud) await page.setBypassCSP(true);
            await page.goto(url);
            await page.evaluate((room,key,host) => start(room,key,host), target,key,host);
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
        await wait(guest, "state", 3);
        assert(await guest.evaluate(() => events.filter(m => m.event === "state")
            .every(m => m.snapshot.position === 32 && m.snapshot.playing && m.rtt >= 0)));
        const wrong = await open(false, randomBytes(32).toString("base64"));
        await wait(wrong, "failed");
        assert(!await wrong.evaluate(() => events.some(m => m.event === "state")));
        assert.equal(await host.evaluate(() => events.filter(m => m.event === "joined").length), 1);
        assert(await guest.evaluate(() => events.some(m => m.event === "connecting") &&
            events.some(m => m.event === "channel")));
        await host.close();
        await wait(guest, "failed");
        assert(["closed","timeout","webrtc"].includes(await guest.evaluate(() => events.find(m => m.event === "failed").reason)));
        console.log("WebRTC room checks passed", cloud ? "(PeerJS Cloud)" : "(loopback)");
    } finally {
        await browser.close();
    }
}
test().then(() => process.exit(0), error => { console.error(error); process.exit(1); });
