'use strict';
// What the opening and the clips after a match do in every state, with a small
// stand-in for the page. Pictures, sound and real decoding need a browser.
const {test} = require('node:test');
const assert = require('node:assert/strict');
const createPocketCinema = require('../web/pocket_cinema.js');
const pause = (ms = 0) => new Promise((resolve) => setTimeout(resolve, ms));
const TIMES = {patience: 40, stall: 5000, hint: 15, tip: 20, fade: 10, watchPatience: 200, matchDelay: 5};

class Node extends EventTarget {
	constructor(tag) {
		super();
		const names = new Set();
		Object.assign(this, {tag, children: [], parent: null, dataset: {}, style: {}, className: '', textContent: '', attributes: {}});
		this.classList = {add: (name) => names.add(name), remove: (name) => names.delete(name), contains: (name) => names.has(name)};
	}
	append(...nodes) { for (const node of nodes) { node.parent = this; this.children.push(node); } }
	appendChild(node) { this.append(node); return node; }
	prepend(node) { node.parent = this; this.children.unshift(node); }
	after(node) { this.parent.append(node); }
	remove() { if (this.parent) this.parent.children = this.parent.children.filter((node) => node !== this); this.parent = null; }
	contains(node) { return node === this || this.children.some((child) => child.contains(node)); }
	setAttribute(name, value) { this.attributes[name] = value; }
	removeAttribute(name) { delete this.attributes[name]; }
	all() { return [this, ...this.children.flatMap((child) => child.all())]; }
}
function page(options = {}) {
	const keys = new EventTarget();
	const doc = new Node('document'), body = new Node('body'), game = new Node('div');
	const videos = [], fetched = [], session = new Map(Object.entries(options.session || {})), local = new Map(Object.entries(options.local || {}));
	const storage = (map) => ({getItem: (key) => map.has(key) ? map.get(key) : null, setItem: (key, value) => map.set(key, String(value)), removeItem: (key) => map.delete(key)});
	doc.append(body); body.append(game);
	Object.assign(doc, {body, baseURI: 'https://example.test/', visibilityState: 'visible', querySelector: () => null, getElementById: () => game, createElement(tag) {
		const node = new Node(tag);
		if (tag === 'video') {
			videos.push(node);
			Object.assign(node, {currentTime: 0, plays: [], canPlayType: () => options.noVideo ? '' : 'probably', load() {}, pause() { if (options.pausing) options.pausing(node); }, async play() {
				node.plays.push(node.muted ? 'muted' : 'sound');
				if (options.refuse && options.refuse(node)) throw Object.assign(new Error('refused'), {name: options.error || 'NotAllowedError'});
			}});
		}
		return node;
	}});
	let urls = 0;
	const w = {document: doc, scrollTo() {}, location: {hostname: 'example.test', search: '', ...options.location}, URLSearchParams, AbortController, Blob, setTimeout, clearTimeout, setInterval, clearInterval,
		URL: Object.assign(function (name, base) { return new URL(name, base); }, {createObjectURL: () => { urls++; return 'blob:' + urls; }, revokeObjectURL: () => { urls--; }}),
		requestAnimationFrame: (run) => setTimeout(run, 0), sessionStorage: storage(session), localStorage: storage(local),
		matchMedia: () => ({matches: options.reduced === true}), addEventListener: (...args) => keys.addEventListener(...args), removeEventListener: (...args) => keys.removeEventListener(...args), navigator: {connection: {saveData: options.saveData === true}, audioSession: {type: 'auto'}},
		fetch: async (name, {signal}) => {
			fetched.push(name);
			await pause(options.slow || 0);
			if (signal && signal.aborted) throw new Error('aborted');
			return {ok: options.missing !== true, arrayBuffer: async () => new ArrayBuffer(4)};
		}};
	if (options.noStorage) Object.defineProperty(w, 'localStorage', {get() { throw new Error('denied'); }});
	const cinema = createPocketCinema(w, {...TIMES, ...options.times});
	const layer = () => body.children.find((node) => node.id === 'pocket-cinema');
	return {w, cinema, body, videos: () => videos.filter((node) => node.parent), fetched, session, local, layer, urls: () => urls,
		phase: () => layer() ? layer().dataset.phase : null,
		text: () => layer().all().map((node) => node.textContent).filter(Boolean),
		async plays() { await pause(5); const video = this.videos()[0]; video.currentTime = 1; video.dispatchEvent(new Event('timeupdate')); return video; },
		// Tells whether the game would have heard it too.
		key(key, more = {}) { const event = Object.assign(new Event('keydown', {cancelable: true}), {key, ...more}); let through = false; const hear = () => { through = true; }; keys.addEventListener('keydown', hear); keys.dispatchEvent(event); keys.removeEventListener('keydown', hear); return through; },
		tap(target = layer()) { layer().dispatchEvent(Object.assign(new Event('pointerdown'), {})); const up = new Event('pointerup'); target.dispatchEvent(up); },
	};
}
const later = {local: {'pocket.opening-seen': '1'}};

test('the first start plays the fetched opening with sound and sees it to its end', async () => {
	const p = page();
	p.cinema.prefetch();
	await pause(2);
	assert.equal(p.cinema.open({gesture: true}), true);
	assert.equal(p.w.navigator.audioSession.type, 'ambient');
	const video = await p.plays();
	assert.deepEqual(video.plays, ['sound']);
	assert.equal(p.phase(), 'clip');
	assert.equal(p.local.get('pocket.opening-seen'), '1');
	assert.equal(p.fetched.length, 1, 'fetched twice');
	let free = false;
	p.cinema.whenFree().then(() => { free = true; });
	p.cinema.gameReady();
	await pause(20);
	assert.equal(p.phase(), 'clip', 'a quick download cut the first opening short');
	assert.equal(free, false);
	video.dispatchEvent(new Event('ended'));
	await pause(20);
	assert.equal(free, true);
	assert.equal(p.layer(), undefined);
	assert.equal(p.urls(), 0, 'the clip stays in memory');
	assert.equal(p.w.navigator.audioSession.type, 'auto');
});

test('a tap ends the clip: at the end picture while the game loads, in the game when it is ready', async () => {
	for (const ready of [false, true]) {
		const p = page();
		p.cinema.open({gesture: true});
		await p.plays();
		if (ready) p.cinema.gameReady();
		p.tap();
		assert.equal(ready ? p.layer().classList.contains('pk-leave') : p.phase() === 'gold', true);
		assert.equal(p.cinema.whenFree(), null);
		p.tap();
		assert.ok(p.layer(), 'a tap on the end picture does nothing');
		p.cinema.gameReady();
		await pause(20);
		assert.equal(p.layer(), undefined);
	}
});

test('a clip that is not there in time never comes back', async () => {
	for (const options of [{slow: 80}, {missing: true}]) {
		const p = page(options);
		p.cinema.open({gesture: true});
		await pause(60);
		assert.equal(p.phase(), 'gold');
		await pause(60);
		assert.equal(p.phase(), 'gold');
		assert.equal(p.local.has('pocket.opening-seen'), false, 'a clip nobody saw counts as seen');
		assert.equal(p.cinema.whenFree(), null);
		p.cinema.abort();
	}
});

test('later starts are muted, never hold anything up and leave with the game', async () => {
	const p = page(later);
	p.cinema.prefetch();
	assert.equal(p.fetched.length, 0, 'fetched before it is needed');
	p.cinema.open({gesture: true, saved: true});
	assert.equal(p.cinema.whenFree(), null);
	const video = await p.plays();
	assert.deepEqual(video.plays, ['muted']);
	p.cinema.gameReady();
	await pause(20);
	assert.equal(p.layer(), undefined);
	assert.equal(p.w.navigator.audioSession.type, 'auto');
});

test('a window that starts by itself is muted; its button begins again with sound', async () => {
	const p = page();
	p.cinema.open({gesture: false});
	const video = await p.plays();
	const button = p.layer().all().find((node) => node.tag === 'button');
	assert.equal(button.textContent, 'Sound');
	p.tap(button);
	button.dispatchEvent(new Event('click'));
	assert.deepEqual(video.plays, ['muted', 'sound']);
	assert.equal(video.currentTime, 0);
	assert.equal(p.phase(), 'clip');
	p.cinema.abort();
	const again = page(later);
	again.cinema.open({});
	assert.equal(again.layer().all().some((node) => node.tag === 'button'), false);
	again.cinema.abort();
});

test('a phone that plays nothing with sound plays muted; one that plays nothing shows the end picture', async () => {
	const quiet = page({refuse: (video) => !video.muted});
	quiet.cinema.open({gesture: true});
	assert.deepEqual((await quiet.plays()).plays, ['sound', 'muted']);
	quiet.cinema.abort();
	const still = page({refuse: () => true});
	still.cinema.open({gesture: true});
	await pause(10);
	assert.equal(still.phase(), 'gold');
	still.cinema.abort();
});

test('trouble leaves the page as it is without a clip, also after the reload of the first start', async () => {
	const broken = page({refuse: () => true, error: 'NotSupportedError'});
	broken.cinema.open({gesture: true});
	await pause(10);
	assert.equal(broken.layer(), undefined);
	const back = page({session: Object.fromEntries(broken.session)});
	assert.equal(back.cinema.open({}), false);
	for (const options of [{noVideo: true}, {noStorage: true}]) {
		const p = page(options);
		p.cinema.prefetch();
		assert.equal(p.cinema.open({gesture: true}), false);
		assert.equal(p.fetched.length, 0);
	}
	const empty = page();
	empty.cinema.open({gesture: true});
	await pause(5);
	empty.videos()[0].dispatchEvent(new Event('ended'));
	assert.equal(empty.layer(), undefined, 'a clip without a picture counted as shown');
});

test('after the reload in the middle, and with reduced motion, the end picture stands at once', async () => {
	const first = page();
	first.cinema.open({gesture: true});
	first.tap();
	const back = page({session: Object.fromEntries(first.session)});
	back.cinema.open({});
	assert.equal(back.phase(), 'gold');
	assert.equal(back.fetched.length, 0);
	const calm = page({reduced: true});
	calm.cinema.prefetch();
	calm.cinema.open({gesture: true});
	assert.equal(calm.phase(), 'gold');
	assert.equal(calm.fetched.length, 0);
	for (const p of [first, back, calm]) p.cinema.abort();
});

test('the end picture says what happens, how far it is, and one tip after another', async () => {
	const p = page({reduced: true});
	p.cinema.open({gesture: true});
	p.cinema.download(23e6, 66e6);
	assert.ok(p.text().includes('23 of 66 MB'));
	p.cinema.download(1e6, 66e6);
	assert.ok(p.text().includes('23 of 66 MB'), 'the number went back');
	const tip = () => p.layer().all().find((node) => node.className === 'pk-cinema-tip').textContent;
	const before = tip();
	assert.ok(p.cinema.TIPS.includes(before));
	await pause(30);
	assert.notEqual(tip(), before);
	const bar = () => Number(/[\d.]+/.exec(p.layer().all().find((node) => node.tag === 'i').style.transform)[0]);
	const loaded = bar();
	p.cinema.engine(0, 100);
	assert.ok(bar() >= loaded, 'the bar went back');
	p.cinema.abort();
});

test('data saving and the test harness fetch and show no clip', async () => {
	const saving = page({saveData: true});
	saving.cinema.prefetch();
	saving.cinema.open({gesture: true});
	await pause(10);
	assert.equal(saving.fetched.length, 0);
	assert.equal(saving.phase(), 'gold');
	saving.cinema.abort();
	const harness = {hostname: 'localhost', search: '?dev=1&autostart=1'};
	const p = page({location: harness});
	assert.equal(p.cinema.open({}), false);
	p.cinema.prepareMatch('a.mp4');
	await pause(20);
	assert.equal(p.fetched.length, 0);
	const asked = page({location: {...harness, search: harness.search + '&cinema=1'}});
	assert.equal(asked.cinema.open({}), true);
	asked.cinema.abort();
});

test('a match fetches its two clips once; the clip tells the game its first picture and its end', async () => {
	const p = page();
	p.cinema.prepareMatch('win.mp4', 'loss.mp4');
	assert.equal(p.cinema.matchReady('win.mp4'), false);
	assert.equal(p.cinema.playMatch('win.mp4', () => {}), false);
	await pause(20);
	p.cinema.prepareMatch('win.mp4', 'loss.mp4');
	await pause(20);
	assert.deepEqual(p.fetched, ['win.mp4', 'loss.mp4']);
	const told = [];
	assert.equal(p.cinema.playMatch('win.mp4', (what) => told.push(what)), true);
	assert.deepEqual(p.videos()[0].plays, ['muted']);
	const video = await p.plays();
	video.dispatchEvent(new Event('ended'));
	assert.deepEqual(told, ['playing', 'ended']);
	assert.equal(p.videos().length, 1, 'the last picture went before the game had its own');
	p.cinema.endMatch();
	await pause(320);
	assert.equal(p.videos().length, 0);
	assert.equal(p.urls(), 0);
	p.cinema.playMatch('win.mp4', (what) => told.push(what));
	p.w.document.visibilityState = 'hidden';
	p.w.document.dispatchEvent(new Event('visibilitychange'));
	assert.equal(told.at(-1), 'failed');
	p.cinema.endMatch();
	p.cinema.prepareMatch('other.mp4', 'loss.mp4');
	assert.equal(p.cinema.matchReady('win.mp4'), false, 'more than two clips in memory');
});

test('no key reaches the menu under the opening; Escape, Enter and Space end it like a tap', async () => {
	for (const key of ['Escape', 'Enter', ' ']) {
		const p = page();
		p.cinema.open({gesture: true});
		await p.plays();
		assert.equal(p.key('Enter', {repeat: true}), false, 'the key that chose Play is still down');
		assert.equal(p.key('Tab'), false);
		assert.equal(p.phase(), 'clip');
		p.cinema.gameReady();
		assert.equal(p.key(key), false);
		assert.ok(p.layer().classList.contains('pk-leave'));
		assert.equal(p.key(key, {repeat: true}), false, 'the same press goes on in the menu');
		await pause(20);
		assert.equal(p.key('Enter'), true, 'the game hears no keys any more');
	}
});

test('a skip while the clip is only starting does not start it again without sound', async () => {
	let refuse = null;
	const p = page({pausing: () => { if (refuse) refuse(Object.assign(new Error('paused'), {name: 'AbortError'})); }});
	p.cinema.prefetch();
	await pause(2);
	p.cinema.open({gesture: true});
	const video = p.videos()[0];
	video.play = () => { video.plays.push(video.muted ? 'muted' : 'sound'); return new Promise((resolve, reject) => { refuse = reject; }); };
	await pause(2);
	p.tap();
	await pause(5);
	assert.equal(p.phase(), 'gold');
	assert.deepEqual(video.plays, ['sound']);
	p.cinema.abort();
});

test('a phone that slept is no stalled clip, a clip that stands still is one', async () => {
	const p = page({times: {stall: 600}});
	p.cinema.open({gesture: true});
	await p.plays();
	await pause(300);
	for (const until = Date.now() + 900; Date.now() < until;); // Nothing of the page runs, no timer either.
	await pause(50);
	assert.equal(p.phase(), 'clip', 'the sleep counted as a stall');
	await pause(1000);
	assert.equal(p.layer(), undefined, 'a clip that stands still stays');
});

test('a pause in the match does not fetch a clip that is on its way a second time', async () => {
	const p = page({slow: 40});
	p.cinema.prepareMatch('win.mp4', 'loss.mp4');
	await pause(20);
	p.cinema.prepareMatch('win.mp4', 'loss.mp4');
	await pause(120);
	assert.deepEqual([...p.fetched].sort(), ['loss.mp4', 'win.mp4']);
});
