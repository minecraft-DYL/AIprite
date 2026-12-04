import { execFileSync } from "node:child_process"
import { readFileSync, mkdtempSync, rmSync, writeFileSync, mkdirSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const FF = "D:/prom/ffmpeg-master-latest-win64-gpl-shared/bin/ffmpeg.exe"
const W = 320, H = 180
const tmp = mkdtempSync(join(tmpdir(), "rev-"))
mkdirSync("output/review", { recursive: true })
const chars = " .:-=+*#%@"

function raw(f) {
  const out = join(tmp, `f${f}.raw`)
  execFileSync(FF, ["-y", "-v", "error", "-i", `output/frames/f_${String(f).padStart(4, "0")}.png`, "-f", "rawvideo", "-pix_fmt", "rgb24", out])
  return readFileSync(out)
}
function ink(b, x0, y0, x1, y1, th = 330) {
  let n = 0, minx = 999, maxx = -1, miny = 999, maxy = -1
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
    const i = (y * W + x) * 3
    if (b[i] + b[i + 1] + b[i + 2] > th) { n++; if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y }
  }
  return n ? `${n}px x${minx}-${maxx} y${miny}-${maxy}` : "none"
}

const shots = [
  [60, "opening: split screen + AIPRITE logo"],
  [91, "opening: white plate"],
  [121, "ocean: fish has written ~3 chars"],
  [155, "ocean: fish has written ~9 chars"],
  [196, "timeline start"],
  [256, "timeline milestones"],
  [316, "motivation 1 (如果这样的插件存在 / 我们会做得更好)"],
  [391, "bomb countdown"],
  [436, "after explosion"],
  [481, "what it is (chips 自然语言/视觉LLM/像素画)"],
  [571, "limits: 像素素材 / 照片级 不是这个"],
  [631, "limits: alternatives"],
  [691, "workflow: first boxes"],
  [751, "workflow: all boxes + arrows"],
  [841, "workflow: loop + 交付 tick"],
  [901, "video: first two cards"],
  [961, "video: three cards + caption"],
  [1036, "ending: 开源 + url1 typing"],
  [1096, "ending: both urls + tagline"],
]

const lines = []
for (const [f, label] of shots) {
  const b = raw(f)
  const t = ((f - 1) / 15).toFixed(2)
  lines.push(`\n===== frame ${f}  t=${t}s  ${label} =====`)
  for (let y = 0; y < H; y += 4) {
    let row = ""
    for (let x = 0; x < W; x += 4) {
      let s = 0, c = 0
      for (let dy = 0; dy < 4; dy++) for (let dx = 0; dx < 4; dx++) {
        const i = ((y + dy) * W + (x + dx)) * 3
        s += b[i] + b[i + 1] + b[i + 2]; c++
      }
      row += chars[Math.min(9, Math.floor(s / c / 3 / 26))]
    }
    lines.push(row)
  }
}

// focused text-region checks
const boxes = [
  [121, "ocean caption cells", 60, 140, 250, 166],
  [691, "board title", 60, 15, 260, 33],
  [751, "box1 提示词", 26, 52, 87, 70],
  [751, "box2 智能体", 106, 52, 166, 70],
  [751, "box3 ASEPRITE.RUN", 186, 52, 271, 70],
  [841, "box4 自检", 198, 106, 259, 124],
  [841, "box5 交付", 106, 106, 166, 124],
  [841, "loop label", 60, 143, 290, 159],
  [961, "video caption", 40, 144, 285, 164],
  [1096, "url1", 20, 76, 300, 90],
  [1096, "url2", 20, 98, 300, 112],
  [1096, "tagline", 60, 120, 260, 140],
]
lines.push("\n===== text region ink coverage =====")
const cache = new Map()
for (const [f, label, x0, y0, x1, y1] of boxes) {
  if (!cache.has(f)) cache.set(f, raw(f))
  lines.push(`f${String(f).padStart(4, "0")} ${label.padEnd(22)} ${ink(cache.get(f), x0, y0, x1, y1)}`)
}
writeFileSync("output/review/keyframes.txt", lines.join("\n") + "\n")
console.log("wrote output/review/keyframes.txt", lines.length, "lines")
rmSync(tmp, { recursive: true, force: true })
