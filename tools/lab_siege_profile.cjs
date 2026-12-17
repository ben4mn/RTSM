'use strict';

// Run beside playwright-core on the headless lab, in A/B/B/A order, e.g.
// node lab_siege_profile.cjs fifteenB siege-A1 53670f78cc5a
// node lab_siege_profile.cjs sixteenA siege-B1 7f8a9f99f5c3
// Offline synthetic approximation of daring16 at 645 s. Matching unit mix,
// camera and speed, without the original orders, terrain changes or town layout.
// Use phase windows for timings. Scopes replay the scenario in a fresh context.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { chromium } = require('playwright-core');

const [root, out, revision] = process.argv.slice(2);
assert(root && out && revision, 'Specify export, new evidence folder and expected revision');
const version = JSON.parse(fs.readFileSync(path.join(root, 'version.json')));
assert.equal(version.source_revision, revision);
assert.equal(version.source_dirty, false);
fs.mkdirSync(out);
const viewport = { width: 667, height: 375 };
const query = 'dev=1&autostart=1&civ=mongols&opp=english&difficulty=hard' +
    '&map=woodland_flanks&seed=1613&skip_tutorial=1&speed=1.5&pop=80';
const zoom = 0.44146;
const windows = [], errors = [];
function record(type, data) {
    fs.appendFileSync(path.join(out, 'play.jsonl'),
        JSON.stringify({ utc: new Date().toISOString(), type, data }) + '\n');
}

// The browser export is flat. Never serve arbitrary files outside its root.
const mime = {
    '.html': 'text/html; charset=utf-8', '.js': 'application/javascript',
    '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
    '.svg': 'image/svg+xml', '.png': 'image/png', '.ttf': 'font/ttf',
    '.webmanifest': 'application/manifest+json',
};
const server = http.createServer((req, res) => {
    const name = new URL(req.url, 'http://127.0.0.1').pathname.slice(1);
    if (name === 'api/playtest-diagnostics' && req.method === 'POST') {
        req.resume();
        res.writeHead(204).end();
        return;
    }
    const file = path.join(root, name);
    if (req.method !== 'GET' || !/^[\w.-]+$/.test(name) ||
            !fs.lstatSync(file, { throwIfNoEntry: false })?.isFile()) {
        res.writeHead(404).end();
        return;
    }
    res.writeHead(200, {
        'Content-Type': mime[path.extname(name)] || 'application/octet-stream',
        'Content-Length': fs.statSync(file).size, 'Cache-Control': 'no-store',
        'Cross-Origin-Opener-Policy': 'same-origin',
        'Cross-Origin-Embedder-Policy': 'require-corp',
    });
    fs.createReadStream(file).pipe(res);
});

function cpu() {
    const counters = os.cpus().map(core => core.times);
    return { idle: counters.reduce((n, t) => n + t.idle, 0),
        total: counters.flatMap(t => Object.values(t)).reduce((a, b) => a + b, 0) };
}

async function runCase(browser, origin, probes) {
    const prefix = probes ? 'scopes' : 'phases';
    const ctx = await browser.newContext({
        viewport, screen: viewport, deviceScaleFactor: 1, isMobile: true, hasTouch: true,
        serviceWorkers: 'block',
        userAgent: 'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 ' +
            '(KHTML, like Gecko) Chrome/159.0.0.0 Mobile Safari/537.36',
    });
    await ctx.route('**/*', route => new URL(route.request().url()).origin === origin ?
        route.continue() : route.abort());
    const page = await ctx.newPage();
    page.on('console', msg => {
        if (['warning', 'error'].includes(msg.type()) || msg.text().includes('ERROR')) {
            record('console', [prefix, msg.type(), msg.text()]);
            if (/SCRIPT ERROR|ERROR:/.test(msg.text())) errors.push(msg.text());
        }
    });
    page.on('pageerror', err => { errors.push(err.message); record('pageerror', err.message); });
    page.on('response', r => { if (r.status() >= 400) errors.push([r.status(), r.url()]); });
    const command = async (name, params) => {
        const result = await page.evaluate(([method, arg]) => window.PocketDev.cmd(method, arg), [name, params]);
        assert(result?.ok, name + ' failed ' + JSON.stringify(result));
        return result;
    };
    const state = () => page.evaluate(() => window.PocketDev.state());
    const shot = async label => {
        const file = prefix + '-' + label + '.png';
        const current = await state();
        await page.screenshot({ path: path.join(out, file) });
        record('shot', { file, state: current });
    };
    async function spawnBatch(batch) {
        // Issue the whole wave in one JS turn so the AI can't react part way through.
        const results = await page.evaluate(rows => rows.map(([player, unit, count, near, gather]) =>
            window.PocketDev.cmd('spawn', { player, unit, count, near, gather })), batch);
        record('spawn', { prefix, batch, results });
        results.forEach((result, i) => assert.equal(result.spawned, batch[i][2], JSON.stringify(result)));
    }
    async function measure(label, milliseconds) {
        const name = prefix + '-' + label;
        const before = await state();
        assert.equal(before.selection.count, 0);
        assert(!before.paused && !before.online && !before.result && before.speed === 1.5);
        assert(Math.abs(before.camera.zoom - zoom) < 0.01);
        assert.deepEqual(before.camera.tile, [13, 73]);
        const load = cpu();
        await command('perf', { on: true, probes });
        await page.waitForTimeout(milliseconds);
        const perf = await command('perf', false);
        const end = cpu();
        const after = await state();
        assert(after.time > before.time && perf.frames > 2 && perf.wall?.mean > 0);
        assert.deepEqual(after.camera.tile, before.camera.tile);
        assert(Math.abs(after.camera.zoom - zoom) < 0.01);
        const row = { name, probes, milliseconds, before, after, perf,
            fps: +(1000 / perf.wall.mean).toFixed(1),
            hostBusyPercent: Math.round(100 - 100 * (end.idle - load.idle) / (end.total - load.total)) };
        windows.push(row);
        record('window', row);
        console.log(name, 'fps', row.fps, 'wall', perf.wall, 'draws', perf.draw_calls?.mean,
            'host busy %', row.hostBusyPercent);
        assert(!after.result && !after.paused && after.selection.count === 0);
        assert(after.time > before.time + milliseconds / 2000, 'Simulation stalled');
        if (label === 'contact') {
            assert(before.players[1].military >= 49 && perf.units >= 85, 'Missing siege population');
            assert(before.first_combat_time < 0 || before.first_combat_time >= before.time - 1);
            assert(after.first_combat_time >= 0 && after.first_combat_time <= after.time);
            assert(perf.units_in_view >= 25, 'Siege out of frame');
        }
    }

    await page.goto(origin + '/index.html?' + query, { waitUntil: 'domcontentloaded' });
    await page.waitForFunction(() => !!window.PocketDev?.state()?.players?.length,
        undefined, { timeout: 45000 });
    const initial = await state();
    record('initial', { prefix, initial });
    assert(initial.seed === 1613 && initial.difficulty === 2 && initial.population_limit === 80);
    assert.deepEqual(initial.players.map(p => p.units), [
        { scout: 1, villager: 5 }, { scout: 1, villager: 5 },
    ]);
    await command('camera_to', { target: [13, 73], zoom });
    for (const player of [0, 1]) await command('age', { player, age: 3 });
    // Recreate the surviving home buildings. Fleeing workers compare refuge
    // paths across multiple buildings, which an empty starting town misses.
    const home = ['barracks', 'archery_range', 'house', 'house', 'house', 'farm', 'farm', 'farm', 'farm'];
    const sites = await page.evaluate(names => names.map(building =>
        window.PocketDev.cmd('build', { building, player: 0, near: 'p0' })), home);
    record('build', { prefix, sites });
    for (const site of sites) assert(site.ok, JSON.stringify(site));
    await spawnBatch([
        [0, 'villager', 4, 'p0', 'wood'], [0, 'villager', 3, 'p0', 'gold'],
        [0, 'villager', 1, 'p0', 'food'], [0, 'scout', 3, [16, 69]],
        [0, 'infantry', 2, [15, 68]], [0, 'cavalry', 2, [16, 68]],
        [1, 'villager', 7, 'p1', 'wood'], [1, 'villager', 7, 'p1', 'gold'],
        [1, 'villager', 7, 'p1', 'food'], [1, 'scout', 1, 'p1'],
        [1, 'archer', 3, 'p1'],
    ]);
    await page.waitForTimeout(1400);
    await measure('economy', 2500);
    // Event 340 was a 49-unit attack at [14, 68], with three fighters away.
    await spawnBatch([
        [1, 'archer', 22, [14, 66]], [1, 'infantry', 11, [14, 68]],
        [1, 'cavalry', 16, [16, 67]],
    ]);
    await measure('contact', 6000);
    await shot('after');
    record('events', await page.evaluate(() => window.PocketDev.events(0)));
    await ctx.close();
}

async function main() {
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const origin = 'http://127.0.0.1:' + server.address().port;
    const browser = await chromium.launch({ headless: true, channel: 'chrome', args: [
        '--enable-gpu', '--disable-background-timer-throttling',
        '--disable-backgrounding-occluded-windows', '--disable-renderer-backgrounding',
    ] });
    try {
        const cdp = await browser.newBrowserCDPSession();
        const { gpu } = await cdp.send('SystemInfo.getInfo');
        const metadata = { version, viewport, query, chrome: browser.version(),
            renderer: gpu.auxAttributes.glRenderer, platform: os.platform(),
            note: 'Shared host, aggregate CPU includes browser and other jobs. Staged 1.5x siege, no physical phone.' };
        record('start', metadata);
        console.log(metadata);
        for (const probes of [false, true]) await runCase(browser, origin, probes);
        fs.writeFileSync(path.join(out, 'report.json'), JSON.stringify({ metadata, windows, errors }, null, 2));
        assert.deepEqual(errors, []);
    } finally {
        await browser.close();
    }
}
main().catch(error => {
    record('failure', String(error.stack || error));
    console.error(error);
    process.exitCode = 1;
}).finally(() => server.close());
