// Pixel assertions for the round-3 review fixes (run from the project root).
import { execFileSync } from "node:child_process"
import { readFileSync, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const FF = "D:/prom/ffmpeg-master-latest-win64-gpl-shared/bin/ffmpeg.exe"
const W = 320
const tmp = mkdtempSync(join(tmpdir(), "fix-"))
function raw(f) {
  const out = join(tmp, `f${f}.raw`)
  execFileSync(FF, ["-y", "-v", "error", "-i", `output/frames/f_${String(f).padStart(4, "0")}.png`, "-f", "rawvideo", "-pix_fmt", "rgb24", out])
  return readFileSync(out)
}
const px = (b, x, y) => { const i = (y * W + x) * 3; return b[i] + b[i + 1] + b[i + 2] }
function ink(b, x0, y0, x1, y1, th = 300) {
  let n = 0, minx = 999, maxx = -1, miny = 999, maxy = -1
  for (let y = Math.max(0, y0); y <= Math.min(179, y1); y++) for (let x = Math.max(0, x0); x <= Math.min(W - 1, x1); x++) {
    if (px(b, x, y) > th) { n++; if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y }
  }
  return n ? { n, x0: minx, x1: maxx, y0: miny, y1: maxy } : { n: 0 }
}
let fails = 0
function check(name, ok, detail) {
  if (!ok) fails++
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}  ${detail}`)
}

// 1. bomb title deleted: f293 (bomb local 1.5s) top band must be empty
{
  const r = ink(raw(293), 30, 12, 290, 40)
  check("bomb title removed", r.n === 0, `ink=${r.n}`)
}

// 2. motivation P1 (f228): dim line y62-80, gap 81-89 empty, big line y90-126
{
  const b = raw(228)
  const l1 = ink(b, 20, 60, 300, 82, 260)   // dim colour sums ~300
  const gap = ink(b, 20, 84, 300, 89, 300)
  const l2 = ink(b, 20, 90, 300, 126)
  check("P1 no overlap", gap.n === 0, `gap ink=${gap.n}`)
  const c = l1.n ? (l1.x0 + l1.x1) / 2 : -1
  check("P1 line1 centred", Math.abs(c - 160) <= 4, `centre=${c.toFixed(1)}`)
  check("P1 line2 present", l2.n > 150, `ink=${l2.n}`)
}

// 3. motivation P3 (f262): three lines, gaps empty, block centred
{
  const b = raw(262)
  const g1 = ink(b, 10, 89, 310, 91)
  const g2 = ink(b, 10, 141, 310, 147)
  const l1 = ink(b, 10, 40, 310, 88)
  const l2 = ink(b, 10, 92, 310, 140)
  const l3 = ink(b, 10, 148, 310, 166)
  check("P3 gap1 empty", g1.n === 0, `ink=${g1.n}`)
  check("P3 gap2 empty", g2.n === 0, `ink=${g2.n}`)
  const c = l1.n ? (l1.x0 + l1.x1) / 2 : -1
  check("P3 line1 centred", Math.abs(c - 160) <= 4, `centre=${c.toFixed(1)} x${l1.x0}-${l1.x1}`)
  check("P3 line3 present", l3.n > 60, `ink=${l3.n}`)
}

// 4. limits (f428): title y28-60, gap 61-65 empty, dim line y66-82
{
  const b = raw(428)
  const gap = ink(b, 20, 61, 300, 65)
  const dim = ink(b, 20, 66, 300, 82, 260)
  check("limits no overlap", gap.n === 0, `gap ink=${gap.n}`)
  check("limits dim line present", dim.n > 80, `ink=${dim.n}`)
}

// 5. chips (f357): nothing below the boxes (text stays inside y<=121)
//    band tolerates a few px of explosion debris (2x2 particles linger after the boom)
{
  const b = raw(357)
  const below = ink(b, 30, 123, 300, 132)
  check("chips text inside boxes", below.n <= 8, `below-box ink=${below.n}`)
}

// 6. play triangle centred (f661/f670/f679): identical bbox, optical centre right of pcx
{
  for (const f of [661, 670, 679]) {
    const b = raw(f)
    const tri = ink(b, 250, 62, 268, 80, 600)
    if (tri.n === 0) { check(`play tri f${f}`, false, "no ink"); continue }
    const cx = (tri.x0 + tri.x1) / 2, cy = (tri.y0 + tri.y1) / 2
    check(`play tri f${f} centred`, cx >= 258 && cx <= 262 && Math.abs(cy - 71) <= 1.5,
      `bbox x${tri.x0}-${tri.x1} y${tri.y0}-${tri.y1} centre=${cx.toFixed(1)},${cy.toFixed(1)}`)
  }
}

// 7. opening tagline present (f36, t=2.33: AI 画像素画 · 开源插件, dim colour)
{
  const r = ink(raw(36), 30, 94, 290, 130, 200)
  check("opening tagline rendered", r.n > 120, `ink=${r.n}`)
}

// 8. timeline label TRANSFORMER rendered fully at f190
{
  const r = ink(raw(190), 100, 112, 190, 130, 380)
  check("timeline TRANSFORMER", r.n > 60 && r.x1 - r.x0 > 55, `ink=${r.n} w=${r.x1 - r.x0 + 1}`)
}

console.log(fails === 0 ? "\nALL PASS" : `\n${fails} FAIL`)
rmSync(tmp, { recursive: true, force: true })
process.exit(fails === 0 ? 0 : 1)
