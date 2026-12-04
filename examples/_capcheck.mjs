import { execFileSync } from "node:child_process"
import { readFileSync, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const FF = "D:/prom/ffmpeg-master-latest-win64-gpl-shared/bin/ffmpeg.exe"
const W = 320
const tmp = mkdtempSync(join(tmpdir(), "cap-"))
function raw(f) {
  const out = join(tmp, `f${f}.raw`)
  execFileSync(FF, ["-y", "-v", "error", "-i", `output/frames/f_${String(f).padStart(4, "0")}.png`, "-f", "rawvideo", "-pix_fmt", "rgb24", out])
  return readFileSync(out)
}
const px = (b, x, y) => { const i = (y * W + x) * 3; return [b[i], b[i + 1], b[i + 2]] }

function captionCells(b) {
  const cells = []
  for (let i = 0; i < 10; i++) {
    const cx = 75 + i * 17
    let n = 0
    for (let y = 150; y <= 165; y++) for (let x = cx; x < cx + 16; x++) {
      const [r, g, bl] = px(b, x, y)
      if (r + g + bl > 420 && bl > 150) n++
    }
    cells.push(n)
  }
  return cells
}

function orangeBox(b) {
  let n = 0, minx = 999, maxx = -1, miny = 999, maxy = -1
  for (let y = 90; y < 165; y++) for (let x = 0; x < W; x++) {
    const [r, g, bl] = px(b, x, y)
    if (r > 180 && g > 80 && g < 200 && bl < 120) { n++; if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y }
  }
  return { n, x0: minx, x1: maxx, y0: miny, y1: maxy }
}

for (const f of [106, 121, 140, 155, 170, 185]) {
  const b = raw(f)
  const cells = captionCells(b)
  const ob = orangeBox(b)
  console.log(`f${f} t=${((f - 1) / 15).toFixed(2)}  chars=${cells.map((c) => (c > 0 ? "#" : ".")).join("")}  fish x${ob.x0}-${ob.x1} y${ob.y0}-${ob.y1} (${ob.n}px)`)
}

function inkBox(b, x0, y0, x1, y1, th = 380) {
  let n = 0, minx = 999, maxx = -1, miny = 999, maxy = -1
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
    const [r, g, bl] = px(b, x, y)
    if (r + g + bl > th) { n++; if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y }
  }
  return n ? `x${minx}-${maxx} y${miny}-${maxy} (${n}px)` : "none"
}

console.log("\nboard title 18..32:", inkBox(raw(700), 100, 18, 220, 32, 300))
console.log("board subtitle 35..48:", inkBox(raw(700), 40, 35, 280, 48, 300))
console.log("loop label f830:", inkBox(raw(830), 60, 143, 290, 159, 300))
console.log("deliver tick f830:", inkBox(raw(830), 154, 105, 168, 122, 200))
console.log("deliver tick f800:", inkBox(raw(800), 154, 105, 168, 122, 200))
console.log("end 开源 f1050:", inkBox(raw(1050), 100, 30, 220, 68, 300))
console.log("end url1 f1050:", inkBox(raw(1050), 20, 74, 300, 90, 300))
rmSync(tmp, { recursive: true, force: true })
