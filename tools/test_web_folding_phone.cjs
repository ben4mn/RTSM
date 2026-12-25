'use strict';
// Runs the real inline shell script in a minimal DOM model: a folding phone must
// never leave the game without a height, a keyboard must still be respected, and
// a match that stays slow is drawn with fewer dots.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const repo = process.argv[2] || path.resolve(__dirname, '..');
const html = fs.readFileSync(path.join(repo, 'web/pocket_shell.html'), 'utf8');
const source = html.match(/<script id="pocket-web-shell-script">([\s\S]*?)<\/script>/)[1];
let checks = 0;
function shell(inner, viewport, ratio = 3) {
    const nodes = new Map(), callbacks = new Map(), told = [];
    let frames = [], now = 0;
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
    const window = {document, navigator: {standalone: true, userAgent: 'Fixture'}, innerWidth: inner[0], innerHeight: inner[1], devicePixelRatio: ratio, performance: {now: () => now},
        CustomEvent: class { constructor(type) { this.type = type; } }, dispatchEvent(event) { told.push(event.type); },
        visualViewport: viewport && {width: viewport[0], height: viewport[1], offsetLeft: 0, offsetTop: viewport[2] || 0, addEventListener(k, fn) { callbacks.set('viewport ' + k, fn); }},
        matchMedia() { return {matches: true, addEventListener() {}}; },
        addEventListener(k, fn) { callbacks.set(k, fn); }, requestAnimationFrame(fn) { frames.push(fn); return frames.length; },
        getComputedStyle() { return {width: '48px', gap: '8px', top: '12px', minHeight: '48px', paddingLeft: '0', paddingTop: '0', paddingRight: '0', paddingBottom: '0'}; },
        PocketLaunch: {setControlsVisible() {}, setUpdateSafe(v) { return v; }}};
    vm.runInNewContext(source, {window, document, navigator: window.navigator, console});
    const canvas = [...nodes.values()].find(n => n.id === 'canvas');
    // One frame, `gap` later: what is asked for meanwhile waits for the next.
    function frame(gap = 0) { now += gap; const due = frames; frames = []; for (const run of due) run(now); }
    return {window, told, frame, size() { const s = node('pocket-app').style; return [s['--pocket-viewport-width'], s['--pocket-viewport-height'], s['--pocket-viewport-top'], canvas.width, canvas.height]; },
        fire(name, event) { callbacks.get(name)(event); frame(); },
        play(rate, seconds) { for (let i = 0; i < rate * seconds; i++) frame(1000 / rate); }};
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
const FULL = [2601, 2007], LIGHT = [1734, 1338];
const drawn = game => game.size().slice(3);
function match(ratio = 3, rate = 60) {
    const game = shell([867, 669], [867, 669], ratio);
    game.window.PocketWebShell.engineStarted();
    game.window.PocketWebShell.setControlsVisible(false);
    game.play(rate, 3);
    return game;
}
let game = match();
game.play(30, 3); same(drawn(game), FULL, 'three slow seconds are no reason yet');
game.play(30, 3); same(drawn(game), LIGHT, 'a match that stays slow is drawn with fewer dots');
same(game.size().slice(0, 3), ['867px', '669px', '0px'], 'the page itself keeps its size');
same(game.told, ['pocket-lighter-drawing'], 'the report is told, once');
game.play(60, 20); same(drawn(game), LIGHT, 'it does not change to and fro');
game.fire('resize'); same(drawn(game), LIGHT, 'nor when the window changes');
game = match(); for (let i = 0; i < 20; i++) { game.play(30, 1); game.play(60, 1.1); }
same(drawn(game), FULL, 'a slow second now and then');
game = match(3, 30); game.play(30, 20); same(drawn(game), FULL, 'a phone that saves its battery shows 30 frames and is not slow');
game.play(20, 6); same(drawn(game), LIGHT, 'until it falls to 20');
game = match(); game.window.PocketWebShell.setControlsVisible(true); game.play(20, 20); same(drawn(game), FULL, 'the menu does not count');
game = match(); game.play(3, 20); same(drawn(game), FULL, 'loading does not count');
game = match(2); game.play(20, 20); same(drawn(game), LIGHT, 'a screen with two dots for each point stays as it is'); same(game.told, [], 'and nothing is reported');
game = match(); game.fire('touchstart', {touches: [{}]}); game.play(20, 10); same(drawn(game), FULL, 'never under a finger');
game.fire('touchend', {touches: []}); game.frame(50); same(drawn(game), FULL, 'nor right after it');
game.play(20, 0.5); same(drawn(game), LIGHT, 'then it does');
assert.match(html, /@media \(display-mode: standalone\) \{ html, body \{ height: 100lvh; \} \}/, 'an installed page as tall as the large viewport leaves no black band after unfolding'); checks++;
console.log(JSON.stringify({scope: 'Actual inline shell in a minimal DOM model; the black screen and the band were seen and fixed in the iPhone Duo simulator. That fewer dots are drawn in less time was measured in WebKit on a Mac, not here', checks, passed: true}));
