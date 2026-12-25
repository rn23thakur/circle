// Circle "group split" motion: one disc divides into 2, 3, 4 ... x, staying joined.
// Shared by preview.html and render.mjs. Units are a 100 x 100 canvas.

const MAX_COUNT = 6
const SPLIT_S = 1.1 // one division
const HOLD_S = 0.7 // rest on each shape

const clamp = (v, lo = 0, hi = 1) => Math.min(hi, Math.max(lo, v))
const smooth = (t) => t * t * (3 - 2 * t)
const lerp = (a, b, t) => a + (b - a) * t

// ease in-out with a small overshoot, so the blobs wobble into place
function ease(t) {
  const c = 0.7 * 1.525
  return t < 0.5
    ? ((2 * t) ** 2 * ((c + 1) * 2 * t - c)) / 2
    : ((2 * t - 2) ** 2 * ((c + 1) * (2 * t - 2) + c) + 2) / 2
}

const radius = (n) => 22 * n ** -0.38 // each cell shrinks as the group grows
const gapFor = (r) => 0.9 * r // space between neighbouring discs at rest
const LINE = 0.12 // half-width of the joining line, as a fraction of the disc radius
const FILLET = 0.45 // how softly the line flows into each disc

// resting layout for n discs: a regular polygon, listed in ring order
function layout(n) {
  const r = radius(n)
  if (n === 1) return [{ x: 50, y: 50, r }]
  const R = (2 * r + gapFor(r)) / (2 * Math.sin(Math.PI / n))
  const start = n === 2 ? Math.PI : n === 4 ? -0.75 * Math.PI : -Math.PI / 2
  const pts = Array.from({ length: n }, (_, i) => {
    const a = start + (i * 2 * Math.PI) / n
    return { x: 50 + R * Math.cos(a), y: 50 + R * Math.sin(a), r }
  })
  // centre the shape optically (triangles and pentagons sit high otherwise)
  const ys = pts.map((p) => p.y)
  const dy = 50 - (Math.min(...ys) + Math.max(...ys)) / 2
  return pts.map((p) => ({ ...p, y: p.y + dy }))
}

// pick which disc divides, and where everyone goes, with the least total travel
function division(from, to) {
  let best
  for (let parent = 0; parent < from.length; parent++) {
    const src = from.flatMap((p, i) => (i === parent ? [p, p] : [p]))
    for (let shift = 0; shift < to.length; shift++) {
      const dst = src.map((_, i) => to[(i + shift) % to.length])
      const cost = src.reduce((s, p, i) => s + (p.x - dst[i].x) ** 2 + (p.y - dst[i].y) ** 2, 0)
      if (!best || cost < best.cost - 1e-6) best = { cost, src, dst }
    }
  }
  return best
}

function timeline(x) {
  x = clamp(Math.round(x) || MAX_COUNT, 2, MAX_COUNT)
  const steps = []
  let now = layout(1)
  steps.push({ dur: HOLD_S, src: now, dst: now })
  for (let n = 2; n <= x; n++) {
    const { src, dst } = division(now, layout(n))
    steps.push({ dur: SPLIT_S, src, dst, ease })
    steps.push({ dur: HOLD_S, src: dst, dst })
    now = dst
  }
  // flow back into one, so the preview loops
  const one = layout(1)[0]
  steps.push({ dur: SPLIT_S, src: now, dst: now.map(() => one), ease: smooth })
  return { x, steps, duration: steps.reduce((s, p) => s + p.dur, 0) }
}

function discsAt(tl, time) {
  let t = ((time % tl.duration) + tl.duration) % tl.duration
  const step = tl.steps.find((s) => (t < s.dur ? true : ((t -= s.dur), false))) || tl.steps[0]
  const e = step.ease ? step.ease(clamp(t / step.dur)) : 0
  return step.src.map((a, i) => {
    const b = step.dst[i]
    return { x: lerp(a.x, b.x, e), y: lerp(a.y, b.y, e), r: lerp(a.r, b.r, e) }
  })
}

// The strands joining neighbouring discs. Discs are always listed in ring order (see division),
// so each one links only to the discs it will end up next to, never to whatever is close mid-split.
// A strand starts as thick as its discs while a cell divides and thins to LINE as they pull apart.
function strands(discs) {
  const n = discs.length
  const links = n < 3 ? n - 1 : n // a pair needs one strand, three or more close the ring
  const list = []
  for (let i = 0; i < links; i++) {
    const A = discs[i]
    const B = discs[(i + 1) % n]
    const r = (A.r + B.r) / 2
    const dx = B.x - A.x
    const dy = B.y - A.y
    const dist = Math.hypot(dx, dy)
    if (dist < 0.01) continue
    const side = 2 * r + gapFor(r)
    const stretch = smooth(clamp((dist - 0.8 * r) / (side - 0.8 * r)))
    const w = lerp(r, LINE * r, stretch)
    const k = FILLET * r * smooth(clamp(dist / r))
    list.push({ x: A.x, y: A.y, dx, dy, len2: dist * dist, w, k })
  }
  return list
}

// Signed distance to discs and strands. Writes 0..255 (255 = inside) into a size x size Uint8Array.
function coverage(discs, size, out) {
  const px = 100 / size
  const joins = strands(discs)
  for (let j = 0; j < size; j++) {
    const y = (j + 0.5) * px
    for (let i = 0; i < size; i++) {
      const x = (i + 0.5) * px
      let cell = Infinity
      for (const c of discs) {
        const dx = x - c.x
        const dy = y - c.y
        const d = Math.sqrt(dx * dx + dy * dy) - c.r
        if (d < cell) cell = d
      }
      let m = cell
      for (const s of joins) {
        const t = clamp(((x - s.x) * s.dx + (y - s.y) * s.dy) / s.len2)
        const ex = x - s.x - t * s.dx
        const ey = y - s.y - t * s.dy
        const d = Math.sqrt(ex * ex + ey * ey) - s.w
        const h = s.k > 0 ? Math.max(s.k - Math.abs(cell - d), 0) : 0
        const v = Math.min(cell, d) - (h ? (h * h) / (4 * s.k) : 0)
        if (v < m) m = v
      }
      out[j * size + i] = Math.round(255 * clamp(0.5 - m / px))
    }
  }
  return out
}
