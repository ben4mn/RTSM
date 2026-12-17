'use strict';

// On the browser lab beside node_modules/playwright-core, run
// node lab_selection_profile.cjs <export> <new evidence folder> <12-char revision>
// Optional fourth argument: 0.44 or 0.9 to measure only one zoom.
// Offline staging only. Real M and Escape inputs, ordinary automatic combat.
// Time windows never include screenshots. Only compare like probe settings.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { chromium } = require('playwright-core');

const [root, out, revision, zoomOnly] = process.argv.slice(2);
assert(root && out && revision, 'Specify export, new evidence folder and expected revision');
const version = JSON.parse(fs.readFileSync(path.join(root, 'version.json')));
assert.equal(version.source_revision, revision);
assert.equal(version.source_dirty, false);
const zooms = zoomOnly ? [Number(zoomOnly)] : [0.9, 0.44];
assert(zooms.every(z => [0.9, 0.44].includes(z)));
fs.mkdirSync(out);
const viewport = { width: 844, height: 390 };
const query = 'dev=1&autostart=1&civ=french&opp=english&difficulty=medium' +
    '&map=woodland_flanks&seed=1613&skip_tutorial=1&speed=2&pop=100';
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

async function runCase(browser, origin, zoom, stage) {
    const prefix = Math.round(zoom * 100) + '-' + stage;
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
    page.on('response', r => { if (r.status() >= 400) record('http-error', [r.status(), r.url()]); });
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
    async function select(on) {
        const key = on ? 'm' : 'Escape';
        await page.keyboard.press(key);
        record('key', { prefix, key });
        await page.waitForFunction(n => window.PocketDev.state().selection.count === n,
            on ? 30 : 0, { timeout: 3000 });
    }
    async function spawn(player, unit, count, dx, dy) {
        const near = [center[0] + dx, center[1] + dy];
        const result = await command('spawn', { player, unit, count, near });
        assert.equal(result.spawned, count);
        record('spawn', { prefix, player, unit, count, near });
    }
    async function measure(label, probes, milliseconds, selected) {
        const name = prefix + '-' + label;
        const before = await state();
        assert.equal(before.selection.count, selected);
        assert(!before.paused && !before.online && !before.result && before.speed === 2);
        assert(Math.abs(before.camera.zoom - zoom) < 0.01);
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
        if (stage === 'idle') assert.equal(after.selection.count, selected);
        else assert(after.first_combat_time >= 0 && after.first_combat_time <= after.time,
            'No combat in ' + name);
    }

    await page.goto(origin + '/index.html?' + query, { waitUntil: 'domcontentloaded' });
    await page.waitForFunction(() => !!window.PocketDev?.state()?.players?.length,
        undefined, { timeout: 45000 });
    await page.waitForTimeout(650);
    const initial = await state();
    const center = initial.sacred_site.tile;
    assert.equal(initial.players[0].military, 0);
    await command('camera_to', { target: 'sacred', zoom });
    await spawn(0, 'cavalry', 12, -2, 0);
    await spawn(0, 'infantry', 12, 1, -2);
    await spawn(0, 'archer', 6, 0, 2);
    await page.waitForTimeout(1800);
    const probe = await command('probe', { filter: 'own' });
    record('staged', { prefix, center, probe, state: await state() });
    assert(probe.units.length >= 30, 'Army outside visible field');
    if (stage === 'idle') {
        await shot('before');
        await measure('before', false, 4000, 0);
        await select(true);
        await page.waitForTimeout(2200);
        await shot('selected');
        await measure('selected', false, 4000, 30);
        await measure('selected-scopes', true, 3000, 30);
        await select(false);
        await page.waitForTimeout(1200);
        await shot('cleared');
        await measure('cleared', false, 4000, 0);
        await measure('cleared-scopes', true, 3000, 0);
    } else {
        const chosen = stage !== 'fight-clear';
        if (chosen) await select(true);
        await page.waitForTimeout(1000);
        await spawn(1, 'infantry', 14, 2, 0);
        await spawn(1, 'archer', 10, 3, -2);
        await spawn(1, 'cavalry', 6, 1, 2);
        if (stage === 'pictures') {
            for (let i = 0; i < 6; i++) {
                await page.waitForTimeout(350);
                await shot('contact-' + i);
            }
        } else {
            await measure('contact', stage === 'fight-scopes', 3500, chosen ? 30 : 0);
            await shot('after');
        }
    }
    record('end', { prefix, state: await state() });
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
            note: 'Shared host, aggregate CPU includes browser and other jobs. Staged 2x combat, no physical phone.' };
        record('start', metadata);
        console.log(metadata);
        for (const zoom of zooms) {
            for (const stage of ['idle', 'fight-clear', 'fight-selected', 'fight-scopes', 'pictures']) {
                await runCase(browser, origin, zoom, stage);
            }
        }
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
