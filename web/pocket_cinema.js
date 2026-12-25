/* The clips around the game: the opening while it loads, and the one after a
   match. They are decoration. Whatever fails here takes the clip away and
   leaves the page as it is without one; nothing ever waits for a clip, except
   the very first opening, which plays to its end unless somebody taps. */
(function (root, factory) {
	'use strict';
	if (typeof module === 'object' && module.exports) module.exports = factory;
	else root.PocketCinema = factory(root);
})(typeof window !== 'undefined' ? window : globalThis, function createPocketCinema(w, options = {}) {
	const doc = w.document;
	const OPENING = 'cinema_opening.mp4';
	const SEEN = 'pocket.opening-seen';
	const SHOWN = 'pocket.cinema-shown'; // This start has had its clip: a reload in the middle goes on with the end picture.
	const TYPE = 'video/mp4; codecs="avc1.64001F, mp4a.40.2"';
	const time = Object.assign({patience: 1000, stall: 1500, hint: 1500, tip: 5000, fade: 400, watchPatience: 20000, matchDelay: 8000}, options);
	const TIPS = [
		'Pull down on your men: they fall back.',
		'Hold Train, tap with the other thumb.',
		'Pull Archers up: one more Archer, and Train stays closed.',
		'Tap a place: your soldiers march and your hand is free again.',
		'Pull up on a place or an enemy: that comes next.',
		'Tap the dark: your Scout rides there.',
		'Tap a tree or gold: villagers go there. Tap again: one more.',
		'Enemies at home? Tap the notice: it takes you there and picks your soldiers.',
		'Tap Save hurt in a fight: the wounded run home and heal.',
		'Warriors stop Riders, Riders catch Archers, Archers stop Warriors.'
	];
	const SAVING = 'Saving the game for offline play. Keep this page open for a moment.';
	const OPENING_GAME = 'Opening the game…';

	const params = new w.URLSearchParams(w.location.search);
	const harness = ['localhost', '127.0.0.1'].includes(w.location.hostname) && params.get('dev') === '1' && params.get('autostart') === '1';
	const enabled = !harness || params.get('cinema') === '1';
	let resumed = false, broken = false; // broken: this start had trouble with its clip and goes on without any.
	try {
		const last = w.sessionStorage.getItem(SHOWN);
		resumed = last === '1'; broken = last === 'broken';
		w.sessionStorage.removeItem(SHOWN);
	} catch (_) { /* no storage */ }

	const reduced = () => w.matchMedia('(prefers-reduced-motion: reduce)').matches;
	const savesData = () => !!(w.navigator.connection && w.navigator.connection.saveData);
	function playable() {
		try { return doc.createElement('video').canPlayType(TYPE) !== '' && typeof w.fetch === 'function' && !!w.URL.createObjectURL; }
		catch (_) { return false; }
	}
	// null: this browser keeps nothing, so nobody can tell a first start from a later one.
	function seen() {
		try {
			w.localStorage.setItem(SEEN + '.test', '1'); w.localStorage.removeItem(SEEN + '.test');
			return w.localStorage.getItem(SEEN) === '1';
		} catch (_) { return null; }
	}
	function mark(value) {
		try { if (value) w.sessionStorage.setItem(SHOWN, value); else w.sessionStorage.removeItem(SHOWN); } catch (_) { /* no storage */ }
	}
	function remember() { try { w.localStorage.setItem(SEEN, '1'); } catch (_) { /* next time again */ } }

	// Safari asks a server for byte ranges and the release cache answers with
	// whole files: load all of it, then play it from memory.
	async function load(name, signal, priority) {
		if (savesData() && !(w.caches && await w.caches.match(new w.URL(name, doc.baseURI).href))) throw new Error('saves data');
		const response = await w.fetch(name, {signal, priority, credentials: 'same-origin'});
		if (!response.ok) throw new Error('clip unavailable');
		const bytes = await response.arrayBuffer();
		const clip = new w.Blob([bytes], {type: 'video/mp4'});
		if (w.PocketUpdates && w.PocketUpdates.keep) w.PocketUpdates.keep(name, bytes).catch(() => {});
		return clip;
	}
	function makeVideo(muted) {
		const video = doc.createElement('video');
		video.muted = muted; video.playsInline = true; video.preload = 'auto';
		if (muted) video.setAttribute('muted', '');
		video.setAttribute('playsinline', '');
		video.setAttribute('aria-hidden', 'true');
		video.tabIndex = -1;
		video.disablePictureInPicture = true; video.disableRemotePlayback = true;
		return video;
	}
	// Tells about the first picture on the screen, the end, and any trouble.
	function follow(video, on) {
		let started = false, over = false, place = -1, moved = Date.now(), looked = moved;
		const stop = () => { over = true; w.clearInterval(timer); };
		const say = (what) => { if (over) return; if (what !== 'playing') stop(); on(what); };
		const first = () => { if (started || over) return; started = true; say('playing'); };
		// A paused clip shows its first picture too: only one that moves is playing.
		const frame = () => { if (video.currentTime > 0) first(); else if (!over) video.requestVideoFrameCallback(frame); };
		if (typeof video.requestVideoFrameCallback === 'function') video.requestVideoFrameCallback(frame);
		// Without that callback, or when it stays silent: the clock of the clip.
		video.addEventListener('timeupdate', () => { if (video.currentTime > 0.2 && !video.ended) first(); });
		// A damaged clip can jump to its end without a single picture.
		video.addEventListener('ended', () => say(started ? 'ended' : 'failed'));
		video.addEventListener('error', () => say('failed'));
		const timer = w.setInterval(() => {
			// A phone that was away, or a busy engine, stops this timer too: that is no stall.
			const now = Date.now(), slept = now - looked >= time.stall / 2;
			looked = now;
			if (slept || doc.visibilityState === 'hidden' || video.currentTime !== place) { place = video.currentTime; moved = now; }
			else if (now - moved >= time.stall) say('failed');
		}, 250);
		return stop;
	}
	function drop(video, url) {
		if (video) { try { video.pause(); video.removeAttribute('src'); video.load(); video.remove(); } catch (_) { /* already gone */ } }
		if (url) w.URL.revokeObjectURL(url);
	}

	// ------------------------------------------------------------------ opening
	let early = null;       // {promise, abort}: fetched while the visitor reads the page
	let show = null;        // the opening that is on the screen
	let shown = 0;          // how far the bar is, 0 to 1
	let downloads = resumed;
	let most = 0;           // bytes the player has read of

	function fetchOpening(priority) {
		const control = new w.AbortController();
		const entry = {abort: () => control.abort(), promise: null};
		entry.promise = load(OPENING, control.signal, priority).catch(() => null);
		return entry;
	}
	function prefetch() {
		if (early || show || broken || !enabled || reduced() || savesData() || !playable() || seen() !== false) return;
		early = fetchOpening('low');
	}
	function part(tag, name, text) {
		const node = doc.createElement(tag);
		node.className = name;
		if (text) node.textContent = text;
		return node;
	}
	function build() {
		const layer = part('div', 'pk-cinema'); layer.id = 'pocket-cinema'; layer.dataset.phase = 'wait';
		const gold = part('div', 'pk-cinema-gold');
		const logo = part('div', 'pk-cinema-logo');
		const art = doc.querySelector('#pocket-welcome-title svg');
		if (art) logo.appendChild(art.cloneNode(true)); else logo.textContent = 'Pocket Kingdoms';
		const bar = part('div', 'pk-cinema-bar'), barFill = part('i', '');
		bar.appendChild(barFill);
		const status = part('p', 'pk-cinema-status'); status.setAttribute('role', 'status');
		const amount = part('p', 'pk-cinema-amount');
		const tip = part('p', 'pk-cinema-tip');
		gold.append(logo, bar, status, amount, tip);
		const turn = part('div', 'pk-cinema-turn');
		turn.append(part('strong', '', 'Turn your phone to play'), part('span', '', 'Pocket Kingdoms plays in landscape.'));
		const skip = part('span', 'pk-cinema-skip', 'Tap to skip');
		const line = part('div', 'pk-cinema-line'), lineFill = part('i', '');
		line.appendChild(lineFill);
		layer.append(gold, turn, skip, line);
		return {layer, gold, status, amount, tip, skip, fills: [barFill, lineFill]};
	}
	function paint() {
		if (!show) return;
		for (const fill of show.fills) fill.style.transform = 'scaleX(' + shown.toFixed(4) + ')';
	}
	function say(text, amount) {
		if (!show) return;
		if (show.status.textContent !== text) show.status.textContent = text;
		show.amount.textContent = amount || '';
	}
	function ambient(current) {
		// A clip with sound would ignore the ringer switch. The game leaves the
		// session alone, so it gets back exactly what it had.
		try {
			const session = w.navigator.audioSession;
			if (session && current.session === undefined) { current.session = session.type; session.type = 'ambient'; }
		} catch (_) { /* not this browser */ }
	}
	function release(current) {
		if (current.free) { const free = current.free; current.free = null; free(); }
	}
	function dropClip(current) {
		if (current.stop) current.stop();
		if (current.fetching && !current.url) current.fetching.abort();
		drop(current.video, current.url);
		current.video = null; current.url = null; current.playing = false;
		try { if (current.session !== undefined) w.navigator.audioSession.type = current.session; } catch (_) { /* as before */ }
		current.session = undefined;
	}
	function remove(current) {
		if (current.gone) return;
		current.gone = true;
		for (const timer of current.timers) w.clearTimeout(timer);
		w.clearInterval(current.tips);
		doc.removeEventListener('visibilitychange', current.visible);
		w.removeEventListener('keydown', current.key, true);
		dropClip(current);
		current.layer.remove();
		if (show === current) show = null;
		if (!current.watch) mark(current.broken ? 'broken' : null);
		release(current);
		if (current.onGone) current.onGone();
	}
	function leave(current) {
		if (current.leaving) return;
		current.leaving = true;
		current.layer.classList.add('pk-leave');
		// Whoever has just tapped here must not tap what lies underneath too.
		if (!current.tapped) current.layer.style.pointerEvents = 'none';
		current.timers.push(w.setTimeout(() => remove(current), time.fade));
	}
	function endPicture(current) {
		if (current.gone || current.leaving || current.layer.dataset.phase === 'gold') return;
		current.layer.dataset.phase = 'gold';
		let next = Math.floor(Math.random() * TIPS.length);
		const turnTip = () => { current.tip.textContent = TIPS[next++ % TIPS.length]; };
		turnTip();
		current.tips = w.setInterval(turnTip, time.tip);
		// The last frame is the same gold: keep it until the picture stands.
		if (current.stop) current.stop();
		if (current.video) current.video.pause();
		current.timers.push(w.setTimeout(() => dropClip(current), 350));
		release(current);
	}
	// The clip has ended or was skipped.
	function over(current) {
		if (current.gone || current.leaving) return;
		if (current.watch || current.ready) leave(current); else endPicture(current);
		release(current);
	}
	// A clip that cannot be shown leaves the page as it is without one.
	function fail(current) { current.broken = true; remove(current); }
	function start(current, clip) {
		current.url = w.URL.createObjectURL(clip);
		const video = current.video;
		video.src = current.url;
		current.stop = follow(video, (what) => {
			if (current.gone || current.leaving) return;
			if (what === 'failed') { fail(current); return; }
			if (what === 'ended') { over(current); return; }
			current.playing = true;
			current.layer.dataset.phase = 'clip';
			remember();
			current.timers.push(w.setTimeout(() => current.layer.classList.add('pk-hint'), time.hint));
		});
		const refused = (error) => {
			// AbortError: this page paused it itself, by a skip or because it was hidden.
			if (current.gone || current.leaving || !current.video || (error && error.name === 'AbortError')) return;
			if (error && error.name === 'NotSupportedError') { fail(current); return; }
			if (!video.muted) { video.muted = true; Promise.resolve(video.play()).catch(refused); return; }
			// The phone plays nothing by itself now, for example to save power.
			over(current);
		};
		try { Promise.resolve(video.play()).catch(refused); } catch (error) { refused(error); }
	}
	// gesture: called from a tap. saved: the game is on this device already.
	function open({gesture = false, saved = false, watch = false, onGone = null} = {}) {
		if (show || ((!enabled || broken) && !watch)) { broken = false; return false; }
		const known = seen();
		if (!watch && (known === null || !playable())) { resumed = false; return false; }
		if (watch && !playable()) return false;
		const first = watch || !known;
		const calm = !watch && (reduced() || resumed);
		const sound = first && gesture && !calm;
		const current = Object.assign(build(), {watch, first, onGone, timers: [], ready: false, playing: false});
		show = current;
		resumed = false;
		if (watch) { current.layer.dataset.watch = ''; current.skip.textContent = 'Tap to close'; }
		else { mark('1'); w.scrollTo(0, 0); }
		say(saved || downloads ? OPENING_GAME : SAVING);
		paint();

		let pressed = false;
		for (const name of ['pointerdown', 'pointerup', 'pointermove', 'pointercancel', 'mousedown', 'mouseup', 'mousemove', 'touchstart', 'touchmove', 'touchend', 'touchcancel', 'wheel', 'click', 'contextmenu']) {
			current.layer.addEventListener(name, (event) => event.stopPropagation(), {passive: true});
		}
		current.layer.addEventListener('pointerdown', () => { pressed = true; });
		current.layer.addEventListener('pointerup', (event) => {
			if (!pressed || (current.sound && current.sound.contains(event.target))) return;
			pressed = false;
			if (current.layer.dataset.phase === 'gold') return;
			current.tapped = true;
			over(current);
		});
		current.visible = () => {
			if (!current.video || !current.url) return;
			if (doc.visibilityState === 'hidden') current.video.pause();
			else if (current.layer.dataset.phase !== 'gold') Promise.resolve(current.video.play()).catch(() => over(current));
		};
		doc.addEventListener('visibilitychange', current.visible);
		// What lies underneath hears no key: the menu may be ready there already.
		current.key = (event) => {
			if ((current.leaving && !event.repeat) || event.metaKey || event.ctrlKey || event.altKey) return;
			event.stopImmediatePropagation();
			if (!['Escape', 'Enter', ' '].includes(event.key) || (current.sound && event.target === current.sound)) return;
			event.preventDefault();
			if (!event.repeat && current.layer.dataset.phase !== 'gold') over(current);
		};
		w.addEventListener('keydown', current.key, true);
		doc.body.appendChild(current.layer);
		if (calm) { endPicture(current); return true; }

		current.video = makeVideo(!sound);
		current.layer.prepend(current.video);
		if (sound) {
			ambient(current);
			current.video.load(); // Inside the tap: from now on this element may play with sound.
		} else if (first) {
			const button = part('button', 'pocket-button pk-cinema-sound', 'Sound');
			button.type = 'button';
			button.addEventListener('click', () => {
				if (!current.playing || !current.video) return;
				ambient(current);
				current.video.muted = false; current.video.removeAttribute('muted');
				current.video.currentTime = 0;
				Promise.resolve(current.video.play()).catch(() => { current.video.muted = true; current.video.play().catch(() => over(current)); });
				button.remove();
			});
			current.sound = button;
			current.layer.appendChild(button);
		}
		if (first) current.wait = new Promise((resolve) => { current.free = resolve; });
		current.fetching = early || fetchOpening(first ? 'high' : 'auto');
		early = null;
		const late = w.setTimeout(() => {
			if (current.gone || current.url || current.layer.dataset.phase !== 'wait') return;
			current.fetching.abort();
			over(current);
		}, watch ? time.watchPatience : time.patience);
		current.timers.push(late);
		current.fetching.promise.then((clip) => {
			if (current.gone || current.leaving || current.layer.dataset.phase !== 'wait') return;
			w.clearTimeout(late);
			if (clip) start(current, clip); else over(current);
		});
		return true;
	}
	const opening = {
		prefetch, open,
		watch: () => open({gesture: true, watch: true}),
		// The first opening is seen to its end, even when the download is quicker.
		whenFree: () => (show && !show.watch && show.wait && show.free ? show.wait : null),
		download(loaded, total) {
			if (!(total > 0)) return;
			downloads = true;
			// The worker counts its small first part once more with the whole.
			most = loaded = Math.max(most, loaded);
			shown = Math.max(shown, 0.9 * Math.min(1, loaded / total));
			const mb = (bytes) => Math.round(bytes / 1e6);
			say(SAVING, mb(loaded) + ' of ' + mb(total) + ' MB');
			paint();
		},
		engine(current, total) {
			const from = downloads ? 0.9 : 0;
			if (total > 0) shown = Math.max(shown, from + (1 - from) * 0.97 * Math.min(1, current / total));
			say(OPENING_GAME);
			paint();
		},
		gameReady() {
			const current = show;
			if (!current || current.watch) return;
			current.ready = true; shown = 1; paint();
			if (!(current.first && current.free)) leave(current);
		},
		abort() { if (show) remove(show); }
	};

	// -------------------------------------------------------------- after a match
	const clips = new Map(); // name -> Blob, at most the two of this match
	const coming = new Set(); // being fetched: a pause and its end ask again
	let wanted = [], fetchTimer = null, matchClip = null;
	const matchAllowed = () => enabled && !reduced() && playable();
	async function fetchWanted() {
		for (const name of wanted.slice()) {
			if (clips.has(name) || coming.has(name) || !wanted.includes(name)) continue;
			coming.add(name);
			try { const clip = await load(name, undefined, 'low'); if (wanted.includes(name)) clips.set(name, clip); }
			catch (_) { /* the match ends without a clip */ }
			coming.delete(name);
		}
	}
	function dropMatch(current) {
		if (matchClip === current) matchClip = null;
		current.stop();
		doc.removeEventListener('visibilitychange', current.hidden);
		drop(current.video, current.url);
		current.box.remove();
	}
	const match = {
		// Called when play has begun. Nothing is fetched twice, nothing at once.
		prepareMatch(...names) {
			if (!matchAllowed()) return;
			wanted = names;
			for (const name of [...clips.keys()]) if (!names.includes(name)) clips.delete(name);
			if (fetchTimer === null && names.some((name) => !clips.has(name))) {
				fetchTimer = w.setTimeout(() => { fetchTimer = null; fetchWanted(); }, time.matchDelay);
			}
		},
		matchReady: (name) => matchAllowed() && clips.has(name),
		// tell(what): 'playing' with the first picture, then 'ended' or 'failed'.
		playMatch(name, tell) {
			if (!match.matchReady(name) || doc.visibilityState === 'hidden') return false;
			if (matchClip) dropMatch(matchClip);
			const box = part('div', 'pk-match-cinema');
			const video = makeVideo(true), url = w.URL.createObjectURL(clips.get(name));
			// Fingers go through to the game, which knows a tap from a fight.
			box.appendChild(video);
			const current = {box, video, url, stop: null, hidden: null};
			const report = (what) => { try { tell(what); } catch (_) { /* the match is gone */ } };
			current.stop = follow(video, (what) => {
				if (matchClip !== current) return;
				if (what === 'playing') box.classList.add('pk-on');
				report(what);
			});
			current.hidden = () => { if (doc.visibilityState === 'hidden' && matchClip === current) { current.stop(); report('failed'); } };
			doc.addEventListener('visibilitychange', current.hidden);
			matchClip = current;
			doc.getElementById('pocket-game').after(box);
			video.src = url;
			Promise.resolve(video.play()).catch(() => { if (matchClip === current) { current.stop(); report('failed'); } });
			return true;
		},
		// The game shows the same picture by now: give it two frames to draw it.
		endMatch() {
			const current = matchClip;
			if (!current || current.ending) return;
			current.ending = true;
			current.stop();
			let done = false;
			const go = () => {
				if (done) return;
				done = true;
				current.box.classList.remove('pk-on');
				w.setTimeout(() => dropMatch(current), 260);
			};
			w.requestAnimationFrame(() => w.requestAnimationFrame(() => w.requestAnimationFrame(go)));
			w.setTimeout(go, 500);
		}
	};
	return Object.freeze(Object.assign({TIPS}, opening, match));
});
