// The document scanner and viewer of the vault. Everything here happens in the browser:
// find the edges of the paper, straighten it, make it easier to read, and write a PDF.
// Used by lib/circle/vault/document_scanner_web.dart, which passes the texts and colours.
(function () {
  const MAX_BYTES = 20 * 1024 * 1024 // same as in circle-backend/vault.py
  const MAX_PAGES = 20
  const MAX_PHOTO = 2600 // longest side of a photo we work with, in pixels
  const MAX_PAGE = 1900 // longest side of a finished page
  const A4_WIDTH = 595 // in PDF points

  const NS = 'http://www.w3.org/2000/svg'
  // Same style as design/icons/ui: 24 x 24, strokes of 2, round ends
  const ICONS = {
    close: 'M6 6l12 12M18 6L6 18',
    rotate: 'M19 12a7 7 0 1 1-2.5-5.4M17 3v4h-4',
    file: 'M12 16V5M8 9l4-4 4 4M5 19h14',
    download: 'M12 5v11M8 12l4 4 4-4M5 19h14',
  }

  // ---- Finding the paper ----

  // Returns the corners of the paper in clockwise order from the top left, as
  // [x, y] from 0 to 1, or null when it doesn't stand out from the background.
  function findPaper(source, width, height) {
    const scale = 240 / Math.max(width, height)
    const w = Math.max(8, Math.round(width * scale))
    const h = Math.max(8, Math.round(height * scale))
    const context = newCanvas(w, h).getContext('2d', { willReadFrequently: true })
    context.filter = 'blur(1px)'
    context.drawImage(source, 0, 0, w, h)
    const { data } = context.getImageData(0, 0, w, h)

    // The background is what is at the border of the picture. Light from one side makes
    // it slowly brighter or darker, so describe each colour as r * x + s * y + t
    let border = []
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        if (x < 3 || y < 3 || x >= w - 3 || y >= h - 3) border.push([x, y, (y * w + x) * 4])
      }
    }
    const difference = (planes, x, y, i) =>
      planes.reduce((sum, [r, s, t], c) => sum + Math.abs(data[i + c] - (r * x + s * y + t)), 0) / 2
    let planes = [0, 1, 2].map((c) => fitPlane(border.map(([x, y, i]) => [x, y, data[i + c]])))
    for (let round = 0; round < 3; round++) {
      // Again without what fits worst, such as paper that reaches the border
      border = border
        .map((point) => [difference(planes, ...point), point])
        .sort((a, b) => a[0] - b[0])
        .slice(0, Math.ceil(border.length * 0.85))
        .map(([, point]) => point)
      planes = [0, 1, 2].map((c) => fitPlane(border.map(([x, y, i]) => [x, y, data[i + c]])))
    }

    const distance = new Uint8Array(w * h)
    const histogram = new Uint32Array(256)
    for (let i = 0; i < distance.length; i++) {
      distance[i] = Math.min(255, difference(planes, i % w, Math.floor(i / w), i * 4))
      histogram[distance[i]]++
    }
    // A dark photo on a card stands out more than the card itself, so also look at what
    // stands out less, and take the biggest sheet
    const strong = otsu(histogram, distance.length)
    let best = null
    for (const threshold of [strong, strong / 2, strong / 4]) {
      const quad = findSheet(distance, w, h, Math.max(10, threshold))
      if (quad && (!best || polygonArea(quad) > polygonArea(best) * 1.1)) best = quad
    }
    return best && inOrder(best).map(([x, y]) => [clamp(x / (w - 1)), clamp(y / (h - 1))])
  }

  function findSheet(distance, w, h, threshold) {
    const points = largestPart(distance, w, h, threshold)
    if (points.length < w * h * 0.08) return null
    const hull = convexHull(points)
    const quad = biggestQuad(hull)
    if (!quad) return null
    const area = polygonArea(quad)
    if (area < w * h * 0.1 || area > w * h * 0.985) return null
    // Something that isn't a sheet of paper, such as a hand
    return area < polygonArea(hull) * 0.88 ? null : quad
  }

  // Least squares: the r, s, t for which r * x + s * y + t is nearest to the values
  function fitPlane(points) {
    const rows = [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]]
    for (const [x, y, value] of points) {
      const terms = [x, y, 1, value]
      for (let i = 0; i < 3; i++) for (let j = 0; j < 4; j++) rows[i][j] += terms[i] * terms[j]
    }
    for (let i = 0; i < 3; i++) {
      for (let k = 0; k < 3; k++) {
        if (k === i) continue
        const factor = rows[k][i] / (rows[i][i] || 1)
        for (let j = 0; j < 4; j++) rows[k][j] -= factor * rows[i][j]
      }
    }
    return rows.map((row, i) => row[3] / (row[i] || 1))
  }

  // The threshold that best splits the values into two groups
  function otsu(histogram, total) {
    let sum = 0
    histogram.forEach((count, value) => (sum += count * value))
    let below = 0
    let sumBelow = 0
    let best = 0
    let threshold = 0
    for (let value = 0; value < 256; value++) {
      below += histogram[value]
      if (below === 0 || below === total) continue
      sumBelow += histogram[value] * value
      const gap = sumBelow / below - (sum - sumBelow) / (total - below)
      const score = below * (total - below) * gap * gap
      if (score > best) {
        best = score
        threshold = value
      }
    }
    return threshold
  }

  function largestPart(values, w, h, threshold) {
    const seen = new Uint8Array(values.length)
    let largest = []
    for (let start = 0; start < values.length; start++) {
      if (seen[start] || values[start] <= threshold) continue
      const part = [start]
      seen[start] = 1
      for (let i = 0; i < part.length; i++) {
        const x = part[i] % w
        const visit = (next, ok) => {
          if (!ok || seen[next] || values[next] <= threshold) return
          seen[next] = 1
          part.push(next)
        }
        visit(part[i] - 1, x > 0)
        visit(part[i] + 1, x < w - 1)
        visit(part[i] - w, part[i] >= w)
        visit(part[i] + w, part[i] < w * (h - 1))
      }
      if (part.length > largest.length) largest = part
    }
    return largest.map((i) => [i % w, Math.floor(i / w)])
  }

  const cross = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

  function convexHull(points) {
    const sorted = [...points].sort((a, b) => a[0] - b[0] || a[1] - b[1])
    const half = (list) => {
      const chain = []
      for (const point of list) {
        while (chain.length > 1 && cross(chain[chain.length - 2], chain[chain.length - 1], point) <= 0) {
          chain.pop()
        }
        chain.push(point)
      }
      return chain.slice(0, -1)
    }
    return [...half(sorted), ...half(sorted.reverse())]
  }

  // The four points of the hull which cover most of it
  function biggestQuad(hull) {
    if (hull.length < 4) return null
    let best = null
    let bestArea = 0
    const farthest = (a, b, from, to) => {
      let point = null
      let most = 0
      for (let i = from; i < to; i++) {
        const area = Math.abs(cross(a, b, hull[i % hull.length]))
        if (area > most) {
          most = area
          point = hull[i % hull.length]
        }
      }
      return [point, most]
    }
    for (let i = 0; i < hull.length; i++) {
      for (let j = i + 2; j < hull.length; j++) {
        const [one, area1] = farthest(hull[i], hull[j], i + 1, j)
        const [two, area2] = farthest(hull[i], hull[j], j + 1, i + hull.length)
        if (one && two && area1 + area2 > bestArea) {
          bestArea = area1 + area2
          best = [hull[i], one, hull[j], two]
        }
      }
    }
    return best
  }

  function polygonArea(points) {
    let sum = 0
    points.forEach(([x, y], i) => {
      const [nextX, nextY] = points[(i + 1) % points.length]
      sum += x * nextY - nextX * y
    })
    return Math.abs(sum) / 2
  }

  // Clockwise, starting with the corner nearest to the top left
  function inOrder(points) {
    const x = points.reduce((sum, p) => sum + p[0], 0) / 4
    const y = points.reduce((sum, p) => sum + p[1], 0) / 4
    const sorted = [...points].sort(
      (a, b) => Math.atan2(a[1] - y, a[0] - x) - Math.atan2(b[1] - y, b[0] - x),
    )
    const sums = sorted.map((p) => p[0] + p[1])
    const first = sums.indexOf(Math.min(...sums))
    return [...sorted.slice(first), ...sorted.slice(0, first)]
  }

  function isConvex(quad) {
    return quad.every((p, i) => cross(p, quad[(i + 1) % 4], quad[(i + 2) % 4]) > 1e-4)
  }

  // ---- Making the page ----

  const clamp = (value) => Math.max(0, Math.min(1, value))

  function newCanvas(width, height) {
    const canvas = document.createElement('canvas')
    canvas.width = width
    canvas.height = height
    return canvas
  }

  // The paper between the corners, seen from straight above
  function straighten(photo, corners, longest) {
    const points = corners.map(([x, y]) => [x * (photo.width - 1), y * (photo.height - 1)])
    const side = (a, b) => Math.hypot(points[a][0] - points[b][0], points[a][1] - points[b][1])
    let width = Math.max(side(0, 1), side(3, 2))
    let height = Math.max(side(0, 3), side(1, 2))
    const scale = Math.min(1, longest / Math.max(width, height))
    width = Math.max(1, Math.round(width * scale))
    height = Math.max(1, Math.round(height * scale))

    // The projection which maps the unit square to the corners
    const [[x0, y0], [x1, y1], [x2, y2], [x3, y3]] = points
    const sumX = x0 - x1 + x2 - x3
    const sumY = y0 - y1 + y2 - y3
    const divisor = (x1 - x2) * (y3 - y2) - (x3 - x2) * (y1 - y2)
    const g = (sumX * (y3 - y2) - (x3 - x2) * sumY) / divisor
    const k = ((x1 - x2) * sumY - sumX * (y1 - y2)) / divisor
    const a = x1 - x0 + g * x1
    const b = x3 - x0 + k * x3
    const d = y1 - y0 + g * y1
    const e = y3 - y0 + k * y3

    const from = photo.getContext('2d').getImageData(0, 0, photo.width, photo.height)
    const page = newCanvas(width, height)
    const context = page.getContext('2d', { willReadFrequently: true })
    const to = context.createImageData(width, height)
    const row = photo.width * 4
    for (let py = 0, out = 0; py < height; py++) {
      const v = (py + 0.5) / height
      for (let px = 0; px < width; px++, out += 4) {
        const u = (px + 0.5) / width
        const z = g * u + k * v + 1
        const x = Math.max(0, Math.min(photo.width - 1.001, (a * u + b * v + x0) / z))
        const y = Math.max(0, Math.min(photo.height - 1.001, (d * u + e * v + y0) / z))
        const left = x | 0
        const top = y | 0
        const fx = x - left
        const fy = y - top
        const i = top * row + left * 4
        for (let c = 0; c < 3; c++) {
          to.data[out + c] =
            (from.data[i + c] * (1 - fx) + from.data[i + c + 4] * fx) * (1 - fy) +
            (from.data[i + c + row] * (1 - fx) + from.data[i + c + row + 4] * fx) * fy
        }
        to.data[out + 3] = 255
      }
    }
    context.putImageData(to, 0, 0)
    return page
  }

  // Removes shadows and tints: the brightest colour around each place is the paper,
  // which becomes white
  function clean(page) {
    const { width, height } = page
    const context = page.getContext('2d', { willReadFrequently: true })
    const image = context.getImageData(0, 0, width, height)
    const { data } = image
    const cell = Math.max(4, Math.round(Math.max(width, height) / 48))
    const columns = Math.ceil(width / cell)
    const rows = Math.ceil(height / cell)
    const paper = new Float32Array(columns * rows * 3)
    const count = new Uint32Array(64)
    for (let row = 0; row < rows; row++) {
      for (let column = 0; column < columns; column++) {
        for (let c = 0; c < 3; c++) {
          count.fill(0)
          let total = 0
          for (let y = row * cell; y < Math.min(height, (row + 1) * cell); y += 2) {
            for (let x = column * cell; x < Math.min(width, (column + 1) * cell); x += 2) {
              count[data[(y * width + x) * 4 + c] >> 2]++
              total++
            }
          }
          // Not the very brightest, which can be a reflection
          let value = 63
          for (let above = count[63]; value > 0 && above < total * 0.2; above += count[value]) value--
          paper[(row * columns + column) * 3 + c] = value * 4 + 2
        }
      }
    }
    // Under text, stamps and photos, use the paper next to them
    let light = spread(paper, columns, rows, 3, Math.max)
    for (let i = 0; i < 2; i++) light = spread(light, columns, rows, 2, null)

    for (let y = 0, i = 0; y < height; y++) {
      const gy = Math.max(0, Math.min(rows - 1.001, (y + 0.5) / cell - 0.5))
      const top = gy | 0
      const fy = gy - top
      const below = Math.min(rows - 1, top + 1)
      for (let x = 0; x < width; x++, i += 4) {
        const gx = Math.max(0, Math.min(columns - 1.001, (x + 0.5) / cell - 0.5))
        const left = gx | 0
        const fx = gx - left
        const right = Math.min(columns - 1, left + 1)
        for (let c = 0; c < 3; c++) {
          const white =
            (light[(top * columns + left) * 3 + c] * (1 - fx) + light[(top * columns + right) * 3 + c] * fx) *
              (1 - fy) +
            (light[(below * columns + left) * 3 + c] * (1 - fx) +
              light[(below * columns + right) * 3 + c] * fx) *
              fy
          // Dark places are dark on purpose, for example photos
          const value = data[i + c] / Math.max(90, white)
          data[i + c] = 255 * clamp((value - 0.08) / 0.86)
        }
      }
    }
    context.putImageData(image, 0, 0)
    return page
  }

  // The highest (Math.max) or average (null) value within a radius
  function spread(values, columns, rows, radius, highest) {
    const result = new Float32Array(values.length)
    for (let row = 0; row < rows; row++) {
      for (let column = 0; column < columns; column++) {
        for (let c = 0; c < 3; c++) {
          let sum = 0
          let count = 0
          for (let y = Math.max(0, row - radius); y <= Math.min(rows - 1, row + radius); y++) {
            for (let x = Math.max(0, column - radius); x <= Math.min(columns - 1, column + radius); x++) {
              const value = values[(y * columns + x) * 3 + c]
              sum = highest ? highest(sum, value) : sum + value
              count++
            }
          }
          result[(row * columns + column) * 3 + c] = highest ? sum : sum / count
        }
      }
    }
    return result
  }

  function turn(canvas) {
    const turned = newCanvas(canvas.height, canvas.width)
    const context = turned.getContext('2d', { willReadFrequently: true })
    context.translate(canvas.height, 0)
    context.rotate(Math.PI / 2)
    context.drawImage(canvas, 0, 0)
    return turned
  }

  async function toJpeg(canvas) {
    const blob = await new Promise((done) => canvas.toBlob(done, 'image/jpeg', 0.85))
    return { bytes: new Uint8Array(await blob.arrayBuffer()), width: canvas.width, height: canvas.height }
  }

  // A PDF with one JPEG on each page
  function toPdf(jpegs) {
    const parts = []
    const offsets = []
    let length = 0
    const add = (part) => {
      const bytes = typeof part === 'string' ? new TextEncoder().encode(part) : part
      parts.push(bytes)
      length += bytes.length
    }
    const object = (id, ...content) => {
      offsets[id] = length
      add(`${id} 0 obj\n`)
      content.forEach(add)
      add('\nendobj\n')
    }
    add('%PDF-1.4\n')
    add(new Uint8Array([37, 226, 227, 207, 211, 10])) // says that there is binary data
    object(1, '<</Type/Catalog/Pages 2 0 R>>')
    object(2, `<</Type/Pages/Count ${jpegs.length}/Kids[${jpegs.map((_, i) => `${3 + i * 3} 0 R`).join(' ')}]>>`)
    jpegs.forEach(({ bytes, width, height }, i) => {
      const id = 3 + i * 3
      // Wide pages are as wide as A4 is high
      const w = width > height ? Math.round(A4_WIDTH * Math.SQRT2) : A4_WIDTH
      const h = Math.round((w * height) / width)
      const drawing = `q ${w} 0 0 ${h} 0 0 cm /I Do Q`
      object(
        id,
        `<</Type/Page/Parent 2 0 R/MediaBox[0 0 ${w} ${h}]/Resources<</XObject<</I ${id + 2} 0 R>>>>/Contents ${id + 1} 0 R>>`,
      )
      object(id + 1, `<</Length ${drawing.length}>>stream\n${drawing}\nendstream`)
      object(
        id + 2,
        `<</Type/XObject/Subtype/Image/Width ${width}/Height ${height}/ColorSpace/DeviceRGB/BitsPerComponent 8/Filter/DCTDecode/Length ${bytes.length}>>stream\n`,
        bytes,
        '\nendstream',
      )
    })
    const start = length
    add(`xref\n0 ${offsets.length}\n0000000000 65535 f \n`)
    for (let id = 1; id < offsets.length; id++) add(`${String(offsets[id]).padStart(10, '0')} 00000 n \n`)
    add(`trailer\n<</Size ${offsets.length}/Root 1 0 R>>\nstartxref\n${start}\n%%EOF\n`)
    const pdf = new Uint8Array(length)
    let position = 0
    for (const part of parts) {
      pdf.set(part, position)
      position += part.length
    }
    return pdf
  }

  // ---- The window ----

  const STYLE = `
    .circle-vault { position: fixed; inset: 0; width: 100vw; height: 100dvh; max-width: none; max-height: none; margin: 0; padding: 0; border: 0; background: var(--background); color: var(--text); font: 16px/1.5 Outfit, 'Noto Sans Devanagari', system-ui, sans-serif; }
    .circle-vault[open] { display: grid; grid-template-rows: auto minmax(0, 1fr); }
    .circle-vault * { box-sizing: border-box; }
    .circle-vault [hidden] { display: none !important; }
    .circle-vault header { display: flex; align-items: center; gap: 16px; padding: 12px 24px; }
    .circle-vault h2 { flex: 1; margin: 0; font-size: 22px; font-weight: 500; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .circle-vault main { display: grid; grid-template-columns: minmax(0, 1fr) 340px; gap: 24px; padding: 0 24px 24px; min-height: 0; }
    .circle-vault main.single { grid-template-columns: minmax(0, 1fr); }
    .circle-vault .stage { position: relative; display: grid; place-items: center; min-height: 0; border-radius: 20px; background: var(--surface); overflow: hidden; }
    .circle-vault .stage.drop { outline: 3px solid var(--text); outline-offset: -3px; }
    .circle-vault aside { display: flex; flex-direction: column; gap: 12px; min-height: 0; overflow-y: auto; padding: 3px; }
    .circle-vault aside > * { flex-shrink: 0; }
    .circle-vault aside > .space { flex-shrink: 1; }
    .circle-vault .frame { position: absolute; }
    .circle-vault .frame > video, .circle-vault .frame > canvas { display: block; width: 100%; height: 100%; }
    .circle-vault .frame > svg { position: absolute; inset: 0; width: 100%; height: 100%; overflow: visible; pointer-events: none; }
    .circle-vault polygon { fill: rgb(255 255 255 / .18); stroke: #fff; stroke-width: 3; stroke-linejoin: round; vector-effect: non-scaling-stroke; filter: drop-shadow(0 0 2px rgb(0 0 0 / .8)); }
    .circle-vault button { font: inherit; color: inherit; cursor: pointer; }
    .circle-vault button:focus-visible, .circle-vault input:focus-visible { outline: 3px solid var(--text); outline-offset: 3px; }
    .circle-vault button:disabled { opacity: .4; cursor: default; }
    .circle-vault .button { display: flex; align-items: center; justify-content: center; gap: 10px; min-height: 48px; padding: 8px 20px; border-radius: 24px; border: 1px solid var(--muted); background: none; }
    .circle-vault .button:hover:enabled { background: var(--surface); }
    .circle-vault .button.main { border-color: var(--text); background: var(--text); color: var(--background); font-weight: 500; }
    .circle-vault aside > .button.main { position: sticky; bottom: 0; }
    .circle-vault .button.main:hover:enabled { opacity: .88; }
    .circle-vault .round { display: grid; place-items: center; width: 44px; height: 44px; padding: 0; border: 0; border-radius: 50%; background: none; }
    .circle-vault .round:hover { background: var(--surface); }
    .circle-vault .icon { width: 24px; height: 24px; fill: none; stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
    /* The brand's ring and disc */
    .circle-vault .shutter { position: absolute; bottom: 24px; width: 76px; height: 76px; padding: 0; border: 5px solid #fff; border-radius: 50%; background: rgb(0 0 0 / .35); box-shadow: 0 0 12px rgb(0 0 0 / .5); }
    .circle-vault .shutter::after { content: ''; display: block; width: 48px; height: 48px; margin: auto; border-radius: 50%; background: #fff; transition: transform .15s; }
    .circle-vault .shutter:hover::after { transform: scale(1.12); }
    .circle-vault .corner { position: absolute; width: 44px; height: 44px; margin: -22px; padding: 0; border: 0; background: none; cursor: grab; touch-action: none; }
    .circle-vault .corner::after { content: ''; display: block; width: 22px; height: 22px; margin: 11px; border: 3px solid #fff; border-radius: 50%; background: rgb(0 0 0 / .45); box-shadow: 0 0 6px rgb(0 0 0 / .8); }
    .circle-vault .corner:active { cursor: grabbing; }
    .circle-vault .corner:focus-visible { outline-color: #fff; border-radius: 50%; outline-offset: -6px; }
    .circle-vault .hint { margin: 0; color: var(--muted); }
    .circle-vault .empty { max-width: 380px; padding: 24px; text-align: center; }
    .circle-vault .preview { display: grid; place-items: center; min-height: 160px; padding: 12px; border-radius: 20px; background: var(--surface); }
    .circle-vault .preview canvas { max-width: 100%; max-height: 32vh; box-shadow: 0 1px 6px rgb(0 0 0 / .3); }
    .circle-vault .pages { display: flex; flex-wrap: wrap; gap: 12px; }
    .circle-vault .page { position: relative; }
    .circle-vault .page canvas { display: block; height: 96px; width: auto; border-radius: 4px; box-shadow: 0 1px 4px rgb(0 0 0 / .4); }
    .circle-vault .page button { position: absolute; top: -10px; right: -10px; width: 28px; height: 28px; background: var(--text); color: var(--background); }
    .circle-vault .page .icon { width: 16px; height: 16px; }
    .circle-vault label { display: flex; align-items: center; gap: 12px; min-height: 44px; cursor: pointer; }
    .circle-vault input[type=checkbox] { width: 22px; height: 22px; accent-color: var(--text); }
    .circle-vault .space { flex: 1; }
    .circle-vault iframe { width: 100%; height: 100%; border: 0; background: #fff; }
    .circle-vault .photo { max-width: 100%; max-height: 100%; object-fit: contain; }
    @media (max-width: 800px) {
      .circle-vault main { grid-template-columns: minmax(0, 1fr); grid-template-rows: minmax(0, 1fr) auto; padding: 0 12px 12px; gap: 12px; }
      .circle-vault header { padding: 8px 12px; }
      .circle-vault .preview { display: none; }
      .circle-vault aside { flex-flow: row wrap; max-height: 45dvh; }
      .circle-vault aside > * { flex: 1 1 100%; }
      .circle-vault aside > .button { flex: 1 1 calc(50% - 6px); padding: 8px; }
      .circle-vault aside > .space { display: none; }
    }`

  function element(tag, properties = {}, ...children) {
    const node = document.createElement(tag)
    for (const [key, value] of Object.entries(properties)) {
      if (key === 'label') node.setAttribute('aria-label', (node.title = value))
      else if (key in node) node[key] = value
      else node.setAttribute(key, value)
    }
    node.append(...children.filter((child) => child !== null))
    return node
  }

  function drawing(tag, attributes, ...children) {
    const node = document.createElementNS(NS, tag)
    for (const [key, value] of Object.entries(attributes)) node.setAttribute(key, value)
    node.append(...children)
    return node
  }

  const icon = (name) =>
    drawing('svg', { viewBox: '0 0 24 24', class: 'icon', 'aria-hidden': 'true' }, drawing('path', { d: ICONS[name] }))

  const button = (name, text, onclick, main = false) =>
    element('button', { type: 'button', className: main ? 'button main' : 'button', onclick }, name ? icon(name) : null, text)

  let open = null // the open window, there is never more than one
  let onKey = null

  // Flutter listens to all keys of the page and would also act on them. This script loads
  // first, so its listener comes first too, and keeps keys pressed in the window here.
  for (const type of ['keydown', 'keyup', 'keypress']) {
    window.addEventListener(
      type,
      (event) => {
        if (!open) return
        event.stopImmediatePropagation()
        if (type === 'keydown' && onKey) onKey(event)
      },
      true,
    )
  }

  function openWindow(options, title, onclose) {
    if (!document.getElementById('circle-vault-style')) {
      document.head.append(element('style', { id: 'circle-vault-style', textContent: STYLE }))
    }
    const main = element('main')
    const dialog = element(
      'dialog',
      { className: 'circle-vault', label: title },
      element(
        'header',
        {},
        element('h2', { textContent: title }),
        element('button', { type: 'button', className: 'round', label: options.texts.close, onclick: () => dialog.close() }, icon('close')),
      ),
      main,
    )
    dialog.removeAttribute('title')
    for (const [name, colour] of Object.entries(options.colours)) dialog.style.setProperty(`--${name}`, colour)
    dialog.addEventListener('close', () => {
      open = onKey = null
      dialog.remove()
      onclose()
    })
    const before = document.activeElement
    dialog.addEventListener('close', () => before && before.focus && before.focus())
    document.body.append(dialog)
    dialog.showModal()
    open = dialog
    return { dialog, main }
  }

  // Opens the scanner. The answer is null, or a document: {name, type, bytes}.
  // Scans have no name, because Circle can find a better one.
  function scan(optionsJson) {
    const options = JSON.parse(optionsJson)
    const { texts } = options
    return new Promise((resolve) => {
      let answer = null
      let stream = null
      let closed = false
      let timer = null
      const pages = [] // finished pages as canvases
      const { dialog, main } = openWindow(options, texts.title, () => {
        closed = true
        stopCamera()
        resolve(answer)
      })

      // Escape is easy to press by accident, and would lose the pages
      dialog.addEventListener('cancel', (event) => {
        if (pages.length > 0) event.preventDefault()
      })

      function finish(name, type, bytes) {
        if (bytes.length > MAX_BYTES) return showCamera(texts.tooBig)
        answer = { name, type, bytes }
        dialog.close()
      }

      function stopCamera() {
        clearInterval(timer)
        if (stream) stream.getTracks().forEach((track) => track.stop())
        stream = null
      }

      const input = element('input', {
        type: 'file',
        accept: 'application/pdf,image/*',
        onchange: () => useFile(input.files[0]),
      })

      async function useFile(file) {
        input.value = ''
        if (!file) return
        const wantsPdf = file.type === 'application/pdf' || /\.pdf$/i.test(file.name)
        if (wantsPdf && pages.length === 0) {
          const bytes = new Uint8Array(await file.arrayBuffer())
          if (closed) return
          const isPdf = String.fromCharCode(...bytes.subarray(0, 1024)).includes('%PDF')
          return isPdf ? finish(file.name, 'application/pdf', bytes) : showCamera(texts.unreadable)
        }
        try {
          const picture = await createImageBitmap(file)
          if (!closed) showCorners(picture, picture.width, picture.height)
          picture.close()
        } catch (error) {
          if (!closed) showCamera(texts.unreadable)
        }
      }

      main.addEventListener('dragover', (event) => {
        event.preventDefault()
        event.stopPropagation()
        main.firstChild.classList.add('drop')
      })
      main.addEventListener('dragleave', () => main.firstChild.classList.remove('drop'))
      main.addEventListener('drop', (event) => {
        event.preventDefault()
        event.stopPropagation()
        main.firstChild.classList.remove('drop')
        useFile(event.dataTransfer.files[0])
      })

      // Puts the frame in the middle of the stage, as big as possible
      function fit(stage, frame, width, height) {
        const place = () => {
          const scale = Math.min(stage.clientWidth / width, stage.clientHeight / height)
          frame.style.width = `${width * scale}px`
          frame.style.height = `${height * scale}px`
        }
        new ResizeObserver(place).observe(stage)
        place()
      }

      const outline = () => {
        const polygon = drawing('polygon', { points: '' })
        const svg = drawing('svg', { viewBox: '0 0 1 1', preserveAspectRatio: 'none' }, polygon)
        const draw = (corners) => polygon.setAttribute('points', (corners || []).map((c) => c.join()).join(' '))
        return { svg, draw }
      }

      function pageList() {
        const list = element('div', { className: 'pages' })
        pages.forEach((page, i) => {
          const small = newCanvas(Math.max(1, Math.round((page.width * 192) / page.height)), 192)
          small.getContext('2d').drawImage(page, 0, 0, small.width, small.height)
          const remove = element(
            'button',
            {
              type: 'button',
              className: 'round',
              label: `${texts.removePage} ${i + 1}`,
              onclick: () => {
                pages.splice(i, 1)
                list.replaceWith(pageList())
                const done = dialog.querySelector('.done')
                if (done) done.hidden = pages.length === 0
              },
            },
            icon('close'),
          )
          list.append(element('div', { className: 'page' }, small, remove))
        })
        return list
      }

      async function savePages() {
        for (const each of dialog.querySelectorAll('aside button')) each.disabled = true
        const jpegs = []
        for (const page of pages) jpegs.push(await toJpeg(page))
        if (!closed) finish('', 'application/pdf', toPdf(jpegs))
      }

      // Step 1: take a photo or choose a file
      async function showCamera(message = '') {
        stopCamera()
        onKey = null
        const stage = element('div', { className: 'stage' }, element('p', { className: 'hint', textContent: texts.startingCamera }))
        const choose = button('file', texts.chooseFile, () => input.click())
        const done = button(null, texts.save, savePages, true)
        done.classList.add('done')
        done.hidden = pages.length === 0
        main.replaceChildren(
          stage,
          element(
            'aside',
            {},
            message ? element('p', { textContent: message, role: 'alert' }) : null,
            element('p', { className: 'hint', textContent: texts.cameraHint }),
            pageList(),
            element('div', { className: 'space' }),
            choose,
            done,
          ),
        )
        try {
          const camera = await navigator.mediaDevices.getUserMedia({
            video: { facingMode: { ideal: 'environment' }, width: { ideal: 2560 }, height: { ideal: 1440 } },
          })
          if (closed || !stage.isConnected) return camera.getTracks().forEach((track) => track.stop())
          stream = camera
          const video = element('video', { muted: true, playsInline: true, autoplay: true })
          video.srcObject = camera
          await video.play()
          if (closed || !stage.isConnected) return
          const { svg, draw } = outline()
          const frame = element('div', { className: 'frame' }, video, svg)
          const shutter = element('button', {
            type: 'button',
            className: 'shutter',
            label: texts.takePhoto,
            onclick: () => showCorners(video, video.videoWidth, video.videoHeight),
          })
          stage.replaceChildren(frame, shutter)
          fit(stage, frame, video.videoWidth, video.videoHeight)
          timer = setInterval(() => draw(findPaper(video, video.videoWidth, video.videoHeight)), 250)
          shutter.focus()
        } catch (error) {
          if (closed || !stage.isConnected) return
          stage.replaceChildren(element('p', { className: 'hint empty', textContent: texts.noCamera }))
          choose.classList.add('main')
          choose.focus()
        }
      }

      // Step 2: check the corners. Most of the time they are right already
      function showCorners(source, width, height) {
        const scale = Math.min(1, MAX_PHOTO / Math.max(width, height))
        let photo = newCanvas(Math.round(width * scale), Math.round(height * scale))
        const context = photo.getContext('2d', { willReadFrequently: true })
        context.fillStyle = '#fff' // for pictures with transparent places
        context.fillRect(0, 0, photo.width, photo.height)
        context.drawImage(source, 0, 0, photo.width, photo.height)
        stopCamera()

        const whole = [[0, 0], [1, 0], [1, 1], [0, 1]]
        let corners = findPaper(photo, photo.width, photo.height) || whole
        const { svg, draw } = outline()
        const stage = element('div', { className: 'stage' })
        const frame = element('div', { className: 'frame' })
        const preview = element('div', { className: 'preview' })
        const cleaner = element('input', { type: 'checkbox', checked: true, onchange: () => update() })
        const handles = corners.map((_, i) => element('button', { type: 'button', className: 'corner', label: `${texts.corner} ${i + 1}` }))

        const makePage = (longest) => {
          const page = straighten(photo, corners, longest)
          return cleaner.checked ? clean(page) : page
        }

        let waiting = 0
        function update() {
          draw(corners)
          handles.forEach((handle, i) => {
            handle.style.left = `${corners[i][0] * 100}%`
            handle.style.top = `${corners[i][1] * 100}%`
          })
          cancelAnimationFrame(waiting)
          waiting = requestAnimationFrame(() => preview.replaceChildren(makePage(420)))
        }

        function move(i, x, y) {
          const moved = corners.map((corner, j) => (i === j ? [clamp(x), clamp(y)] : corner))
          if (!isConvex(moved)) return // corners must not swap places
          corners = moved
          update()
        }

        handles.forEach((handle, i) => {
          handle.onpointerdown = (event) => {
            handle.setPointerCapture(event.pointerId)
            const box = frame.getBoundingClientRect()
            const dx = event.clientX - box.left - corners[i][0] * box.width
            const dy = event.clientY - box.top - corners[i][1] * box.height
            handle.onpointermove = (event) =>
              move(i, (event.clientX - box.left - dx) / box.width, (event.clientY - box.top - dy) / box.height)
          }
          handle.onpointerup = handle.onpointercancel = () => (handle.onpointermove = null)
        })
        onKey = (event) => {
          const i = handles.indexOf(document.activeElement)
          const step = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[event.key]
          if (i < 0 || !step) return
          event.preventDefault()
          move(i, corners[i][0] + step[0] * 0.005, corners[i][1] + step[1] * 0.005)
        }

        function showPhoto() {
          frame.replaceChildren(photo, svg, ...handles)
          const place = element('div', { className: 'stage' }, frame)
          main.firstChild ? main.firstChild.replaceWith(place) : main.append(place)
          fit(place, frame, photo.width, photo.height)
          update()
        }

        const addPage = () => {
          pages.push(makePage(MAX_PAGE))
          onKey = null
        }
        const save = button(null, texts.save, () => {
          addPage()
          savePages()
        }, true)
        const another = button(null, texts.anotherPage, () => {
          addPage()
          showCamera()
        })
        another.disabled = pages.length + 1 >= MAX_PAGES
        main.replaceChildren(
          stage,
          element(
            'aside',
            {},
            element('p', { className: 'hint', textContent: texts.cornersHint }),
            preview,
            element('label', {}, cleaner, texts.cleaner),
            button('rotate', texts.rotate, () => {
              photo = turn(photo)
              const turned = corners.map(([x, y]) => [1 - y, x])
              corners = [turned[3], turned[0], turned[1], turned[2]]
              showPhoto()
            }),
            pageList(),
            element('div', { className: 'space' }),
            button(null, texts.retake, () => showCamera()),
            another,
            save,
          ),
        )
        showPhoto()
        save.focus()
      }

      showCamera()
    })
  }

  // Shows a document. Only PDFs and pictures get here, never web pages.
  function view(optionsJson, type, bytes) {
    const options = JSON.parse(optionsJson)
    return new Promise((resolve) => {
      const url = URL.createObjectURL(new Blob([bytes], { type }))
      const { dialog, main } = openWindow(options, options.name, () => {
        URL.revokeObjectURL(url)
        resolve()
      })
      const download = button('download', options.texts.download, () => element('a', { href: url, download: options.fileName }).click())
      dialog.querySelector('header').insertBefore(download, dialog.querySelector('header .round'))
      main.className = 'single'
      main.append(
        element(
          'div',
          { className: 'stage' },
          type === 'application/pdf' && navigator.pdfViewerEnabled === false
            ? // Android's browsers can't show PDFs, only download them
              button('download', options.texts.download, () => download.click(), true)
            : type === 'application/pdf'
            ? element('iframe', { src: url, title: options.name })
            : element('img', { src: url, alt: options.name, className: 'photo' }),
        ),
      )
      download.focus()
    })
  }

  window.circleVault = { scan, view }
  // For the tests
  window.circleVaultParts = { findPaper, straighten, clean, toJpeg, toPdf }
})()
