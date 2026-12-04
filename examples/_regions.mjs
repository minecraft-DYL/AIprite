import { execFileSync } from "node:child_process"
import { readFileSync, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const FF = "D:/prom/ffmpeg-master-latest-win64-gpl-shared/bin/ffmpeg.exe"
const W = 320, H = 180
const tmp = mkdtempSync(join(tmpdir(), "reg-"))

function raw(f) {
  const out = join(tmp, `f${f}.raw`)
  execFileSync(FF, ["-y", "-v", "error", "-i", `output/frames/f_${String(f).padStart(4, "0")}.png`, "-f", "rawvideo", "-pix_fmt", "rgb24", out])
  return readFileSync(out)
}
function ink(buf, x0, y0, x1, y1, th = 300) {
  let n = 0, minx = 999, maxx = -1, miny = 999, maxy = -1
  for (let y = Math.max(0, y0); y <= Math.min(H - 1, y1); y++) for (let x = Math.max(0, x0); x <= Math.min(W - 1, x1); x++) {
    const i = (y * W + x) * 3
    if (buf[i] + buf[i + 1] + buf[i + 2] > th) { n++; if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y }
  }
  return n ? { n, x0: minx, x1: maxx, y0: miny, y1: maxy } : { n: 0 }
}
const fmt = (r) => r.n ? `${String(r.n).padStart(4)}px  x${r.x0}-${r.x1} y${r.y0}-${r.y1}  (w${r.x1 - r.x0 + 1} h${r.y1 - r.y0 + 1})` : "0"

const spec = [
  [121, "caption @ t=8.0", 60, 140, 275, 168],
  [155, "caption @ t=10.3", 60, 140, 275, 168],
  [185, "caption @ t=12.3 (fish gone)", 60, 140, 275, 168],
  [700, "board title", 100, 4, 220, 40],
  [700, "box1 提示词 inner", 27, 53, 85, 69],
  [740, "box2 智能体 inner", 107, 53, 165, 69],
  [740, "box3 ASEPRITE.RUN inner", 187, 53, 269, 69],
  [800, "box4 自检 inner", 199, 107, 257, 123],
  [800, "box5 交付 inner", 107, 107, 165, 123],
  [800, "loop label", 60, 140, 285, 160],
  [900, "video title", 60, 8, 260, 36],
  [950, "video caption", 40, 142, 285, 164],
  [1040, "end 开源", 100, 30, 220, 70],
  [1040, "end url1", 20, 74, 300, 90],
  [1070, "end url2", 10, 96, 310, 112],
  [1100, "end tagline", 60, 118, 260, 140],
]
const cache = new Map()
for (const [f, label, x0, y0, x1, y1] of spec) {
  if (!cache.has(f)) cache.set(f, raw(f))
  console.log(`f${String(f).padStart(4, "0")} ${label.padEnd(34)} ${fmt(ink(cache.get(f), x0, y0, x1, y1))}`)
}
rmSync(tmp, { recursive: true, force: true })
