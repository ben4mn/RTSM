/* A release is cached only after every response matches its packaged hash. */
'use strict';
const POCKET_SW_RELEASE = /*POCKET_SW_RELEASE*/null;

function createPocketWorker(env, release, options = {}) {
	// Reject an incomplete or path-escaping manifest before opening any cache.
	const required = ['index.html', 'index.js', 'index.wasm', 'index.pck', 'index.offline.html', 'pocket_updates.js', 'pocket_cinema.js', 'pocket_launch.js', 'pocket_launch.css', 'playtest_diagnostics.js'];
	const validName = (name) => /^[a-zA-Z0-9][a-zA-Z0-9._-]*$/.test(name) && !name.includes('..');
	if (!release || !/^[a-zA-Z0-9_-]{1,128}$/.test(release.id || '') || !/^[a-f0-9]{12}$/.test(release.revision || '')
		|| !/^[a-f0-9]{64}$/.test(release.sourceTreeSha256 || '') || !release.files || Array.isArray(release.files)
		|| !Array.isArray(release.shell) || !required.every((name) => Object.hasOwn(release.files, name))
		|| !Object.entries(release.files).every(([name, digest]) => validName(name) && /^[a-f0-9]{64}$/.test(digest))
		|| ['version.json', 'index.service.worker.js'].some((name) => Object.hasOwn(release.files, name))
		|| release.shell.length !== new Set(release.shell).size
		|| release.shell.some((name) => !Object.hasOwn(release.files, name) || ['index.js', 'index.wasm', 'index.pck'].includes(name))
		|| Object.keys(release.files).some((name) => !['index.js', 'index.wasm', 'index.pck'].includes(name) && !release.shell.includes(name))
		|| (release.media !== undefined && (!release.media || typeof release.media !== 'object' || Array.isArray(release.media)
			|| !Object.entries(release.media).every(([name, digest]) => validName(name) && /^[a-f0-9]{64}$/.test(digest) && !Object.hasOwn(release.files, name) && name !== 'version.json')))) {
		throw new Error('invalid_release_manifest');
	}
	release = JSON.parse(JSON.stringify(release));
	// The clips: fetched one by one when a page asks, kept from then on. They are
	// never part of an update's completeness or of 'ready offline'.
	const media = release.media || {};
	const sizes = release.sizes || {};
	const digestOf = (name) => Object.hasOwn(release.files, name) ? release.files[name] : media[name];
	const OPENING = 'cinema_opening.mp4';
	const PREFIX = 'pocket-release-';
	const HASH_HEADER = 'X-Pocket-Content-SHA256';
	const cacheName = PREFIX + release.id;
	const base = new URL('./', env.registration.scope);
	const completeKey = new URL('__pocket_complete__', base).href;
	const bindingsKey = new URL('__pocket_bindings__', base).href;
	const clientCacheName = 'pocket-client-bindings-v1';
	const timeout = options.handshakeTimeout || 2500;
	let staging = null;
	let applying = null;
	let bindings = null;
	let audited = false;
	const replies = new Map();
	let transfer = {downloadedBytes: 0, reusedBytes: 0, downloadedFiles: [], reusedFiles: []};
	const manifestBinding = JSON.stringify([release.id, release.revision, release.sourceTreeSha256, Object.entries(release.files).sort(), Object.entries(media).sort()]);
	const absolute = (name) => new URL(name, base).href;
	const windows = async () => (await env.clients.matchAll({type: 'window', includeUncontrolled: true}))
		.filter((client) => client.url.startsWith(base.href));
	const tell = (client, data) => client.postMessage(Object.assign({pocket: 1, release: release.id}, data));
	const broadcast = async (data) => { for (const client of await windows()) tell(client, data); };
	const hash = async (bytes) => Array.from(new Uint8Array(await env.crypto.subtle.digest('SHA-256', bytes)))
		.map((byte) => byte.toString(16).padStart(2, '0')).join('');
	let identityCheck = null;
	function validateIdentity() {
		if (!identityCheck) identityCheck = (async () => {
			const files = Object.fromEntries(Object.entries(release.files).sort());
			const fingerprint = await hash(new TextEncoder().encode(JSON.stringify(files)));
			if (release.id !== release.revision + '-' + fingerprint.slice(0, 20)) throw new Error('invalid_release_identity');
		})();
		return identityCheck;
	}
	function isolate(response) {
		const headers = new Headers(response.headers);
		headers.set('Cross-Origin-Opener-Policy', 'same-origin');
		headers.set('Cross-Origin-Embedder-Policy', 'require-corp');
		return new Response(response.body, {status: response.status, statusText: response.statusText, headers});
	}
	async function verify(response, name) {
		if (!response || !response.ok || response.type === 'opaque') return null;
		const bytes = await response.clone().arrayBuffer();
		if (await hash(bytes) !== digestOf(name)) return null;
		const headers = new Headers(response.headers);
		headers.set(HASH_HEADER, digestOf(name));
		return {response: isolate(new Response(response.body, {status: response.status, statusText: response.statusText, headers})), size: bytes.byteLength};
	}
	let progress = null;
	const newProgress = () => ({loaded: 0, total: Object.keys(release.files).reduce((sum, name) => sum + (sizes[name] || 0), 0), told: 0});
	function advance(bytes) {
		if (!progress) return;
		progress.loaded += bytes;
		const now = Date.now();
		if (now - progress.told < 250) return;
		progress.told = now;
		broadcast({type: 'PROGRESS', loaded: Math.min(progress.loaded, progress.total), total: progress.total}).catch(() => { /* a closing page */ });
	}
	// Reads a file of the game piece by piece, so that a page can show how far it is.
	async function readBytes(response, name) {
		const size = Object.hasOwn(release.files, name) ? sizes[name] : 0;
		if (!progress || !size || !response.body || typeof response.body.getReader !== 'function') return response.arrayBuffer();
		const reader = response.body.getReader(), bytes = new Uint8Array(size);
		let at = 0;
		for (;;) {
			const {done, value} = await reader.read();
			if (done) break;
			if (at + value.byteLength > size) { reader.cancel().catch(() => {}); throw new Error('release_changed'); }
			bytes.set(value, at); at += value.byteLength;
			advance(value.byteLength);
		}
		if (at !== size) throw new Error('release_changed');
		return bytes.buffer;
	}
	async function verifiedFetch(name) {
		const response = await env.fetch(absolute(name), {cache: 'no-store', credentials: 'same-origin', redirect: 'error'});
		if (!response.ok || response.type === 'opaque') throw new Error('download_failed');
		const bytes = await readBytes(response, name);
		if (await hash(bytes) !== digestOf(name)) throw new Error('release_changed');
		if (Object.hasOwn(release.files, name)) {
			transfer.downloadedBytes += bytes.byteLength;
			transfer.downloadedFiles.push(name);
		}
		const headers = new Headers(response.headers);
		headers.set(HASH_HEADER, digestOf(name));
		return isolate(new Response(bytes, {status: response.status, statusText: response.statusText, headers}));
	}
	async function cacheFiles(names) {
		const cache = await env.caches.open(cacheName);
		const predecessors = (await env.caches.keys()).filter((name) => name.startsWith(PREFIX) && name !== cacheName).reverse();
		const sources = [cache, ...await Promise.all(predecessors.map((name) => env.caches.open(name)))];
		// A bounded queue avoids fetching several engine packs at once on a phone.
		let next = 0;
		const results = await Promise.allSettled(Array.from({length: Math.min(2, names.length)}, async () => {
			while (next < names.length) {
				const name = names[next++];
				let reused = null;
				for (const source of sources) {
					const candidate = await source.match(absolute(name));
					if (!candidate) continue;
					const knownHash = candidate.headers.get(HASH_HEADER);
					if (knownHash && knownHash !== release.files[name]) continue;
					// Hash actual bytes, including legacy caches without our header.
					// A marker/header alone never authorizes cross-release reuse.
					reused = await verify(candidate, name);
					if (reused) break;
				}
				if (reused) {
					await cache.put(absolute(name), reused.response);
					transfer.reusedBytes += reused.size;
					transfer.reusedFiles.push(name);
					advance(reused.size);
				} else await cache.put(absolute(name), await verifiedFetch(name));
			}
		}));
		// Join both queues before reporting a failure, so a retry cannot race an
		// unfinished writer from the failed attempt.
		const failure = results.find((result) => result.status === 'rejected');
		if (failure) throw failure.reason;
		return cache;
	}
	async function ready() {
		await validateIdentity();
		const cache = await env.caches.open(cacheName);
		const marker = await cache.match(completeKey);
		if (!marker) return false;
		try {
			const completed = await marker.json();
			if (completed.manifestBinding !== manifestBinding) return false;
			if (!transfer.downloadedFiles.length && !transfer.reusedFiles.length && completed.transfer) transfer = completed.transfer;
		}
		catch (_) { return false; }
		// Cache eviction must not turn a previous completion marker into a promise.
		for (const [name, digest] of Object.entries(release.files)) {
			const response = await cache.match(absolute(name));
			if (!response || response.headers.get(HASH_HEADER) !== digest) { audited = false; return false; }
			// Audit bytes once after a worker restart. Later status polls check
			// presence and verified metadata without rereading the large engine pack.
			if (!audited && !await verify(response, name)) return false;
		}
		audited = true;
		return true;
	}
	async function stage() {
		if (staging) return staging;
		staging = (async () => {
			await validateIdentity();
			audited = false;
			transfer = {downloadedBytes: 0, reusedBytes: 0, downloadedFiles: [], reusedFiles: []};
			await (await env.caches.open(cacheName)).delete(completeKey);
			await broadcast({type: 'STATUS', state: 'downloading'});
			progress = newProgress();
			const cache = await cacheFiles(Object.keys(release.files));
			await cache.put(completeKey, new Response(JSON.stringify({release: release.id, manifestBinding, transfer})));
			audited = true;
			await broadcast({type: 'STATUS', state: 'ready', offlineReady: true, transfer});
			return true;
		})().catch(async (error) => {
			await broadcast({type: 'STATUS', state: 'error', message: error.message});
			return false;
		}).finally(() => { staging = null; progress = null; });
		return staging;
	}
	// A clip of this release: from its cache, else the same bytes from an earlier
	// release, else from the server. Whatever fails here only costs the clip.
	async function mediaResponse(name) {
		const cache = await env.caches.open(cacheName);
		const own = await cache.match(absolute(name));
		if (own && own.headers.get(HASH_HEADER) === media[name]) return isolate(own);
		let found = null;
		for (const other of (await env.caches.keys()).filter((key) => key.startsWith(PREFIX) && key !== cacheName).reverse()) {
			const candidate = await (await env.caches.open(other)).match(absolute(name));
			const verified = candidate && candidate.headers.get(HASH_HEADER) === media[name] && await verify(candidate, name);
			if (verified) { found = verified.response; break; }
		}
		if (!found) {
			try { found = await verifiedFetch(name); }
			catch (_) { return new Response('This clip is not available right now.', {status: 503}); }
		}
		try { await cache.put(absolute(name), found.clone()); } catch (_) { /* storage is full: play it once */ }
		return found;
	}
	// An installed phone meets an update while its menu is open. The opening comes
	// along then, so that the new release can show it at once. It holds the update
	// up for some seconds at most and never makes it fail.
	async function bringOpening() {
		const saver = env.navigator && env.navigator.connection && env.navigator.connection.saveData;
		if (saver || !Object.hasOwn(media, OPENING)) return;
		let timer = null;
		await Promise.race([mediaResponse(OPENING).catch(() => null),
			new Promise((resolve) => { timer = env.setTimeout(resolve, options.openingPatience || 8000); })]);
		env.clearTimeout(timer);
	}
	// The very first page is not served by a worker yet. It hands over the clip it
	// has fetched, so that the next start does not fetch it again.
	async function keepMedia(name, bytes) {
		if (typeof name !== 'string' || !Object.hasOwn(media, name) || !(bytes instanceof ArrayBuffer)) return false;
		const verified = await verify(new Response(bytes, {headers: {'Content-Type': 'video/mp4'}}), name);
		if (!verified) return false;
		try { await (await env.caches.open(cacheName)).put(absolute(name), verified.response); return true; }
		catch (_) { return false; }
	}
	async function loadBindings() {
		if (bindings) return bindings;
		const cache = await env.caches.open(cacheName);
		const response = await cache.match(bindingsKey);
		bindings = response ? await response.json() : {};
		return bindings;
	}
	async function saveBindings(value) {
		bindings = value;
		await (await env.caches.open(cacheName)).put(bindingsKey, new Response(JSON.stringify(value)));
	}
	async function bindClient(id, cache) {
		if (!id) return;
		// Independent keys avoid lost updates between an old worker completing a
		// navigation and its successor activating at the same time.
		await (await env.caches.open(clientCacheName)).put(absolute('__pocket_client__/' + encodeURIComponent(id)), new Response(JSON.stringify({cache})));
	}
	async function clientBinding(id) {
		if (!id) return null;
		const response = await (await env.caches.open(clientCacheName)).match(absolute('__pocket_client__/' + encodeURIComponent(id)));
		if (!response) return null;
		const value = await response.json();
		return typeof value.cache === 'string' && value.cache.startsWith(PREFIX) ? value.cache : null;
	}
	function question(client, type, nonce) {
		return new Promise((resolve) => {
			const key = nonce + ':' + type + ':' + client.id;
			const timer = env.setTimeout(() => { replies.delete(key); resolve(null); }, timeout);
			replies.set(key, (answer) => { env.clearTimeout(timer); replies.delete(key); resolve(answer); });
			tell(client, {type, nonce});
		});
	}
	async function unchangedClients(original) {
		const current = (await windows()).map((client) => client.id).sort();
		return JSON.stringify(current) === JSON.stringify(original.map((client) => client.id).sort());
	}
	async function apply() {
		if (applying) return applying;
		applying = (async () => {
			if (!await ready()) return false;
			const clients = await windows();
			if (!clients.length) return false; // Natural lifecycle handles next launch.
			const nonce = release.id + ':' + env.crypto.randomUUID();
			let committed = false;
			try {
				const prepared = await Promise.all(clients.map((client) => question(client, 'PREPARE', nonce)));
				if (prepared.some((answer) => !answer || !answer.safe) || !await unchangedClients(clients)) return false;
				const confirmed = await Promise.all(clients.map((client) => question(client, 'COMMIT', nonce)));
				if (confirmed.some((answer) => !answer || !answer.safe) || !await unchangedClients(clients)) return false;
				const knownCaches = new Set(await env.caches.keys());
				const saved = await loadBindings();
				for (let i = 0; i < clients.length; i++) {
					const oldCache = prepared[i].cache;
					// Late requests from a page still running its old engine stay coherent,
					// even if its already-queued Start input arrives after the handshake.
					if (typeof oldCache === 'string' && oldCache.startsWith(PREFIX) && knownCaches.has(oldCache)) {
						saved[clients[i].id] = oldCache;
						await bindClient(clients[i].id, oldCache);
					}
				}
				await saveBindings(saved);
				await broadcast({type: 'STATUS', state: 'applying'});
				if (!await unchangedClients(clients)) return false;
				await env.skipWaiting();
				committed = true;
				return true;
			} finally {
				if (!committed) await broadcast({type: 'ABORT', nonce, state: 'deferred'});
			}
		})().finally(() => { applying = null; });
		return applying;
	}
	async function message(event) {
		const data = event.data;
		if (!data || data.pocket !== 1 || !event.source || !event.source.id) return;
		const client = await env.clients.get(event.source.id);
		if (!client || !client.url.startsWith(base.href)) return;
		if (data.type === 'ANSWER') {
			const resolve = replies.get(data.nonce + ':' + data.phase + ':' + client.id);
			if (resolve) resolve({safe: data.safe === true, cache: data.cache});
			return;
		}
		const respond = (extra) => {
			const payload = Object.assign({pocket: 1, release: release.id, cache: cacheName, revision: release.revision, sourceTreeSha256: release.sourceTreeSha256}, extra);
			if (event.ports && event.ports[0]) event.ports[0].postMessage(payload);
			else tell(client, payload);
		};
		if (data.type === 'STATUS') respond({ready: await ready(), transfer});
		else if (data.type === 'STAGE') respond({ready: await stage(), transfer});
		else if (data.type === 'APPLY') respond({applied: await apply()});
		else if (data.type === 'KEEP') respond({kept: await keepMedia(data.name, data.bytes)});
		else if (data.type === 'UNSAFE') {
			// This also rejects an answer that is still pending in either phase.
			for (const [key, resolve] of replies) if (key.endsWith(':' + client.id)) resolve({safe: false});
		}
		// Deliberately ignore Godot's old 'claim', 'clear' and 'update' commands.
	}
	async function fetchResponse(event) {
		const url = new URL(event.request.url);
		if (!url.href.startsWith(base.href) || event.request.method !== 'GET') return env.fetch(event.request);
		let name;
		try { name = decodeURIComponent(url.pathname.slice(base.pathname.length)) || 'index.html'; }
		catch (_) { return new Response('Invalid URL', {status: 400}); }
		// Diagnostics must compare loaded metadata with the real server, not cache.
		if (name === 'version.json' || name.startsWith('api/')) return env.fetch(event.request, {cache: 'no-store'});
		const navigation = event.request.mode === 'navigate';
		const old = !navigation && (await clientBinding(event.clientId) || (await loadBindings())[event.clientId]);
		// A window can appear after the final cohort check while skipWaiting is
		// pending. Never guess its release. Modern predecessor workers record the
		// navigation below; an unacknowledged legacy page fails closed instead of
		// receiving a different engine. Its normal reload establishes a binding.
		if (!navigation && event.clientId && !old) return new Response('Reload from the menu to finish updating this window.', {status: 503});
		if (Object.hasOwn(media, name) && (!old || old === cacheName)) return mediaResponse(name);
		const cache = await env.caches.open(old || cacheName);
		const cached = await cache.match(absolute(name));
		const forClient = async (response) => {
			if (navigation) await bindClient(event.resultingClientId || event.clientId, cacheName);
			return response;
		};
		if (cached) return forClient(isolate(cached));
		if (old && old !== cacheName) return new Response('The previous release is no longer cached. Reload from the menu.', {status: 503});
		if (!Object.prototype.hasOwnProperty.call(release.files, name)) return env.fetch(event.request);
		try {
			const response = await verifiedFetch(name);
			await cache.put(absolute(name), response.clone());
			return forClient(response);
		} catch (_) {
			if (event.request.mode === 'navigate') {
				const offline = await cache.match(absolute('index.offline.html'));
				if (offline) return forClient(isolate(offline));
			}
			return new Response('This release is not completely available. Retry when online.', {status: 503});
		}
	}
	async function activate() {
		// No clients.claim(): unknown/legacy windows must never be forcibly adopted.
		// Keep predecessor caches for old client bindings; quota failures leave the
		// current complete release usable rather than deleting it to stage an update.
		await loadBindings();
		await broadcast({type: 'ACTIVATED', ready: await ready()});
	}
	async function install() {
		await validateIdentity();
		// A waiting worker can activate naturally once the last old window closes.
		// It therefore must already be complete before replacing an existing app,
		// even if the next launch is offline. First visits download only the shell.
		if (env.registration.active) {
			if (!await stage()) throw new Error('Update payload could not be verified');
			await bringOpening();
		} else {
			// Somebody may have tapped Play already: tell that it moves.
			progress = newProgress();
			try { await cacheFiles(release.shell); } finally { progress = null; }
		}
	}
	function installListeners() {
		env.addEventListener('install', (event) => event.waitUntil(install()));
		env.addEventListener('activate', (event) => event.waitUntil(activate()));
		env.addEventListener('message', (event) => event.waitUntil(message(event)));
		env.addEventListener('fetch', (event) => event.respondWith(fetchResponse(event)));
	}
	return {installListeners, install, stage, ready, apply, message, fetchResponse, activate, cacheName, getTransfer: () => JSON.parse(JSON.stringify(transfer))};
}

if (typeof module === 'object' && module.exports) module.exports = {createPocketWorker};
else createPocketWorker(self, POCKET_SW_RELEASE).installListeners();
