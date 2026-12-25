// Export the group-split motion as MP4 and GIF. Needs Node and ffmpeg.
//   node render.mjs 5           -> split-5.mp4, split-5.gif (black on white)
//   node render.mjs 5 --dark    -> split-5-dark.mp4, split-5-dark.gif
import { readFileSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'

const dir = dirname(fileURLToPath(import.meta.url))
const { timeline, discsAt, coverage } = new Function(
  readFileSync(join(dir, 'split.js'), 'utf8') + '\nreturn { timeline, discsAt, coverage }',
)()

const tl = timeline(Number(process.argv[2]))
const dark = process.argv.includes('--dark')
const SIZE = 720
const FPS = 50
const count = Math.round(tl.duration * FPS)
const raw = Buffer.alloc(SIZE * SIZE * count)
for (let f = 0; f < count; f++) {
  const frame = raw.subarray(f * SIZE * SIZE, (f + 1) * SIZE * SIZE)
  coverage(discsAt(tl, f / FPS), SIZE, frame)
  if (!dark) for (let i = 0; i < frame.length; i++) frame[i] = 255 - frame[i]
}

const name = join(dir, `split-${tl.x}${dark ? '-dark' : ''}`)
const input = ['-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'gray', '-s', `${SIZE}x${SIZE}`, '-r', `${FPS}`, '-i', '-']
for (const args of [
  ['-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18', '-movflags', '+faststart', `${name}.mp4`],
  ['-vf', 'fps=25,scale=480:480:flags=lanczos,split[a][b];[a]palettegen=max_colors=32[p];[b][p]paletteuse=dither=none', `${name}.gif`],
]) {
  const r = spawnSync('ffmpeg', [...input, ...args], { input: raw, stdio: ['pipe', 'inherit', 'inherit'] })
  if (r.status !== 0) throw new Error('ffmpeg failed (is it installed?)')
}
console.log(`wrote ${name}.mp4 and .gif (${tl.duration.toFixed(1)}s)`)
