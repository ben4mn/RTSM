'use strict';
// Runs the real inline shell script in a minimal DOM model: a folding phone must
// never leave the game without a height, and a keyboard must still be respected.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const repo = process.argv[2] || path.resolve(__dirname, '..');
const html = fs.readFileSync(path.join(repo, 'web/pocket_shell.html'), 'utf8');
const source = html.match(/<script id="pocket-web-shell-script">([\s\S]*?)<\/script>/)[1];
let checks = 0;
function shell(inner, viewport) {
    const nodes = new Map(), callbacks = new Map(), frames = [];
    function node(id) {
        if (nodes.has(id)) return nodes.get(id);
        const label = {textContent: ''};
        const element = {id, hidden: true, width: 0, height: 0, textContent: '', title: '', attrs: {},
            style: {setProperty(k, v) { this[k] = v; }, removeProperty(k) { delete this[k]; }},
            getBoundingClientRect() { const s = node('pocket-app').style; return {left: 0, top: 0, width: parseFloat(s['--pocket-viewport-width']) || 0, height: parseFloat(s['--pocket-viewport-height']) || 0}; },
            addEventListener() {}, setAttribute() {}, querySelector() { return label; }, focus() {}};
        nodes.set(id, element); return element;
    }
    const document = {getElementById: node, documentElement: {}, addEventListener() {}, fullscreenElement: null};
    const window = {document, navigator: {standalone: true, userAgent: 'Fixture'}, innerWidth: inner[0], innerHeight: inner[1], devicePixelRatio: 3,
        visualViewport: viewport && {width: viewport[0], height: viewport[1], offsetLeft: 0, offsetTop: viewport[2] || 0, addEventListener(k, fn) { callbacks.set('viewport ' + k, fn); }},
        matchMedia() { return {matches: true, addEventListener() {}}; },
        addEventListener(k, fn) { callbacks.set(k, fn); }, requestAnimationFrame(fn) { frames.push(fn); return frames.length; },
        getComputedStyle() { return {width: '48px', gap: '8px', top: '12px', minHeight: '48px', paddingLeft: '0', paddingTop: '0', paddingRight: '0', paddingBottom: '0'}; },
        PocketLaunch: {setControlsVisible() {}, setUpdateSafe(v) { return v; }}};
    vm.runInNewContext(source, {window, document, navigator: window.navigator, console});
    const canvas = [...nodes.values()].find(n => n.id === 'canvas');
    return {window, size() { const s = node('pocket-app').style; return [s['--pocket-viewport-width'], s['--pocket-viewport-height'], s['--pocket-viewport-top'], canvas.width, canvas.height]; },
        fire(name) { callbacks.get(name)(); while (frames.length) frames.shift()(); }};
}
function same(actual, expected, label) { assert.deepEqual(actual, expected, label); checks++; }

same(shell([867, 669], [867, 669]).size(), ['867px', '669px', '0px', 2601, 2007], 'an opened phone fills the screen');
same(shell([844, 390], [844, 190, 20]).size(), ['844px', '190px', '20px', 2532, 570], 'a keyboard still takes its part');
same(shell([844, 390], null).size(), ['844px', '390px', '0px', 2532, 1170], 'a browser without a visual viewport');
const phone = shell([867, 669], [867, 669]);
Object.assign(phone.window, {innerWidth: 594, innerHeight: 466});
Object.assign(phone.window.visualViewport, {width: 594, height: 0});
phone.fire('resize');
same(phone.size(), ['594px', '466px', '0px', 1782, 1398], 'closing the phone reports a height of 0: the game keeps the page');
Object.assign(phone.window, {innerWidth: 867, innerHeight: 669});
Object.assign(phone.window.visualViewport, {width: 867, height: 669});
phone.fire('viewport resize');
same(phone.size(), ['867px', '669px', '0px', 2601, 2007], 'opening it again');
assert.match(html, /@media \(display-mode: standalone\) \{ html, body \{ height: 100lvh; \} \}/, 'an installed page as tall as the large viewport leaves no black band after unfolding'); checks++;
console.log(JSON.stringify({scope: 'Actual inline shell in a minimal DOM model; the black screen and the band were seen and fixed in the iPhone Duo simulator', checks, passed: true}));
