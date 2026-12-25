'use strict';
// Runs the real launch script in a minimal DOM model. iOS loads an installed game
// again behind the Home Screen when it had taken its memory and the phone is
// opened: the page is there, nobody sees it, and it gets no frame.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const source = fs.readFileSync(path.join(process.argv[2] || path.resolve(__dirname, '..'), 'web/pocket_launch.js'), 'utf8');
let checks = 0;

function launch({installed = false, afterUpdate = false} = {}) {
    const nodes = new Map(), calls = [], heard = {};
    let frames = [];
    function node(id) {
        if (!nodes.has(id)) {
            const listeners = {}, classes = new Set();
            nodes.set(id, {id, hidden: true, inert: false, disabled: false, textContent: '', dataset: {}, listeners,
                classList: {add: name => classes.add(name), remove: name => classes.delete(name), contains: name => classes.has(name), toggle() {}},
                addEventListener(name, run) { listeners[name] = run; }, setAttribute() {}, focus() {}, replaceChildren() {}, append() {}, appendChild() {}});
        }
        return nodes.get(id);
    }
    const document = {readyState: 'complete', body: node('body'), documentElement: node('html'), getElementById: node, querySelectorAll: () => [], createElement: node, addEventListener() {}};
    const window = {document, location: {hostname: 'game.example', search: ''}, POCKET_RELEASE: null,
        matchMedia: () => ({matches: installed}), addEventListener(name, run) { heard[name] = run; }, dispatchEvent() {}, scrollTo() {}, setTimeout() {}, requestIdleCallback() {},
        requestAnimationFrame(run) { frames.push(run); return frames.length; },
        PocketCinema: {open(options) { calls.push('opening ' + options.gesture); return true; }, prefetch() {}, watch() {}, whenFree() {}, download() {}, engine() {}, gameReady() {}, abort() {}},
        PocketUpdates: {getStatus: () => ({offlineReady: true}), init: async () => { calls.push('updates'); }, setSafeToReload: safe => safe,
            prepareForPlay: async () => { calls.push('prepare'); return {ready: true}; }}};
    const session = {getItem: () => afterUpdate ? '1' : null, removeItem() {}, setItem() {}};
    vm.runInNewContext(source, {window, document, navigator: {userAgent: 'Fixture', onLine: true}, sessionStorage: session, console,
        fetch: async () => { throw new Error('offline'); }, Event: class {}, ErrorEvent: class {}, MutationObserver: class { observe() {} }});
    const page = {calls, node, started: false, hold(on) { heard['pocket-update-hold']({detail: {held: on}}); }, frame() { const due = frames; frames = []; for (const run of due) run(16); }, settle: () => new Promise(done => setImmediate(done))};
    window.PocketLaunch.ready.then(() => { page.started = true; });
    return page;
}
function same(actual, expected, label) { assert.deepEqual(actual, expected, label); checks++; }

(async () => {
    for (const [name, how] of [['the installed app', {installed: true}], ['a page that came back after an update', {afterUpdate: true}]]) {
        const page = launch(how);
        await page.settle(); await page.settle();
        same([page.started, page.calls], [false, ['updates']], name + ' loads nothing while nobody sees it');
        same([page.node('pocket-welcome').hidden, page.node('pocket-boot').hidden], [true, false], name + ' shows that it is on its way');
        page.frame(); await page.settle(); await page.settle();
        same([page.started, page.calls], [true, ['updates', 'opening false', 'prepare']], name + ' starts by itself with the first frame');
        page.frame(); await page.settle();
        same(page.calls.length, 3, name + ' starts once');

        // The update that came down unseen can hold the page when it is opened,
        // and let go without loading it again: another window was busy.
        const late = launch(how);
        await late.settle(); await late.settle();
        late.hold(true);
        for (let i = 0; i < 3; i++) { late.frame(); await late.settle(); }
        same([late.started, late.calls], [false, ['updates']], name + ' waits while an update holds the page');
        late.hold(false); late.frame(); await late.settle(); await late.settle();
        same([late.started, late.calls], [true, ['updates', 'opening false', 'prepare']], name + ' starts when the update lets go');
    }
    const visit = launch();
    visit.frame(); await visit.settle();
    same([visit.started, visit.calls], [false, ['updates']], 'a visit in the browser waits for the button');
    await visit.node('pocket-play').listeners.click({}); await visit.settle();
    same([visit.started, visit.calls], [true, ['updates', 'opening true', 'prepare']], 'and the button needs no frame');
    console.log(JSON.stringify({scope: 'Actual launch script in a minimal DOM model; the reload behind the Home Screen was seen in the iPhone Duo simulator', checks, passed: true}));
})().catch(error => { console.error(error); process.exit(1); });
