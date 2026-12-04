import { readFileSync } from "node:fs"
const src = readFileSync(new URL("./aiprite_glyphs.lua", import.meta.url), "utf8")
const G = {}
for (const m of src.matchAll(/G\[(\d+)\] = \{ w = 16, h = 16, r = \{([\s\S]*?)\} \}/g)) {
  G[Number(m[1])] = [...m[2].matchAll(/"([01]+)"/g)].map((x) => x[1])
}
const phrase = process.argv[2] || "提示词智能体自检"
const glyphs = [...phrase].map((c) => G[c.codePointAt(0)])
console.log("glyphs:", glyphs.length, "missing:", [...phrase].filter((c) => !G[c.codePointAt(0)]).join("") || "none")
for (let y = 0; y < 16; y++) {
  console.log(glyphs.map((g) => (g ? g[y].replaceAll("0", "·").replaceAll("1", "█") : "?")).join(" "))
}
