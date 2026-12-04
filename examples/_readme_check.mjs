import { execFileSync } from "node:child_process"
import { readFileSync } from "node:fs"

function report(name, buf) {
  const s = buf.toString("utf8")
  const bad = [...s].filter((c) => c === "\uFFFD").length
  const has68 = s.includes("68 秒")
  const has74 = s.includes("74 秒")
  console.log(`${name}: bytes=${buf.length} replacementChars=${bad} has68秒=${has68} has74秒=${has74}`)
  const lines = s.split(/\r?\n/)
  for (const i of [2, 5, 6, 8, 44, 45, 51, 52, 58, 61]) {
    if (lines[i] !== undefined) console.log(`  L${i + 1}: ${lines[i].slice(0, 90)}`)
  }
}
report("WORKING", readFileSync("README.md"))
const head = execFileSync("git", ["show", "HEAD:README.md"], { maxBuffer: 10 * 1024 * 1024 })
report("HEAD", head)
