'use strict';

// Run on the Windows browser lab with playwright-core beside this file.
// node lab_result_tap.cjs <export folder> <new evidence folder> <expected revision>
// After the automatic tap, inspect the PNGs and enter "tap X Y label",
// "shot label", or "exit". Only send deliberate follow-up touches here.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const readline = require('node:readline');
const { chromium } = require('playwright-core');

const [root, out, revision] = process.argv.slice(2);
assert(root && out && revision, 'Specify export, evidence folder and expected revision');
const version = JSON.parse(fs.readFileSync(path.join(root, 'version.json')));
assert.equal(version.source_revision, revision);
fs.mkdirSync(out);
const viewport = { width: 667, height: 375 };
const query = 'dev=1&autostart=1&civ=mongols&opp=english&difficulty=hard' +
    '&map=woodland_flanks&seed=1613&skip_tutorial=1&speed=3&pop=80';
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
function log(type, data) {
    const item = { utc: new Date().toISOString(), type, data };
    fs.appendFileSync(path.join(out, 'play.jsonl'), JSON.stringify(item) + '\n');
}

const mime = {
    '.html': 'text/html; charset=utf-8', '.js': 'application/javascript',
    '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
    '.svg': 'image/svg+xml', '.png': 'image/png', '.ttf': 'font/ttf',
    '.webmanifest': 'application/manifest+json',
};
const server = http.createServer((req, res) => {
    const rel = decodeURIComponent(new URL(req.url, 'http://127.0.0.1').pathname).slice(1);
    const file = path.resolve(root, rel || 'index.html');
    if (req.method !== 'GET' || !file.startsWith(path.resolve(root) + path.sep) ||
            !fs.statSync(file, { throwIfNoEntry: false })?.isFile()) {
        res.writeHead(404).end();
        return;
    }
    res.writeHead(200, {
        'Content-Type': mime[path.extname(file)] || 'application/octet-stream',
        'Cache-Control': 'no-store',
        'Cross-Origin-Opener-Policy': 'same-origin',
        'Cross-Origin-Embedder-Policy': 'require-corp',
    });
    fs.createReadStream(file).pipe(res);
});

async function run(browser) {
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const origin = 'http://127.0.0.1:' + server.address().port;
    const url = origin + '/index.html?' + query;
    const ctx = await browser.newContext({
        viewport, screen: viewport, deviceScaleFactor: 1, isMobile: true, hasTouch: true,
        serviceWorkers: 'block',
        userAgent: 'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 ' +
            '(KHTML, like Gecko) Chrome/159.0.0.0 Mobile Safari/537.36',
    });
    await ctx.route('**/*', route => {
        const target = new URL(route.request().url());
        if (target.origin === origin) return route.continue();
        log('blocked', target.origin);
        return route.abort();
    });
    await ctx.routeWebSocket('**/*', socket => socket.close());
    const page = await ctx.newPage();
    const cdp = await ctx.newCDPSession(page);
    page.on('console', msg => {
        if (['warning', 'error'].includes(msg.type()) || msg.text().includes('ERROR'))
            log('console', [msg.type(), msg.text()]);
    });
    page.on('pageerror', e => log('error', e.message));
    page.on('response', r => { if (r.status() >= 400) log('response', [r.status(), r.url()]); });
    const state = () => page.evaluate(() => window.PocketDev?.state());
    let count = 0, cursor = 0;
    async function sample() {
        const s = await state();
        log('state', s);
        if (s?.players) {
            if (s.event_count < cursor) cursor = 0;
            const ev = await page.evaluate(i => window.PocketDev.events(i), cursor);
            if (ev?.events?.length) {
                log('events', ev.events);
                cursor = ev.next;
            }
        }
        return s;
    }
    async function shot(label) {
        const name = String(++count).padStart(3, '0') + '-' + label + '.png';
        const start = Date.now();
        await page.screenshot({ path: path.join(out, name) });
        log('shot', { name, start, end: Date.now() });
        const s = await sample();
        console.log(name, { time: s?.time, result: s?.result, villagers: s?.players?.[0]?.villagers });
        return s;
    }
    async function touch(type, x, y) {
        const touchPoints = type === 'touchEnd' ? [] : [{ id: 0, x, y, radiusX: 2, radiusY: 2, force: 1 }];
        const sent = Date.now();
        await cdp.send('Input.dispatchTouchEvent', { type, touchPoints });
        const ack = Date.now();
        log(type, { x, y, sent, ack });
        return { sent, ack };
    }
    async function tap(x, y) {
        const down = await touch('touchStart', x, y);
        await sleep(46);
        const up = await touch('touchEnd');
        return { x, y, down, up };
    }

    log('start', { version, url, viewport, browser: browser.version() });
    await page.goto(url, { waitUntil: 'domcontentloaded' });
    await page.waitForFunction(() => !!window.PocketDev?.state()?.players?.length, null, { timeout: 60000 });
    await sleep(500);
    const opening = await shot('opening');
    assert.equal(opening.population_limit, 80);
    assert.equal(opening.difficulty, 2);
    assert.equal(opening.speed, 3);
    assert.equal(opening.seed, 1613);
    assert.equal(opening.map, 'woodland_flanks');
    assert.deepEqual(opening.players.map(p => p.civ), ['mongols', 'english']);
    await tap(330, 212);
    await sleep(330);
    assert.equal((await sample()).selection.types.town_center, 1);
    await tap(209, 338);
    await sleep(330);
    await shot('villager-queued');
    await touch('touchStart', 465, 235);
    for (let i = 1; i <= 12; i++) {
        await sleep(21);
        await touch('touchMove', 465 - 8 * i, 235 - 3 * i);
    }
    await touch('touchEnd');
    await sleep(450);
    const panned = await shot('pan');
    assert.notDeepEqual(panned.camera.world, opening.camera.world);
    await page.waitForFunction(n => window.PocketDev.state().players[0].villagers > n,
        opening.players[0].villagers, { timeout: 35000 });
    await shot('villager-trained');
    await page.waitForFunction(() => window.PocketDev.state().time >= 100, null, { timeout: 90000 });
    await shot('midgame');

    // Observe every rendered frame. No screenshot or log I/O between detection and touchStart.
    const poll = setInterval(() => sample().catch(e => log('sample-error', String(e))), 5000);
    let edge;
    try {
        edge = await page.evaluate(() => new Promise((resolve, reject) => {
            const start = Date.now();
            let previous = start;
            function inspect() {
                const s = window.PocketDev.state();
                const seen = Date.now();
                if (s.result != null) return resolve({ previous, seen, s });
                if (seen - start > 15 * 60 * 1000) return reject(new Error('Result timeout'));
                previous = seen;
                requestAnimationFrame(inspect);
            }
            inspect();
        }));
    } finally {
        clearInterval(poll);
    }
    const received = Date.now();
    await sleep(Math.max(0, edge.seen + 120 - received));
    const input = await tap(143, 335);
    const timing = { previous: edge.previous, seen: edge.seen, received, input,
        downMs: input.down.sent - edge.seen, upMs: input.up.sent - edge.seen };
    log('edge', { timing, state: edge.s });
    console.log(timing);
    await shot('immediate');
    await sleep(1500);
    await shot('settled');

    console.log('Ready for follow-up touches');
    for await (const line of readline.createInterface({ input: process.stdin })) {
        if (line.trim() === 'exit') break;
        const match = /^(?:tap (\d+) (\d+)|shot) ([a-zA-Z0-9-]+)$/.exec(line.trim());
        if (!match) continue;
        const [, x, y, label] = match;
        if (x != null && (+x >= viewport.width || +y >= viewport.height)) continue;
        log('operator', line);
        if (x != null) await tap(+x, +y);
        await sleep(750);
        await shot(label);
    }
}

(async () => {
    const browser = await chromium.launch({ headless: true, channel: 'chrome', args: [
        '--enable-gpu', '--disable-background-networking',
        '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1',
        '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows',
        '--disable-renderer-backgrounding',
    ] });
    try {
        await run(browser);
    } finally {
        process.stdin.destroy();
        await browser.close();
        server.close();
    }
})().catch(e => { log('fatal', String(e)); console.error(e); process.exitCode = 1; });
