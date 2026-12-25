'use strict';
/* Paints assets/buildings/age_dressing.png, the one texture behind
   scripts/buildings/age_dressing.gd. Emblems and the horse-tail are taken from
   the painted building sheets, the rest is drawn here in the same manner: warm
   dark outline, soft shading, a little grain. Run it with render.cjs. */
const PX = 3; // Atlas pixels per world unit.
const INK = '#2b211c';
const CLOTH = {
  blue: { lit: '#4f86cf', mid: '#3a6bb4', dark: '#244a86', ink: '#182a4a' },
  green: { lit: '#6fb089', mid: '#4d8d68', dark: '#326347', ink: '#17352a' },
  red: { lit: '#e2584f', mid: '#c4353a', dark: '#8c2029', ink: '#451218' },
};
/* Their men wear green. */
const MONGOL = { blue: 'green', red: 'red' };
const GOLD = { lit: '#ffe08a', mid: '#e0a935', dark: '#9a6518' };
const WOOD = { lit: '#b98a55', mid: '#8f6238', dark: '#5c3b20' };

let seed = 7;
const rnd = (a = 0, b = 1) => { seed = (seed * 1664525 + 1013904223) >>> 0; return a + (b - a) * (seed / 4294967296); };
const sheets = {};
async function sheet(name) {
  if (!sheets[name]) { const i = new Image(); i.src = '../../assets/kingdoms/' + name + '_buildings.png'; await i.decode(); sheets[name] = i; }
  return sheets[name];
}

function canvas(w, h) { const c = document.createElement('canvas'); c.width = Math.ceil(w * PX); c.height = Math.ceil(h * PX); const g = c.getContext('2d'); g.scale(PX, PX); g.lineJoin = 'round'; g.lineCap = 'round'; return [c, g]; }
function path(g, pts, close = true) { g.beginPath(); pts.forEach((p, i) => (p.length === 2 ? (i ? g.lineTo(...p) : g.moveTo(...p)) : p.length === 4 ? g.quadraticCurveTo(...p) : g.bezierCurveTo(...p))); if (close) g.closePath(); }
function lin(g, x0, y0, x1, y1, stops) { const l = g.createLinearGradient(x0, y0, x1, y1); stops.forEach((s, i) => l.addColorStop(s[0], s[1])); return l; }
function shape(g, pts, fill, ink = INK, width = 1.1) { path(g, pts); g.fillStyle = fill; g.fill(); if (ink) { g.strokeStyle = ink; g.lineWidth = width; g.stroke(); } }
function ball(g, x, y, r, c, ink = INK) { const l = g.createRadialGradient(x - r * .35, y - r * .4, r * .1, x, y, r); l.addColorStop(0, c.lit); l.addColorStop(.55, c.mid); l.addColorStop(1, c.dark); g.beginPath(); g.arc(x, y, r, 0, 7); g.fillStyle = l; g.fill(); g.strokeStyle = ink; g.lineWidth = 1; g.stroke(); }
/* Paper grain and broad blotches on what is already painted. */
function grain(c, amount = 9, blotch = 8) {
  const g = c.getContext('2d'), d = g.getImageData(0, 0, c.width, c.height), p = d.data, w = c.width, h = c.height, s = 14;
  const gw = Math.ceil(w / s) + 2, f = Array.from({ length: gw * (Math.ceil(h / s) + 2) }, () => rnd(-1, 1));
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const i = (y * w + x) * 4; if (!p[i + 3]) continue;
    const u = x / s, v = y / s, a = Math.floor(u), b = Math.floor(v), fu = u - a, fv = v - b, k = b * gw + a;
    const n = (f[k] * (1 - fu) + f[k + 1] * fu) * (1 - fv) + (f[k + gw] * (1 - fu) + f[k + gw + 1] * fu) * fv;
    const q = n * blotch + rnd(-amount, amount); p[i] += q; p[i + 1] += q; p[i + 2] += q;
  }
  g.putImageData(d, 0, 0);
}
/* Cut an emblem out of a sheet by colour. keep(r,g,b) -> 0..1 */
async function cut(name, x, y, w, h, keep) {
  const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d');
  g.drawImage(await sheet(name), x, y, w, h, 0, 0, w, h);
  const d = g.getImageData(0, 0, w, h), p = d.data;
  for (let i = 0; i < p.length; i += 4) p[i + 3] *= keep(p[i], p[i + 1], p[i + 2], (i / 4) % w, Math.floor(i / 4 / w));
  g.putImageData(d, 0, 0); return c;
}

const pieces = {}; // name -> {c: canvas, foot: [x, y] in world units}
const TILE = 32;   // World units one tile spans in a flat, top-down ground picture.

/* ---------- Ground, painted flat and laid down by the game ---------- */
function floorBase(base) { const [c, g] = canvas(TILE * 2, TILE * 2); g.fillStyle = base; g.fillRect(0, 0, 99, 99); return [c, g]; }
/* Draws a stone and its copies across the seam, so the picture tiles. */
function wrap(draw) { for (const dx of [0, -64, 64]) for (const dy of [0, -64, 64]) draw(dx, dy); }
function stone(g, x, y, w, h, r, tint, ink) {
  wrap((dx, dy) => {
    if (x + dx > 66 || y + dy > 66 || x + dx + w < -2 || y + dy + h < -2) return;
    g.beginPath(); g.roundRect(x + dx, y + dy, w, h, r); g.fillStyle = tint; g.fill();
    g.save(); g.clip(); g.strokeStyle = 'rgba(255,250,232,.55)'; g.lineWidth = 1.6; g.beginPath(); g.roundRect(x + dx + .8, y + dy + .8, w + 3, h + 3, r); g.stroke();
    g.strokeStyle = 'rgba(70,52,38,.28)'; g.beginPath(); g.roundRect(x + dx - 3.2, y + dy - 3.2, w + 3, h + 3, r); g.stroke(); g.restore();
    g.strokeStyle = ink; g.lineWidth = .7; g.beginPath(); g.roundRect(x + dx, y + dy, w, h, r); g.stroke();
  });
}
function shadeOf(rgb, k) { return `rgb(${rgb.map(v => Math.max(0, Math.min(255, Math.round(v + k)))).join(',')})`; }
function floors() {
  { // French: pale flagstones in courses.
    const [c, g] = floorBase('#b9a684'); seed = 11;
    for (let row = 0; row < 6; row++) { let x = rnd(-6, 0), y = row * 64 / 6; const first = x; const ws = [15, 11, 17, 21]; ws.sort(() => rnd(-1, 1)); for (const w of ws) { stone(g, x + .7, y + .7, w - 1.2, 64 / 6 - 1.3, 1.8, shadeOf([228, 214, 184], rnd(-16, 9)), 'rgba(96,76,54,.75)'); x += w; } }
    grain(c, 5, 6); pieces.floor_french = { c };
  }
  { // English: rounded grey cobbles.
    const [c, g] = floorBase('#7d7766'); seed = 5;
    for (let row = 0; row < 8; row++) { const n = 8; for (let i = 0; i < n; i++) { const w = 64 / n; stone(g, i * w + (row % 2) * w / 2 + rnd(.2, .7), row * 8 + rnd(.2, .7), w - rnd(.8, 1.5), 8 - rnd(.8, 1.5), 3.1, shadeOf([176, 172, 160], rnd(-22, 16)), 'rgba(60,56,48,.75)'); } }
    grain(c, 5, 6); pieces.floor_english = { c };
  }
  { // Mongols: plain woven felt, red-brown so it stands out from sand.
    const [c, g] = floorBase('#bf7f55'); seed = 3;
    g.strokeStyle = 'rgba(96,48,26,.32)'; g.lineWidth = .5; for (let i = 0; i < 64; i += 2) { g.beginPath(); g.moveTo(0, i); g.lineTo(64, i); g.stroke(); }
    grain(c, 7, 7); pieces.floor_mongols = { c };
  }
}
/* A border strip, one tile long; its outer edge is at the top. */
const RIM = 9;
function rims() {
  const make = (name, paint) => {
    const [c, g] = canvas(TILE, RIM); paint(g); grain(c, 5, 5); pieces['rim_' + name] = { c };
    // The corner where two strips meet, cut at 45 degrees.
    const [k, q] = canvas(RIM, RIM); q.drawImage(c, 0, 0, TILE, RIM); q.save(); path(q, [[0, 0], [RIM, RIM], [0, RIM]]); q.clip(); q.transform(0, 1, 1, 0, 0, 0); q.drawImage(c, 0, 0, TILE, RIM); q.restore();
    q.strokeStyle = INK; q.globalAlpha = .55; q.lineWidth = .7; q.beginPath(); q.moveTo(0, 0); q.lineTo(RIM, RIM); q.stroke(); pieces['corner_' + name] = { c: k };
  };
  const edge = (g, ink) => { g.clearRect(0, 0, TILE, .5); g.fillStyle = ink; g.fillRect(0, .5, TILE, 1.3); g.globalAlpha = .7; g.fillRect(0, RIM - .8, TILE, .8); g.globalAlpha = 1; };
  const kerb = (rgb, n) => g => { g.fillStyle = shadeOf(rgb, -70); g.fillRect(0, 0, TILE, RIM); for (let i = 0; i < n; i++) { const w = TILE / n; g.fillStyle = shadeOf(rgb, rnd(-10, 8)); g.beginPath(); g.roundRect(i * w + .35, .8, w - .7, RIM - 1.4, 1); g.fill(); g.fillStyle = 'rgba(255,252,238,.5)'; g.fillRect(i * w + 1, 1.5, w - 2, 1); } edge(g, INK); };
  make('french_2', kerb([240, 230, 206], 2)); make('english_2', kerb([198, 195, 184], 4));
  const inlay = (cloth) => g => { g.fillStyle = lin(g, 0, 0, 0, RIM, [[0, cloth.lit], [1, cloth.mid]]); g.fillRect(0, 0, TILE, RIM); g.fillStyle = GOLD.mid; g.fillRect(0, 1.2, TILE, 1.5); g.fillStyle = GOLD.lit; g.fillRect(0, 1.3, TILE, .6); g.fillStyle = GOLD.mid; g.fillRect(0, RIM - 1.7, TILE, 1.1); edge(g, INK); };
  const teeth = (cloth, ground) => g => { g.fillStyle = cloth.mid; g.fillRect(0, 0, TILE, RIM); for (let i = 0; i < 4; i++) { const x = i * 8; shape(g, [[x, RIM - .6], [x + 4, 2], [x + 8, RIM - .6]], ground, null); } g.fillStyle = cloth.dark; g.fillRect(0, 1, TILE, .8); edge(g, INK); };
  make('mongols_2', teeth({ mid: '#a4552c', dark: '#74371a' }, '#edddb5'));
  for (const o of ['blue', 'red']) { make('french_3_' + o, inlay(CLOTH[o])); make('english_3_' + o, inlay(CLOTH[o])); make('mongols_3_' + MONGOL[o], teeth(CLOTH[MONGOL[o]], GOLD.mid)); }
}
/* The step seen from the front, one tile long. */
const STEP = 5;
function steps() {
  const make = (name, rgb, n) => { const [c, g] = canvas(TILE, STEP); g.fillStyle = shadeOf(rgb, -60); g.fillRect(0, 0, TILE, STEP); for (let i = 0; i < n; i++) { const w = TILE / n; g.fillStyle = lin(g, 0, 0, 0, STEP, [[0, shadeOf(rgb, rnd(-6, 8))], [1, shadeOf(rgb, -34)]]); g.fillRect(i * w + .4, 0, w - .8, STEP - 1); } g.fillStyle = INK; g.fillRect(0, STEP - 1.7, TILE, 1.2); g.clearRect(0, STEP - .5, TILE, 1); grain(c, 5, 5); pieces['step_' + name] = { c }; };
  make('french', [196, 180, 148], 2); make('english', [146, 142, 130], 4);
  { // Felt has a fringe instead of a step.
    const [c, g] = canvas(TILE, STEP); g.fillStyle = '#d9c391'; g.fillRect(0, 0, TILE, 3.4); g.fillStyle = 'rgba(92,60,30,.75)'; for (let i = 0; i < 16; i++) g.fillRect(i * 2, .8, .6, 2.6); g.fillStyle = INK; g.fillRect(0, 3.2, TILE, 1);
    pieces.step_mongols = { c }; }
}

/* ---------- What stands up ---------- */
function pole(g, x, top, foot, w = 2.4, c = WOOD) { shape(g, [[x - w / 2, top], [x + w / 2, top], [x + w / 2, foot], [x - w / 2, foot]], lin(g, x - w / 2, 0, x + w / 2, 0, [[0, c.lit], [.5, c.mid], [1, c.dark]])); }
function shadow(g, x, y, rx) { const s = g.createRadialGradient(0, 0, 0, 0, 0, 1); s.addColorStop(0, 'rgba(40,30,20,.45)'); s.addColorStop(1, 'rgba(40,30,20,0)'); g.save(); g.translate(x, y); g.scale(rx, rx * .42); g.fillStyle = s; g.fillRect(-1, -1, 2, 2); g.restore(); }
/* Hanging cloth with folds; the outline is in the cloth's own dark. */
function cloth(g, pts, c, x, w) {
  shape(g, pts, lin(g, x, 0, x + w, 0, [[0, c.mid], [.16, c.lit], [.36, c.mid], [.52, c.dark], [.68, c.mid], [.84, c.lit], [1, c.dark]]), null);
  g.save(); path(g, pts); g.clip(); g.fillStyle = c.mid; g.globalAlpha = .45; g.fillRect(x, 0, w, 99); g.restore();
  path(g, pts); g.strokeStyle = c.ink; g.lineWidth = 1.2; g.stroke();
}
async function banners() {
  const fleur = await cut('crownlands', 977, 57, 36, 41, (r, g, b) => Math.max(0, Math.min(1, (r - 130) / 60)));
  const rose = await cut('verdant', 1006, 106, 34, 38, (r, g, b) => Math.max(0, Math.min(1, (r - Math.min(g, b) - 70) / 50)) );
  const tail = document.createElement('canvas'); tail.width = 112; tail.height = 162;
  { // Everything of the standard that hangs clear of the yurt.
    const g = tail.getContext('2d'); path(g, [[0, 0], [112, 0], [112, 92], [70, 92], [54, 84], [54, 112], [59, 146], [46, 146], [34, 120], [0, 130]]); g.clip();
    g.drawImage(await sheet('sunstride'), 55, 20, 112, 162, 0, 0, 112, 162);
  }
  for (const o of ['blue', 'red']) {
    const c0 = CLOTH[o];
    { // French: swallow-tailed gonfalon under a gilded crossbar.
      const [c, g] = canvas(30, 68), x = 15; shadow(g, x, 65, 9);
      pole(g, x, 6, 65); const L = 4.5, R = 25.5, T = 12;
      cloth(g, [[L, T], [R, T], [R + .4, 26, R, 45], [x + 4.5, 40, x, 37], [L + 5, 42, L, 45], [L - .4, 28, L, T]], c0, L, 21);
      g.strokeStyle = GOLD.dark; g.lineWidth = 2.2; g.beginPath(); g.moveTo(R - .3, 43.6); g.quadraticCurveTo(x + 4.5, 38.7, x, 35.7); g.quadraticCurveTo(L + 5, 40.7, L + .3, 43.6); g.stroke(); g.strokeStyle = GOLD.lit; g.lineWidth = 1.1; g.stroke();
      g.drawImage(fleur, x - 7.6, 16, 15.2, 17.4);
      shape(g, [[2.5, 10], [27.5, 10], [27.5, 13], [2.5, 13]], lin(g, 0, 10, 0, 13, [[0, GOLD.lit], [1, GOLD.dark]]));
      ball(g, 2.8, 11.5, 2, GOLD); ball(g, 27.2, 11.5, 2, GOLD); ball(g, x, 5, 3.4, GOLD);
      grain(c, 5, 6); pieces['banner_french_' + o] = { c, foot: [x, 65] };
    }
    { // English: a square banner of two cloths with the rose, on a stout post.
      const [c, g] = canvas(36, 68), x = 6; shadow(g, x, 65, 8);
      const L = 6, R = 33, T = 11, B = 37; const pts = [[L, T], [16, T + 2.5, 22, T], [28, T - 2, R, T + 1], [R - 1.5, 24, R, B + 1], [27, B - 2, 21, B + .5], [14, B + 3, L, B]];
      cloth(g, pts, c0, L, 27);
      g.save(); path(g, pts); g.clip(); g.fillStyle = 'rgba(246,238,220,.96)'; g.beginPath(); g.moveTo(L, T - 2); g.lineTo(L + 8, T - 2); g.lineTo(L + 8, B + 4); g.lineTo(L, B + 4); g.fill(); g.strokeStyle = 'rgba(90,70,50,.6)'; g.lineWidth = .7; g.beginPath(); g.moveTo(L + 8, T); g.lineTo(L + 8, B + 3); g.stroke();
      g.strokeStyle = GOLD.mid; g.lineWidth = 2.6; path(g, pts); g.stroke(); g.restore(); path(g, pts); g.strokeStyle = c0.ink; g.lineWidth = 1.2; g.stroke();
      g.beginPath(); g.arc(23.4, 24.6, 7.2, 0, 7); g.fillStyle = '#f6ecd6'; g.fill(); g.strokeStyle = c0.ink; g.lineWidth = .8; g.stroke(); g.drawImage(rose, 17.6, 18.2, 11.6, 13);
      pole(g, x, 6, 65, 3); ball(g, x, 5, 3.4, GOLD);
      grain(c, 5, 6); pieces['banner_english_' + o] = { c, foot: [x, 65] };
    }
    for (const name of ['banner_mongols_', 'streamer_mongols_']) { // Mongols: two streamers in the owner's cloth, under a horse-tail or a gilded ball.
      const [c, g] = canvas(44, 74), x = 15; shadow(g, x, 71, 8);
      pole(g, x, 10, 71, 2.6);
      cloth(g, [[x, 20], [x + 11, 18, x + 24, 25], [x + 19, 28, x + 26, 34], [x + 12, 32, x, 35]], CLOTH[MONGOL[o]], x, 26);
      cloth(g, [[x, 35], [x + 9, 34, x + 19, 41], [x + 14, 43, x + 18, 49], [x + 9, 46, x, 48]], CLOTH[MONGOL[o]], x, 20);
      if (name === 'streamer_mongols_') { pole(g, x, 10, 71, 2.6); ball(g, x, 9, 3.4, GOLD); }
      else { const k = .33; g.drawImage(tail, x - 38 * k, 1, 112 * k, 162 * k); }
      grain(c, 3, 3); pieces[name + MONGOL[o]] = { c, foot: [x, 71] };
    }
  }
}
function flame(g, x, y, s) {
  const lick = (w, h, col, dx) => { path(g, [[x - w, y], [x - w * 1.25, y - h * .4, x - w * .35 + dx, y - h * .62], [x - w * .2 + dx, y - h * .8, x + dx * 1.5, y - h], [x + w * .25 + dx, y - h * .72, x + w * .5, y - h * .6], [x + w * .55, y - h * .75, x + w * .72, y - h * .82], [x + w * 1.35, y - h * .35, x + w, y]]); g.fillStyle = col; g.fill(); };
  g.save(); lick(5.6 * s, 17 * s, '#a93a14', .8); lick(5 * s, 15.6 * s, '#ef7a1e', .8); lick(3.7 * s, 11.6 * s, '#ffb638', .4); lick(2.2 * s, 7 * s, '#fff0ae', .2); g.restore();
}
function glow(g, x, y, r) { const l = g.createRadialGradient(x, y, 0, x, y, r); l.addColorStop(0, 'rgba(255,190,90,.75)'); l.addColorStop(.45, 'rgba(255,160,60,.32)'); l.addColorStop(1, 'rgba(255,150,50,0)'); g.fillStyle = l; g.fillRect(x - r, y - r, r * 2, r * 2); }
function fires() {
  const IRON = { lit: '#8a8f93', mid: '#555b61', dark: '#2f3439' };
  { // French: a fire bowl on a stone column.
    const [c, g] = canvas(44, 53), x = 22; g.translate(0, 5); shadow(g, x, 44, 9); glow(g, x, 17, 21);
    const S = [[0, '#f1e6ca'], [.55, '#d8c8a4'], [1, '#a18c68']];
    shape(g, [[x - 5.5, 39], [x + 5.5, 39], [x + 5.5, 44.5], [x, 46, x - 5.5, 44.5]], lin(g, x - 6, 0, x + 6, 0, S)); shape(g, [[x - 3.5, 27], [x + 3.5, 27], [x + 3.8, 39], [x - 3.8, 39]], lin(g, x - 4, 0, x + 4, 0, S));
    flame(g, x, 23, 1); shape(g, [[x - 7.5, 21], [x, 24, x + 7.5, 21], [x + 6, 27.5, x + 3, 28], [x - 3, 28], [x - 6, 27.5, x - 7.5, 21]], lin(g, x - 7, 0, x + 7, 0, [[0, GOLD.lit], [.5, GOLD.mid], [1, GOLD.dark]]));
    grain(c, 4, 4); pieces.fire_french = { c, foot: [x, 49] };
  }
  { // English: an iron basket on a post.
    const [c, g] = canvas(44, 53), x = 22; g.translate(0, 5); shadow(g, x, 44, 8); glow(g, x, 17, 21); pole(g, x, 26, 44.5, 3.6);
    shape(g, [[x - 4, 33], [x + 4, 33], [x + 4, 35.4], [x - 4, 35.4]], IRON.mid); flame(g, x, 25, 1.25);
    g.strokeStyle = INK; g.lineWidth = 2.6; const bars = () => { for (const d of [-6.5, -2.2, 2.2, 6.5]) { g.beginPath(); g.moveTo(x + d, 17.5); g.quadraticCurveTo(x + d * .95, 24, x + d * .5, 27); g.stroke(); } g.beginPath(); g.moveTo(x - 7, 20.5); g.quadraticCurveTo(x, 23, x + 7, 20.5); g.stroke(); g.beginPath(); g.moveTo(x - 3.6, 27); g.lineTo(x + 3.6, 27); g.stroke(); }; bars(); g.strokeStyle = IRON.mid; g.lineWidth = 1.2; bars();
    grain(c, 4, 4); pieces.fire_english = { c, foot: [x, 49] };
  }
  { // Mongols: a bronze cauldron on three legs.
    const [c, g] = canvas(44, 53), x = 22; g.translate(0, 5); shadow(g, x, 44, 10); glow(g, x, 17, 21);
    for (const [a, b] of [[-6, -9], [6, 9], [0, 0]]) { g.strokeStyle = INK; g.lineWidth = 3.4; g.beginPath(); g.moveTo(x + a, 30); g.lineTo(x + b, 44); g.stroke(); g.strokeStyle = WOOD.mid; g.lineWidth = 1.7; g.stroke(); }
    flame(g, x, 25, 1.15); const B = { lit: '#d99a5a', mid: '#a5622f', dark: '#5f3216' };
    shape(g, [[x - 9.5, 23], [x, 26.5, x + 9.5, 23], [x + 9.5, 33, x, 34.5], [x - 9.5, 33, x - 9.5, 23]], lin(g, x - 9, 0, x + 9, 0, [[0, B.lit], [.5, B.mid], [1, B.dark]])); g.strokeStyle = GOLD.mid; g.lineWidth = 1; g.beginPath(); g.moveTo(x - 8.6, 27); g.quadraticCurveTo(x, 30.6, x + 8.6, 27); g.stroke();
    grain(c, 4, 4); pieces.fire_mongols = { c, foot: [x, 49] };
  }
}
function leafBall(g, x, y, r) {
  g.fillStyle = '#28431f'; g.beginPath(); g.arc(x, y, r + .9, 0, 7); g.fill(); const l = g.createRadialGradient(x - r * .4, y - r * .5, r * .1, x, y, r); l.addColorStop(0, '#93b451'); l.addColorStop(.5, '#5f8c38'); l.addColorStop(1, '#3b6428'); g.beginPath(); g.arc(x, y, r, 0, 7); g.fillStyle = l; g.fill();
  for (let i = 0; i < r * 5; i++) { const a = rnd(0, 6.3), d = Math.sqrt(rnd()) * r * .9, px = x + Math.cos(a) * d, py = y + Math.sin(a) * d; g.fillStyle = py < y - r * .1 && px < x + r * .3 ? 'rgba(176,205,104,.55)' : 'rgba(36,66,26,.4)'; g.beginPath(); g.ellipse(px, py, 1.1, .7, a, 0, 7); g.fill(); }
}
function props() {
  { // French: a clipped tree in a stone pot.
    const [c, g] = canvas(26, 40), x = 13; seed = 21; shadow(g, x, 37, 9); pole(g, x, 18, 30, 2); leafBall(g, x, 11.5, 8.6);
    shape(g, [[x - 6.5, 28], [x + 6.5, 28], [x + 4.8, 37.5], [x, 38.6, x - 4.8, 37.5]], lin(g, x - 6, 0, x + 6, 0, [[0, '#f1e6ca'], [.55, '#dccba6'], [1, '#a18c68']])); shape(g, [[x - 7.3, 26.4], [x + 7.3, 26.4], [x + 7.3, 29.2], [x - 7.3, 29.2]], '#eadcb9');
    grain(c, 5, 5); pieces.prop_french = { c, foot: [x, 37] };
  }
  { // English: half a barrel of roses.
    const [c, g] = canvas(30, 30), x = 15; seed = 9; shadow(g, x, 27, 11);
    shape(g, [[x - 9, 15], [x + 9, 15], [x + 9.4, 22, x + 7.5, 27], [x, 29, x - 7.5, 27], [x - 9.4, 22, x - 9, 15]], lin(g, x - 9, 0, x + 9, 0, [[0, WOOD.lit], [.5, WOOD.mid], [1, WOOD.dark]])); g.strokeStyle = 'rgba(50,30,16,.5)'; g.lineWidth = .7; for (const d of [-5, -1.6, 1.8, 5.2]) { g.beginPath(); g.moveTo(x + d, 16); g.lineTo(x + d * .85, 27.5); g.stroke(); }
    g.strokeStyle = INK; g.lineWidth = 2; g.beginPath(); g.moveTo(x - 9, 21); g.quadraticCurveTo(x, 23.5, x + 9, 21); g.stroke(); g.strokeStyle = '#8d8f8c'; g.lineWidth = 1; g.stroke();
    for (const [a, b, r] of [[-6, 12, 5], [6, 12, 5], [0, 9, 6.4]]) leafBall(g, x + a, b, r);
    for (const [a, b] of [[-7, 11], [-2, 6], [4, 8], [8, 12.5], [-1, 12], [3.6, 14]]) { g.fillStyle = '#6d1420'; g.beginPath(); g.arc(x + a, b, 2.5, 0, 7); g.fill(); g.fillStyle = '#e0414a'; g.beginPath(); g.arc(x + a - .2, b - .2, 1.9, 0, 7); g.fill(); g.fillStyle = '#ffd36a'; g.beginPath(); g.arc(x + a, b, .7, 0, 7); g.fill(); }
    grain(c, 5, 5); pieces.prop_english = { c, foot: [x, 27] };
  }
  { // Mongols: a studded chest with rolled carpets on it.
    const [c, g] = canvas(34, 32), x = 17; seed = 4; shadow(g, x, 28, 13);
    shape(g, [[3, 17], [17, 21], [17, 30], [3, 26]], lin(g, 3, 0, 17, 0, [[0, '#b5532f'], [1, '#8f3c22']])); shape(g, [[17, 21], [31, 16], [31, 25], [17, 30]], '#6f2d1a'); shape(g, [[3, 17], [16, 12.5], [31, 16], [17, 21]], '#c96a3d');
    g.strokeStyle = GOLD.mid; g.lineWidth = 1.2; for (const p of [[[7, 18.4], [7, 27]], [[13, 20], [13, 28.6]], [[21, 19.8], [21, 28.4]], [[27, 17.6], [27, 26.2]]]) { g.beginPath(); g.moveTo(...p[0]); g.lineTo(...p[1]); g.stroke(); }
    const roll = (x0, y0, x1, y1, r, a, b) => { const dx = x1 - x0, dy = y1 - y0, n = Math.hypot(dx, dy), nx = -dy / n * r, ny = dx / n * r; shape(g, [[x0 + nx, y0 + ny], [x1 + nx, y1 + ny], [x1 - nx, y1 - ny], [x0 - nx, y0 - ny]], lin(g, x0 - nx, y0 - ny, x0 + nx, y0 + ny, [[0, a], [1, b]])); g.strokeStyle = '#f0dfb4'; g.lineWidth = 1.1; for (const t of [.25, .4, .75]) { g.beginPath(); g.moveTo(x0 + dx * t + nx * .8, y0 + dy * t + ny * .8); g.lineTo(x0 + dx * t - nx * .8, y0 + dy * t - ny * .8); g.stroke(); } g.beginPath(); g.ellipse(x0, y0, r * .75, r, .2, 0, 7); g.fillStyle = '#f0dfb4'; g.fill(); g.strokeStyle = INK; g.lineWidth = 1; g.stroke(); g.beginPath(); g.ellipse(x0, y0, r * .3, r * .45, .2, 0, 7); g.strokeStyle = b; g.stroke(); };
    roll(8, 12.5, 26, 7.6, 4.6, '#e7a653', '#a45c24'); roll(12.5, 16.4, 30, 11.4, 4.2, '#93a05e', '#55643a');
    grain(c, 5, 5); pieces.prop_mongols = { c, foot: [x, 28] };
  }
}

async function paintAll() { floors(); rims(); steps(); await banners(); fires(); props(); return pieces; }

/* Packs the pieces and lists where they are, for AgeDressing.PIECES. */
async function buildAtlas() {
  await paintAll();
  const W = 1152, H = 512, PAD = 3, out = document.createElement('canvas'); out.width = W; out.height = H; const g = out.getContext('2d');
  const names = Object.keys(pieces).sort((a, b) => pieces[b].c.height - pieces[a].c.height || (a < b ? -1 : 1));
  const shelves = [], columns = [], lines = []; let bottom = 0;
  for (const name of names) {
    const { c, foot } = pieces[name], w = c.width + PAD * 2, h = c.height + PAD * 2;
    let column = columns.filter(k => w <= k.w && k.y + h <= k.end).sort((a, b) => a.w - b.w)[0];
    if (!column) {
      let shelf = shelves.find(k => k.x + w <= W && h <= k.h);
      if (!shelf) { shelf = { x: 0, y: bottom, h }; shelves.push(shelf); bottom += h; if (bottom > H) throw Error('atlas full at ' + name); }
      column = { x: shelf.x, y: shelf.y, w, end: shelf.y + shelf.h }; columns.push(column); shelf.x += w;
    }
    const x = column.x, y = column.y; column.y += h;
    // Ground pieces meet edge to edge: repeat their borders so no other piece bleeds in.
    if (!foot) for (const [dx, dy] of [[-1, 0], [1, 0], [0, -1], [0, 1]]) for (let i = PAD; i > 0; i--) { if (dy && !name.startsWith('floor')) continue; g.drawImage(c, x + PAD + dx * i, y + PAD + dy * i); }
    if (!foot) g.clearRect(x + PAD, y + PAD, c.width, c.height);
    g.drawImage(c, x + PAD, y + PAD);
    lines.push(`\t&"${name}": [Rect2(${x + PAD}, ${y + PAD}, ${c.width}, ${c.height}), Vector2(${foot ? foot.map(v => v * PX).join(', ') : '0, 0'})],`);
  }
  return { url: out.toDataURL('image/png'), table: lines.sort().join('\n') };
}
