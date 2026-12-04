import { execFileSync } from "node:child_process"
import { readFileSync, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const FF = "D:/prom/ffmpeg-master-latest-win64-gpl-shared/bin/ffmpeg.exe"
const W = 320, H = 180
const dir = process.argv[2] || "output/frames"
const frames = process.argv.slice(3).map(Number)
const tmp = mkdtempSync(join(tmpdir(), "insp-"))
const chars = " .:-=+*#%@"

function raw(f) {
  const out = join(tmp, `f${f}.raw`)
  execFileSync(FF, ["-y", "-v", "error", "-i", `output/frames/f_${String(f).padStart(4, "0")}.png`, "-f", "rawvideo", "-pix_fmt", "rgb24", out])
  return readFileSync(out)
}

function ink(buf, x0, y0, x1, y1, th = 300) {
  let n = 0, minx = 999, maxx = -1, miny = 999, maxy = -1
  for (let y = Math.max(0, y0); y <= Math.min(H - 1, y1); y++) {
    for (let x = Math.max(0, x0); x <= Math.min(W - 1, x1); x++) {
      const i = (y * W + x) * 3
      if (buf[i] + buf[i + 1] + buf[i + 2] > th) {
        n++; if (x < minx) minx = x; if (x > maxx) maxx = x
        if (y < miny) miny = y; if (y > maxy) maxy = y
      }
    }
  }
  return n ? { n, x0: minx, x1: maxx, y0: miny, y1: maxy } : { n: 0 }
}

for (const f of frames) {
  const buf = raw(f)
  console.log(`\n=== frame ${f} (t=${(f - 1) / 15}s) ===`)
  for (let y = 0; y < H; y += 4) {
    let row = ""
    for (let x = 0; x < W; x += 4) {
      let s = 0, c = 0
      for (let dy = 0; dy < 4; dy++) for (let dx = 0; dx < 4; dx++) {
        const i = ((y + dy) * W + (x + dx)) * 3
        s += buf[i] + buf[i + 1] + buf[i + 2]; c++
      }
      const v = s / c / 3
      row += chars[Math.min(9, Math.floor(v / 26))]
    }
    console.log(row)
  }
}
rmSync(tmp, { recursive: true, force: true })
