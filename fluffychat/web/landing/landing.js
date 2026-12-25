// SPDX-FileCopyrightText: 2026-Present Circle contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Blob joins ported from design/motion/group-split/split.js
const clamp = (v, lo = 0, hi = 1) => Math.min(hi, Math.max(lo, v));
const smooth = (t) => t * t * (3 - 2 * t);
const lerp = (a, b, t) => a + (b - a) * t;
const radius = (n) => 22 * Math.pow(n, -0.38);
function ease(t) {
  const c = 0.7 * 1.525;
  return t < 0.5
    ? (Math.pow(2 * t, 2) * ((c + 1) * 2 * t - c)) / 2
    : (Math.pow(2 * t - 2, 2) * ((c + 1) * (2 * t - 2) + c) + 2) / 2;
}
function strands(discs) {
  const n = discs.length, links = n < 3 ? n - 1 : n, list = [];
  for (let i = 0; i < links; i++) {
    const A = discs[i], B = discs[(i + 1) % n], r = (A.r + B.r) / 2;
    const dx = B.x - A.x, dy = B.y - A.y, dist = Math.hypot(dx, dy);
    if (dist < 0.01) continue;
    const stretch = smooth(clamp((dist - 0.8 * r) / (2.1 * r)));
    list.push({ x: A.x, y: A.y, dx, dy, len2: dist * dist, w: lerp(r, 0.12 * r, stretch), k: 0.45 * r * smooth(clamp(dist / r)) });
  }
  return list;
}
function paint(discs, size, img, rgb, joins) {
  const px = 100 / size, T = 16, far = (T * 0.71 * px + px) * (typeof joins === 'function' ? 1.3 : 1);
  const out = new Uint32Array(img.data.buffer), solid = (0xff000000 | rgb) >>> 0;
  const dist = typeof joins === 'function' ? joins : (x, y) => {
    let cell = Infinity;
    for (const c of discs) {
      const d = Math.sqrt((x - c.x) * (x - c.x) + (y - c.y) * (y - c.y)) - c.r;
      if (d < cell) cell = d;
    }
    let m = cell;
    for (const s of joins) {
      const t = clamp(((x - s.x) * s.dx + (y - s.y) * s.dy) / s.len2);
      const ex = x - s.x - t * s.dx, ey = y - s.y - t * s.dy;
      const d = Math.sqrt(ex * ex + ey * ey) - s.w;
      const h = s.k > 0 ? Math.max(s.k - Math.abs(cell - d), 0) : 0;
      const v = Math.min(cell, d) - (h ? (h * h) / (4 * s.k) : 0);
      if (v < m) m = v;
    }
    return m;
  };
  for (let ty = 0; ty < img.height; ty += T) for (let tx = 0; tx < size; tx += T) {
    const mid = dist((tx + T / 2) * px, (ty + T / 2) * px);
    if (mid > far) continue;
    for (let j = ty; j < ty + T; j++) for (let i = tx; i < tx + T; i++) {
      out[j * size + i] = mid < -far ? solid : ((Math.round(255 * clamp(0.5 - dist((i + 0.5) * px, (j + 0.5) * px) / px)) << 24) | rgb) >>> 0;
    }
  }
}
function drawBlob(c, discs, names, alphas, rgb, ink, ratio, joins) {
  if (!c) return;
  const ctx = c.getContext('2d'), size = c.width;
  const img = ctx.createImageData(size, c.height);
  paint(discs, size, img, rgb, joins || strands(discs));
  ctx.putImageData(img, 0, 0);
  ctx.fillStyle = ink;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  discs.forEach((d, i) => {
    ctx.globalAlpha = alphas[i];
    ctx.font = '500 ' + (d.r * ratio * size) / 100 + 'px Outfit, sans-serif';
    ctx.fillText(names[i], (d.x * size) / 100, (d.y * size) / 100);
  });
  ctx.globalAlpha = 1;
}
const GROUPS = [
  { name: 'Play', parts: ['Challenges', 'Leaderboard', 'Health'], text: 'Take on a weekly challenge, walk more together, and see how your group ranks.' },
  { name: 'Celebrate', parts: ['Events', 'Wishlists'], text: 'Never forget a birthday. Plan the party, and see which gift they’d like.' },
  { name: 'Share costs', parts: ['Split bills', 'Raise money'], text: 'Split a dinner or a trip, see who owes what, and collect money for a gift.' },
  { name: 'Remember', parts: ['Family tree', 'Shared drive'], text: 'Keep photos and documents in one place, and see how everyone is connected.' }
];
const ASKS = [
  { label: 'Who should I call?', q: 'Who should I call today?', a: 'Call Nani. You haven’t talked to her this week.' },
  { label: 'Find a photo', q: 'Find photos from our Goa trip', a: 'Found them in your shared drive. Want to send them to your friends?' },
  { label: 'Plan something', q: 'What can we do this week?', a: 'Try a group video call on Saturday. It’s this week’s challenge.' }
];
// Opening: people float far apart, the Circle ring sends each a drop, and they flow in around it
const REST = 13, FAR = 7, ORBIT = 29, RING = 9.5, END = 9;
const PEOPLE = [ // clockwise from the top; from = where they start, turn = when Circle reaches them
  { name: 'Amma', from: [43, 9], turn: 1 }, { name: 'Kabir', from: [89, 19], turn: 3 }, { name: 'Nani', from: [91, 71], turn: 2 },
  { name: 'You', from: [57, 91], turn: 0 }, { name: 'Zoya', from: [10, 82], turn: 5 }, { name: 'Ravi', from: [9, 27], turn: 4 }
].map((o, i) => ({ ...o, at: 0.9 + 0.55 * o.turn, home: [50 + ORBIT * Math.sin((i * Math.PI) / 3), 50 - ORBIT * Math.cos((i * Math.PI) / 3)] }));
const TRIP = 0.95; // seconds for a drop to arrive
const newScene = () => ({ t: 0, hole: 0.76, holeV: 0, people: PEOPLE.map((o) => ({ x: o.from[0], y: o.from[1], vx: 0, vy: 0, r: FAR, q: 0, qv: 0 })) });
function advance(S, dt) {
  for (let left = dt; left > 1e-6; left -= 0.008) { // small fixed steps keep the springs steady
    const h = Math.min(left, 0.008), was = S.t;
    S.t += h;
    PEOPLE.forEach((o, i) => {
      const b = S.people[i], hit = o.at + 0.86 * TRIP, met = S.t >= hit;
      if (was < o.at && S.t >= o.at) S.holeV -= 5;
      if (was < hit && met) b.qv += 0.9;
      const tx = met ? o.home[0] : o.from[0] + 1.2 * Math.sin(1.1 * S.t + 2 * i), ty = met ? o.home[1] : o.from[1] + 1.2 * Math.cos(0.9 * S.t + i);
      const k = met ? 13 : 6, c = met ? 5 : 4;
      b.vx += (k * (tx - b.x) - c * b.vx) * h; b.vy += (k * (ty - b.y) - c * b.vy) * h;
      b.x += b.vx * h; b.y += b.vy * h;
      if (met) b.r += (REST - b.r) * 2.6 * h;
      b.qv += (-50 * b.q - 3 * b.qv) * h; b.q += b.qv * h;
    });
    S.holeV += (60 * (0.76 - S.hole) - 9 * S.holeV) * h;
    S.hole += S.holeV * h;
  }
}
const blend = (a, b, k) => { if (a - b > k) return b; if (b - a > k) return a; const h = (k - Math.abs(a - b)) / k; return Math.min(a, b) - h * h * k * 0.25; };
function sceneShape(S) {
  const t = S.t, calm = 1 - smooth(clamp((t - 6) / (END - 6)));
  const bodies = S.people.map((b, i) => {
    const v = Math.sqrt(b.vx * b.vx + b.vy * b.vy), long = 1 + Math.min(v * 0.006, 0.16) + b.q, wide = 1 / long;
    return { x: b.x, y: b.y, r: b.r, ux: v > 0.01 ? b.vx / v : 1, uy: v > 0.01 ? b.vy / v : 0, il: 1 / (b.r * b.r * long * long), iw: 1 / (b.r * b.r * wide * wide), w: calm * 0.02 * b.r * Math.sin(1.8 * t + 1.7 * i) };
  });
  const beads = [];
  PEOPLE.forEach((o, i) => { for (let j = 0; j < 3; j++) { // a head and two trailing beads make a teardrop
    const u = (t - o.at - 0.05 * j) / TRIP;
    if (u <= 0 || u >= 1) continue;
    const m = smooth(u), b = bodies[i], len = Math.sqrt((b.x - 50) * (b.x - 50) + (b.y - 50) * (b.y - 50)) || 1, bend = 2.5 * Math.sin(Math.PI * m) * (i % 2 ? 1 : -1), start = (RING * 0.88) / len;
    const f = lerp(start, 1, m);
    beads.push({ x: 50 + (b.x - 50) * f - ((b.y - 50) / len) * bend, y: 50 + (b.y - 50) * f + ((b.x - 50) / len) * bend, r: 2.7 - 0.6 * j });
  } });
  const hole = clamp(S.hole, 0, 0.84), mid = (RING * (1 + hole)) / 2, half = (RING * (1 - hole)) / 2;
  return { bodies, field: (x, y) => {
    let m = Infinity, bead = Infinity;
    for (const o of bodies) {
      const dx = x - o.x, dy = y - o.y, len = Math.sqrt(dx * dx + dy * dy) || 1e-6;
      if (len - o.r > m + 13) continue; // too far to touch the surface
      const c = dx / len, n = dy / len, a = c * o.ux + n * o.uy, e = n * o.ux - c * o.uy;
      const d = len - 1 / Math.sqrt(a * a * o.il + e * e * o.iw) - o.w * (3 * n - 4 * n * n * n);
      m = m === Infinity ? d : blend(m, d, 11);
    }
    const cx = x - 50, cy = y - 50, ring = Math.abs(Math.sqrt(cx * cx + cy * cy) - mid) - half;
    if (!beads.length) return Math.min(m, ring);
    for (const o of beads) {
      const d = Math.sqrt((x - o.x) * (x - o.x) + (y - o.y) * (y - o.y)) - o.r;
      bead = bead === Infinity ? d : blend(bead, d, 2.2);
    }
    return Math.min(blend(m, bead, 5), blend(ring, bead, 3));
  } };
}
const ZOOM = 1.16, HOLD = 5, MERGE = 0.7, SPLIT = 1.1; // seconds
// n discs around the centre: open 0 = one disc, open 1 = fully apart
function spun(n, open, angle) {
  const r = radius(n) * ZOOM, one = 22 * ZOOM, R = (2.9 * r) / (2 * Math.sin(Math.PI / n));
  return Array.from({ length: n }, (_, i) => {
    const a = angle + (i * 2 * Math.PI) / n;
    return { x: 50 + R * open * Math.cos(a), y: 50 + R * open * Math.sin(a), r: lerp(one, r, open) };
  });
}

const $ = (id) => document.getElementById(id);
const still = matchMedia('(prefers-reduced-motion: reduce)');

// Opening: plays each time it scrolls into view, then comes to rest
const hero = $('hero');
let scene = newScene();
let heroRaf = 0;
function drawHero() {
  const { bodies, field } = sceneShape(scene);
  drawBlob(hero, bodies, PEOPLE.map((o) => o.name), PEOPLE.map(() => 1), 0xffffff, '#000000', 0.42, field);
}
function playHero() {
  cancelAnimationFrame(heroRaf);
  scene = newScene();
  let last = 0;
  const step = (now) => {
    advance(scene, still.matches ? END - scene.t : last ? Math.min((now - last) / 1000, 0.05) : 0);
    last = now;
    drawHero();
    if (scene.t < END) heroRaf = requestAnimationFrame(step);
  };
  heroRaf = requestAnimationFrame(step);
}
let heroReady = true;
new IntersectionObserver((entries) => {
  const seen = entries[entries.length - 1].intersectionRatio;
  if (seen >= 0.4 && heroReady) { heroReady = false; playHero(); }
  if (seen === 0) heroReady = true;
}, { threshold: [0, 0.4] }).observe(hero);
$('replay').onclick = playHero;

// Features: one blob spins, merges into a disc, then splits into the next group
const film = { group: 0, next: 1, t: 0, moving: false, angle: -Math.PI / 2, seen: false, paused: false, last: 0, raf: 0 };
const picks = GROUPS.map((g, i) => {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = g.name;
  b.onclick = () => turnTo(i);
  $('film-picks').append(b);
  return b;
});
function showGroup() {
  const g = GROUPS[film.group];
  $('film-name').textContent = g.name;
  $('film-line').textContent = g.text;
  $('film').setAttribute('aria-label', g.name + ': ' + g.parts.join(', '));
  $('film-text').classList.remove('fading');
  picks.forEach((b, i) => b.setAttribute('aria-pressed', i === film.group));
}
function drawFilm() {
  const parts = GROUPS[film.group].parts;
  let open = 1;
  let alpha = 1;
  if (film.moving && film.t < MERGE) {
    open = 1 - smooth(clamp(film.t / MERGE));
    alpha = 1 - clamp(film.t / 0.22);
  } else if (film.moving) {
    const u = clamp((film.t - MERGE) / SPLIT);
    open = ease(u);
    alpha = clamp((u - 0.6) / 0.3);
  }
  drawBlob($('film'), spun(parts.length, open, film.angle), parts, parts.map(() => alpha), 0x000000, '#ffffff', 0.31);
}
const filmStops = () => !film.seen || still.matches || (film.paused && !film.moving);
function roll() {
  if (film.raf || filmStops()) return;
  film.last = 0;
  film.raf = requestAnimationFrame(filmFrame);
}
function filmFrame(now) {
  film.raf = 0;
  if (filmStops()) return;
  const dt = film.last ? Math.min(now - film.last, 100) / 1000 : 0;
  const before = film.t;
  film.last = now;
  film.t += dt;
  if (film.moving) {
    film.angle += dt * (0.2 + 4.2 * Math.sin(Math.PI * clamp(film.t / (MERGE + SPLIT))));
    if (before < MERGE && film.t >= MERGE) { film.group = film.next; showGroup(); }
    if (film.t >= MERGE + SPLIT) { film.moving = false; film.t = 0; }
  } else {
    film.angle += dt * 0.2;
    if (film.t >= HOLD) turnTo((film.group + 1) % GROUPS.length);
  }
  drawFilm();
  if (!film.raf) film.raf = requestAnimationFrame(filmFrame);
}
function turnTo(i) {
  if (still.matches) { film.group = i; showGroup(); drawFilm(); return; }
  if (film.moving && film.t < MERGE) { film.next = i; return; }
  if (film.group === i) { if (!film.moving) film.t = 0; return; }
  film.next = i;
  film.t = 0;
  film.moving = true;
  $('film-text').classList.add('fading');
  roll();
}
new IntersectionObserver((entries) => {
  film.seen = entries[entries.length - 1].isIntersecting;
  roll();
}, { threshold: 0.2 }).observe($('film'));
$('film-pause').onclick = () => {
  film.paused = !film.paused;
  $('film-pause').textContent = film.paused ? 'Resume' : 'Pause';
  roll();
};
still.addEventListener('change', () => { film.moving = false; showGroup(); drawFilm(); roll(); });

// AI examples: written answers, not a live model
let askTimer = 0;
const demo = document.querySelector('.ai-demo');
const asks = ASKS.map((a, i) => {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = a.label;
  b.onclick = () => askAbout(i);
  $('asks').append(b);
  return b;
});
function markAsk(i) { asks.forEach((b, k) => b.setAttribute('aria-pressed', k === i)); }
function askAbout(i) {
  clearTimeout(askTimer);
  markAsk(i);
  $('ask-question').textContent = ASKS[i].q;
  const answer = () => { demo.classList.remove('thinking'); $('ask-answer').textContent = ASKS[i].a; };
  if (still.matches) { answer(); return; }
  demo.classList.add('thinking');
  $('ask-answer').textContent = 'Thinking…';
  askTimer = setTimeout(answer, 900);
}

markAsk(0);
showGroup();
drawHero();
drawFilm();
// canvas text needs the font loaded first
document.fonts.load('500 40px Outfit').then(() => { drawHero(); drawFilm(); });
