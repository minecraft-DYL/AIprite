import { execFileSync } from "node:child_process"
import { readFileSync, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const FF = "D:/prom/ffmpeg-master-latest-win64-gpl-shared/bin/ffmpeg.exe"
const W = 320
const tmp = mkdtempSync(join(tmpdir(), "crop-"))
function raw(f) {
  const out = join(tmp, `f${f}.raw`)
  execFileSync(FF, ["-y", "-v", "error", "-i", `output/frames/f_${String(f).padStart(4, "0")}.png`, "-f", "rawvideo", "-pix_fmt", "rgb24", out])
  return readFileSync(out)
}
const steps = [" ", "·", ":", "-", "=", "+", "*", "#", "%", "@"]
const [f, x0, y0, x1, y1, sx, sy] = process.argv.slice(2).map(Number)
const b = raw(f)
for (let y = y0; y <= y1; y += sy) {
  let row = ""
  for (let x = x0; x <= x1; x += sx) {
    let s = 0, c = 0
    for (let dy = 0; dy < sy; dy++) for (let dx = 0; dx < sx; dx++) {
      const i = ((y + dy) * W + (x + dx)) * 3
      s += b[i] + b[i + 1] + b[i + 2]; c++
    }
    row += steps[Math.min(9, Math.floor(s / c / 3 / 26))]
  }
  console.log(row)
}
rmSync(tmp, { recursive: true, force: true })
