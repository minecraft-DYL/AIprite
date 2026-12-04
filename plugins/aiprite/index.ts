// aiprite - OpenCode plugin that drives Aseprite DIRECTLY through its CLI.
// No Aseprite extension needed: every tool runs `aseprite.exe -b --script`
// with generated Lua, which exposes the FULL Aseprite Lua API (sprites,
// layers, frames, palettes, color modes, export, app.command escape hatch).
// Survives Aseprite updates: nothing is installed inside the Aseprite folder.
//
// Configuration (opencode.json):
//   {
//     "plugins": [{
//       "package": "./plugins/aiprite",
//       "options": {
//         "output_dir": "D:/art/output",   // where sprites/previews/exports go
//         "aseprite_path": "D:/Aseprite/aseprite.exe"  // optional override
//       }
//     }]
//   }
import { execFile } from "node:child_process"
import { promises as fs } from "node:fs"
import os from "node:os"
import path from "node:path"

// ---------------------------------------------------------------- config ----

const APPDATA = process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming")
const CFG_DIR = path.join(APPDATA, "Aseprite", "AIprite")
const CFG_FILE = path.join(CFG_DIR, "opencode.json")
const DEFAULT_OUTPUT = path.join(CFG_DIR, "workspace")
const KNOWN_PATHS = [
  "D:\\软件2\\Aseprite\\aseprite.exe",
  "C:\\Program Files\\Aseprite\\aseprite.exe",
]

interface ResolvedConfig {
  outputDir: string
  asepritePath?: string
  maxOutputChars: number // cap tool output so huge prints don't burn tokens
  source: string // where the settings came from, for the status tool
}

let config: ResolvedConfig = { outputDir: DEFAULT_OUTPUT, maxOutputChars: 4000, source: "default" }
let cachedExe: string | null = null

function expandPath(p: string): string {
  let s = String(p || "").trim()
  if (!s) return ""
  if (s === "~" || s.startsWith("~/") || s.startsWith("~\\")) {
    s = path.join(os.homedir(), s.slice(1).replace(/^[\\/]/, ""))
  }
  // expand %VAR% on Windows
  s = s.replace(/%([^%]+)%/g, (_, name) => process.env[name] ?? `%${name}%`)
  return path.isAbsolute(s) ? s : path.resolve(CFG_DIR, s)
}

async function loadConfig(options: any): Promise<ResolvedConfig> {
  let outputDir = DEFAULT_OUTPUT
  let asepritePath: string | undefined
  let maxOutputChars = 4000
  let source = "default"

  // 1) file config (works even when the plugin has no options block)
  try {
    const cfg = JSON.parse(await fs.readFile(CFG_FILE, "utf8"))
    if (typeof cfg.output_dir === "string" && cfg.output_dir.trim()) {
      outputDir = expandPath(cfg.output_dir)
      source = CFG_FILE
    }
    if (typeof cfg.aseprite_path === "string" && cfg.aseprite_path.trim()) {
      asepritePath = expandPath(cfg.aseprite_path)
    }
    if (Number(cfg.max_output_chars) > 0) maxOutputChars = Math.floor(Number(cfg.max_output_chars))
  } catch {}

  // 2) plugin options from opencode.json (highest priority)
  if (options && typeof options === "object") {
    if (typeof options.output_dir === "string" && options.output_dir.trim()) {
      outputDir = expandPath(options.output_dir)
      source = "opencode.json plugins[].options"
    }
    if (typeof options.aseprite_path === "string" && options.aseprite_path.trim()) {
      asepritePath = expandPath(options.aseprite_path)
    }
    if (Number(options.max_output_chars) > 0) {
      maxOutputChars = Math.floor(Number(options.max_output_chars))
    }
  }

  return { outputDir, asepritePath, maxOutputChars, source }
}

async function exists(p: string): Promise<boolean> {
  try {
    await fs.access(p)
    return true
  } catch {
    return false
  }
}

async function findAseprite(): Promise<string> {
  if (cachedExe && (await exists(cachedExe))) return cachedExe
  if (config.asepritePath && (await exists(config.asepritePath))) {
    cachedExe = config.asepritePath
    return cachedExe
  }
  for (const p of KNOWN_PATHS) {
    if (await exists(p)) {
      cachedExe = p
      return p
    }
  }
  // last resort: scan drive roots one level deep (D:\*\Aseprite\aseprite.exe)
  for (const drive of ["C:", "D:", "E:"]) {
    try {
      for (const entry of await fs.readdir(drive + "\\", { withFileTypes: true })) {
        if (!entry.isDirectory()) continue
        const p = path.join(drive, entry.name, "Aseprite", "aseprite.exe")
        if (await exists(p)) {
          cachedExe = p
          return p
        }
      }
    } catch {}
  }
  throw new Error(
    `aseprite.exe not found. Set plugins[].options.aseprite_path in opencode.json or ` +
      `put {"aseprite_path":"..."} in ${CFG_FILE}`,
  )
}

function runProcess(
  exe: string,
  args: string[],
  timeoutMs: number,
): Promise<{ code: number; stdout: string; stderr: string }> {
  return new Promise((resolve) => {
    execFile(
      exe,
      args,
      {
        timeout: timeoutMs,
        maxBuffer: 16 * 1024 * 1024,
        windowsHide: true,
        // Lua scripts read these so they never have to hardcode a path
        env: {
          ...process.env,
          AIPRITE_OUTPUT_DIR: config.outputDir,
          AIPRITE_CONFIG_DIR: CFG_DIR,
        },
      },
      (err, stdout, stderr) => {
        const code = err && typeof (err as any).code === "number" ? (err as any).code : err ? 1 : 0
        resolve({ code: code as number, stdout: String(stdout || ""), stderr: String(stderr || "") })
      },
    )
  })
}

// Aseprite on Windows reads environment variables through the ANSI codepage,
// so a non-ASCII AIPRITE_OUTPUT_DIR arrives in Lua as mojibake. Inject the real
// UTF-8 path as a Lua global (and patch os.getenv for backwards compatibility).
function luaPrelude(): string {
  const out = config.outputDir.replace(/\\/g, "/").replace(/"/g, '\\"')
  const cfg = CFG_DIR.replace(/\\/g, "/").replace(/"/g, '\\"')
  return `AIPRITE_OUTPUT_DIR = "${out}"
AIPRITE_CONFIG_DIR = "${cfg}"
AIPRITE_SCRIPT_DIR = "${out}"
do
  local _getenv = os.getenv
  os.getenv = function(n)
    if n == "AIPRITE_OUTPUT_DIR" then return AIPRITE_OUTPUT_DIR end
    if n == "AIPRITE_CONFIG_DIR" then return AIPRITE_CONFIG_DIR end
    return _getenv(n)
  end
end
`
}

async function runLua(script: string, timeoutMs: number): Promise<{ code: number; output: string }> {
  const exe = await findAseprite()
  const workDir = config.outputDir
  await fs.mkdir(workDir, { recursive: true })
  const file = path.join(workDir, `script_${Date.now()}_${Math.floor(Math.random() * 1e6)}.lua`)
  // BOM-free UTF-8
  await fs.writeFile(file, luaPrelude() + script, "utf8")
  try {
    const r = await runProcess(exe, ["-b", "--script", file], timeoutMs)
    const output = [r.stdout, r.stderr].filter((s) => s.trim()).join("\n").trim() || "(no output)"
    const capped =
      output.length > config.maxOutputChars
        ? output.slice(0, config.maxOutputChars) +
          `\n... [truncated ${output.length - config.maxOutputChars} chars — print less next time]`
        : output
    return { code: r.code, output: capped }
  } catch (e: any) {
    const msg = String(e?.message || e)
    return { code: -1, output: msg.includes("timeout") ? "ERROR: script timed out" : "ERROR: " + msg }
  } finally {
    fs.unlink(file).catch(() => {})
  }
}

// ------------------------------------------------------- reference helpers ----

// Lua that flattens the first frame of an image into `img` (RGB) and prints a
// size/palette/ASCII-grid report. Shared by analyze / pixelize / compare so the
// model always "sees" references the same way: chars 1-9A-F map to PALETTE lines.
function flattenAndReportLua(
  fileExpr: string,
  maxCols: number,
  nColors: number,
  tag: string,
  extra = "",
): string {
  return `
do
  local SRC = ${fileExpr}
  local MAXCOLS, NC = ${maxCols}, ${nColors}
  local s = app.open(SRC)
  local img = Image(s.width, s.height, ColorMode.RGB)
  for _, layer in ipairs(s.layers) do
    if layer.isVisible then
      local cel = layer:cel(1)
      if cel and cel.image then img:drawImage(cel.image, cel.position.x, cel.position.y, layer.opacity) end
    end
  end
  local w, h = img.width, img.height
  local pc = app.pixelColor
  -- 1) colour census on a 5-bit-per-channel grid (32768 buckets)
  local step = math.max(1, math.floor(math.sqrt(w * h / 60000)))
  local buckets, total = {}, 0
  for y = 0, h - 1, step do
    for x = 0, w - 1, step do
      local c = img:getPixel(x, y)
      if pc.rgbaA(c) >= 128 then
        local key = math.floor(pc.rgbaR(c) / 8) * 1024 + math.floor(pc.rgbaG(c) / 8) * 32 + math.floor(pc.rgbaB(c) / 8)
        buckets[key] = (buckets[key] or 0) + 1
        total = total + 1
      end
    end
  end
  local top = {}
  for _ = 1, math.min(NC, 16) do
    local bk, bc = nil, -1
    for k, n in pairs(buckets) do if n > bc then bk, bc = k, n end end
    if not bk then break end
    buckets[bk] = nil
    top[#top + 1] = {
      r = math.floor(bk / 1024) * 8 + 4,
      g = math.floor(bk % 1024 / 32) * 8 + 4,
      b = bk % 32 * 8 + 4,
      n = bc,
    }
  end
  local function nearest(r, g, b)
    local best, bd = 1, 1e9
    for i, p in ipairs(top) do
      local d = (r - p.r) * (r - p.r) + (g - p.g) * (g - p.g) + (b - p.b) * (b - p.b)
      if d < bd then bd, best = d, i end
    end
    return best
  end
  local CH = "123456789ABCDEF"
  local function hex(p) return string.format("%02X%02X%02X", p.r, p.g, p.b) end
  print(("%s SIZE %dx%d colors~%d sampleStep=%d"):format(${JSON.stringify(tag)}, w, h, #top, step))
  local pal = {}
  for i, p in ipairs(top) do
    pal[#pal + 1] = CH:sub(i, i) .. "=" .. hex(p) .. " " .. math.floor(p.n * 100 / math.max(1, total)) .. "%"
  end
  print(("%s PALETTE %s"):format(${JSON.stringify(tag)}, table.concat(pal, " ")))
  -- 2) ASCII grid: average colour per cell -> nearest palette char
  local cols = math.min(MAXCOLS, w)
  local rows = math.max(1, math.min(60, math.floor(h * cols / w + 0.5)))
  local acc, n = {}, {}
  for i = 1, cols * rows do acc[i] = { 0, 0, 0 } n[i] = 0 end
  for y = 0, h - 1 do
    local gy = math.min(rows - 1, math.floor(y * rows / h))
    local rowOff = gy * cols
    for x = 0, w - 1 do
      local gx = math.min(cols - 1, math.floor(x * cols / w))
      local i = rowOff + gx + 1
      local c = img:getPixel(x, y)
      if pc.rgbaA(c) >= 128 then
        local a = acc[i]
        a[1] = a[1] + pc.rgbaR(c) a[2] = a[2] + pc.rgbaG(c) a[3] = a[3] + pc.rgbaB(c)
        n[i] = n[i] + 1
      end
    end
  end
  print(("%s GRID %dx%d"):format(${JSON.stringify(tag)}, cols, rows))
  for gy = 0, rows - 1 do
    local line = {}
    for gx = 0, cols - 1 do
      local i = gy * cols + gx + 1
      if n[i] == 0 then line[#line + 1] = "."
      else
        local a = acc[i]
        local idx = nearest(a[1] / n[i], a[2] / n[i], a[3] / n[i])
        line[#line + 1] = CH:sub(idx, idx)
      end
    end
    print(table.concat(line))
  end
  ${extra}
  s:close()
end
`
}

// ---------------------------------------------------------------- plugin ----

export default {
  id: "aiprite",
  async setup(ctx: any) {
    config = await loadConfig(ctx.options)

    ctx.tool.transform((editor: any) => {
      editor.namespace({
        name: "aseprite",
        description:
          "Direct control of Aseprite through its CLI (headless batch Lua). Survives Aseprite updates - no extension installed.",
      })

      // -- run: arbitrary Lua, the escape hatch that covers everything ------
      editor.add({
        name: "run",
        description:
          "Run Lua code inside Aseprite (headless batch mode, full Lua API). " +
          "Examples: new Sprite(64,64), Image ops, drawPixel/drawImage, layers, frames, tags, " +
          "palettes, color modes, resize, saveCopyAs, app.command.* for ANY built-in command, " +
          "print() for output. " +
          `The output directory is available in Lua as os.getenv("AIPRITE_OUTPUT_DIR") (currently ${config.outputDir}).`,
        input: {
          type: "object",
          properties: {
            script: { type: "string", description: "Lua source code to execute" },
            timeout_ms: { type: "integer", description: "default 60000" },
          },
          required: ["script"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const { code, output } = await runLua(
            String(input.script || ""),
            Number(input.timeout_ms) > 0 ? Number(input.timeout_ms) : 60000,
          )
          return {
            content: (code === 0 ? "" : `exit=${code}\n`) + output,
          }
        },
      })

      // -- preview: export a sprite file as PNG so the model can LOOK at it --
      editor.add({
        name: "preview",
        description:
          "Export a .aseprite/.png/.gif sprite file to a PNG preview and return the PNG path " +
          "(read that path with the read tool to SEE the artwork).",
        input: {
          type: "object",
          properties: {
            file: { type: "string", description: "path to the sprite file" },
            max_side: { type: "integer", description: "downscale so max(w,h) <= this (default 512)" },
            frame: { type: "integer", description: "which frame to preview (default 1)" },
          },
          required: ["file"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const file = String(input.file || "")
          const maxSide = Number(input.max_side) > 0 ? Number(input.max_side) : 512
          const frame = Number(input.frame) > 0 ? Math.floor(Number(input.frame)) : 1
          if (!(await exists(file))) return { content: "ERROR: file not found: " + file }
          await fs.mkdir(config.outputDir, { recursive: true })
          const png = path.join(
            config.outputDir,
            path.basename(file).replace(/\.[^.]+$/, "") + `_preview_${Date.now() % 100000}.png`,
          )
          // Always flatten one frame into a single PNG. saveCopyAs on an animated
          // sprite writes one file PER FRAME (f_0001.png, ...), which floods the dir.
          const lua = `
local s = app.open(${JSON.stringify(file)})
app.refresh()
local f = math.min(${frame}, #s.frames)
local img = Image(s.width, s.height, s.colorMode)
for _, layer in ipairs(s.layers) do
  if layer.isVisible then
    local cel = layer:cel(f)
    if cel and cel.image then img:drawImage(cel.image, cel.position.x, cel.position.y, layer.opacity) end
  end
end
local w, h = img.width, img.height
if math.max(w, h) > ${maxSide} then
  local scale = ${maxSide} / math.max(w, h)
  img:resize(math.max(1, math.floor(w * scale + 0.5)), math.max(1, math.floor(h * scale + 0.5)))
  w, h = img.width, img.height
end
img:saveAs(${JSON.stringify(png)})
if not app.fs.isFile(${JSON.stringify(png)}) then
  app.refresh()
  img:saveAs(${JSON.stringify(png)})
end
print("PREVIEW " .. ${JSON.stringify(png)} .. " " .. w .. "x" .. h .. " frame=" .. f .. "/" .. #s.frames .. " layers=" .. #s.layers)
s:close()
`
          const { code, output } = await runLua(lua, 60000)
          if (await exists(png)) {
            const meta = output.split("\n").find((l) => l.startsWith("PREVIEW ")) || ""
            const dims = meta.replace(/^PREVIEW\s+\S+\s*/, "").trim()
            return { content: `PNG: ${png}${dims ? " | " + dims : ""}` }
          }
          return { content: `ERROR: preview failed (exit=${code})\n${output}` }
        },
      })

      // -- open: show a file in the Aseprite GUI ----------------------------
      editor.add({
        name: "open",
        description: "Open a sprite file in the Aseprite GUI (visible editor window).",
        input: {
          type: "object",
          properties: { file: { type: "string", description: "sprite file path" } },
          required: ["file"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const file = String(input.file || "")
          if (!(await exists(file))) return { content: "ERROR: file not found: " + file }
          const exe = await findAseprite()
          runProcess(exe, [file], 15000) // detached, don't wait
          return { content: "opened in Aseprite GUI: " + file }
        },
      })

      // -- status -----------------------------------------------------------
      editor.add({
        name: "status",
        description: "Show the Aseprite exe path, version, and the configured output directory.",
        input: { type: "object", properties: {}, additionalProperties: false },
        options: { namespace: "aseprite", codemode: true },
        execute: async () => {
          const exe = await findAseprite()
          const r = await runProcess(exe, ["--version"], 15000)
          return {
            content: [
              `aseprite: ${exe}`,
              `${r.stdout.trim() || r.stderr.trim()}`,
              `output_dir: ${config.outputDir}`,
              `max_output_chars: ${config.maxOutputChars}`,
              `settings from: ${config.source}`,
              `config file: ${CFG_FILE}`,
            ].join("\n"),
          }
        },
      })

      // -- analyze: read a reference image the way the model can understand --
      editor.add({
        name: "analyze",
        description:
          "Analyze a reference image so the model can IMITATE it: dominant palette (hex + share) " +
          "and an ASCII pixel grid (chars 1-9A-F = palette entries, . = transparent). " +
          "Use before drawing anything the user gave as reference, or after aseprite.fetch.",
        input: {
          type: "object",
          properties: {
            file: { type: "string", description: "path to a png/gif/jpg/webp reference image" },
            max_cols: { type: "integer", description: "ASCII grid width, default 40 (max 60)" },
            colors: { type: "integer", description: "palette size to extract, default 16 (max 16)" },
          },
          required: ["file"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const file = String(input.file || "")
          if (!(await exists(file))) return { content: "ERROR: file not found: " + file }
          const maxCols = Math.min(60, Math.max(8, Number(input.max_cols) > 0 ? Math.floor(Number(input.max_cols)) : 40))
          const colors = Math.min(16, Math.max(2, Number(input.colors) > 0 ? Math.floor(Number(input.colors)) : 16))
          const { code, output } = await runLua(flattenAndReportLua(JSON.stringify(file), maxCols, colors, "REF"), 120000)
          return { content: (code === 0 ? "" : `exit=${code}\n`) + output }
        },
      })

      // -- pixelize: turn ANY image into a limited-palette pixel draft --------
      editor.add({
        name: "pixelize",
        description:
          "Downsample any image (photo / big art / screenshot) to a small limited-palette pixel-art " +
          "draft: nearest-palette quantization at target size, saved as PNG, plus the same " +
          "palette+ASCII report as analyze. Use it as the base layer, then redraw/refine on top.",
        input: {
          type: "object",
          properties: {
            file: { type: "string", description: "path to the source image" },
            width: { type: "integer", description: "target width in pixels, default 48 (max 256)" },
            height: { type: "integer", description: "target height; default: keep aspect ratio" },
            colors: { type: "integer", description: "palette size, default 16 (max 16)" },
            out: { type: "string", description: "output PNG name (saved under the output dir)" },
          },
          required: ["file"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const file = String(input.file || "")
          if (!(await exists(file))) return { content: "ERROR: file not found: " + file }
          const outW = Math.min(256, Math.max(8, Number(input.width) > 0 ? Math.floor(Number(input.width)) : 48))
          const colors = Math.min(16, Math.max(2, Number(input.colors) > 0 ? Math.floor(Number(input.colors)) : 16))
          const outName =
            String(input.out || "").replace(/[^\w.-]+/g, "_").trim() ||
            path.basename(file).replace(/\.[^.]+$/, "") + `_px${outW}`
          const outPng = path.join(config.outputDir, outName + ".png")
          await fs.mkdir(config.outputDir, { recursive: true })
          // height: explicit, or derive from source aspect ratio inside Lua
          const lua = `
do
  local SRC, OUTW, NC, OUT = ${JSON.stringify(file)}, ${outW}, ${colors}, ${JSON.stringify(outPng)}
  local HEIGHT = ${Number(input.height) > 0 ? Math.floor(Number(input.height)) : "nil"}
  local s = app.open(SRC)
  local pc = app.pixelColor
  local src = Image(s.width, s.height, ColorMode.RGB)
  for _, layer in ipairs(s.layers) do
    if layer.isVisible then
      local cel = layer:cel(1)
      if cel and cel.image then src:drawImage(cel.image, cel.position.x, cel.position.y, layer.opacity) end
    end
  end
  local sw, sh = src.width, src.height
  local ow = OUTW
  local oh = HEIGHT or math.max(1, math.floor(sh * ow / sw + 0.5))
  -- average downsampling
  local acc, n = {}, {}
  for i = 1, ow * oh do acc[i] = { 0, 0, 0 } n[i] = 0 end
  for y = 0, sh - 1 do
    local gy = math.min(oh - 1, math.floor(y * oh / sh))
    local rowOff = gy * ow
    for x = 0, sw - 1 do
      local gx = math.min(ow - 1, math.floor(x * ow / sw))
      local i = rowOff + gx + 1
      local c = src:getPixel(x, y)
      if pc.rgbaA(c) >= 128 then
        local a = acc[i]
        a[1] = a[1] + pc.rgbaR(c) a[2] = a[2] + pc.rgbaG(c) a[3] = a[3] + pc.rgbaB(c)
        n[i] = n[i] + 1
      end
    end
  end
  -- palette: top-NC buckets over the DOWNSAMPLED image (what actually shows)
  local buckets, total = {}, 0
  for i = 1, ow * oh do
    if n[i] > 0 then
      local a = acc[i]
      local key = math.floor(a[1] / n[i] / 8) * 1024 + math.floor(a[2] / n[i] / 8) * 32 + math.floor(a[3] / n[i] / 8)
      buckets[key] = (buckets[key] or 0) + n[i]
      total = total + n[i]
    end
  end
  local top = {}
  for _ = 1, NC do
    local bk, bc = nil, -1
    for k, v in pairs(buckets) do if v > bc then bk, bc = k, v end end
    if not bk then break end
    buckets[bk] = nil
    top[#top + 1] = { r = math.floor(bk / 1024) * 8 + 4, g = math.floor(bk % 1024 / 32) * 8 + 4, b = bk % 32 * 8 + 4 }
  end
  local function nearest(r, g, b)
    local best, bd = 1, 1e9
    for i, p in ipairs(top) do
      local d = (r - p.r) * (r - p.r) + (g - p.g) * (g - p.g) + (b - p.b) * (b - p.b)
      if d < bd then bd, best = d, i end
    end
    return best
  end
  local CH = "123456789ABCDEF"
  -- quantized draft sprite
  local sp = Sprite(ow, oh, ColorMode.RGB)
  local img = Image(ow, oh, ColorMode.RGB)
  for gy = 0, oh - 1 do
    for gx = 0, ow - 1 do
      local i = gy * ow + gx + 1
      if n[i] == 0 then
        img:drawPixel(gx, gy, pc.rgba(0, 0, 0, 0))
      else
        local a = acc[i]
        local p = top[nearest(a[1] / n[i], a[2] / n[i], a[3] / n[i])]
        img:drawPixel(gx, gy, pc.rgba(p.r, p.g, p.b, 255))
      end
    end
  end
  sp.layers[1]:cel(1).image:drawImage(img)
  sp:saveCopyAs(OUT)
  -- report: palette + grid of the QUANTIZED result
  local pal = {}
  for i, p in ipairs(top) do
    pal[#pal + 1] = CH:sub(i, i) .. "=" .. string.format("%02X%02X%02X", p.r, p.g, p.b)
  end
  print(("PX SIZE %dx%d"):format(ow, oh))
  print(("PX PALETTE %s"):format(table.concat(pal, " ")))
  print(("PX SAVED %s"):format(OUT))
  for gy = 0, oh - 1 do
    local line = {}
    for gx = 0, ow - 1 do
      local c = img:getPixel(gx, gy)
      if pc.rgbaA(c) < 128 then line[#line + 1] = "."
      else line[#line + 1] = CH:sub(nearest(pc.rgbaR(c), pc.rgbaG(c), pc.rgbaB(c)), (nearest(pc.rgbaR(c), pc.rgbaG(c), pc.rgbaB(c))) + 1) end
    end
    print(line[#line] and table.concat(line) or "")
  end
  s:close()
  sp:close()
end
`
          const { code, output } = await runLua(lua, 180000)
          return { content: (code === 0 ? "" : `exit=${code}\n`) + output }
        },
      })

      // -- fetch: download a reference image from the web ---------------------
      editor.add({
        name: "fetch",
        description:
          "Download a reference image URL (png/gif/jpg/webp) into <output_dir>/ref/ and return the " +
          "local path (then run aseprite.analyze on it). Use websearch first to find pages, then " +
          "pick a direct image URL from the page.",
        input: {
          type: "object",
          properties: {
            url: { type: "string", description: "direct image URL (https://...)" },
            name: { type: "string", description: "optional local name without extension, default from URL" },
          },
          required: ["url"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const url = String(input.url || "").trim()
          if (!/^https?:\/\//i.test(url)) return { content: "ERROR: url must start with http(s)://" }
          let res: Response
          try {
            res = await fetch(url, { redirect: "follow", signal: AbortSignal.timeout(30000) })
          } catch (e: any) {
            return { content: "ERROR: download failed: " + String(e?.message || e) }
          }
          if (!res.ok) return { content: `ERROR: HTTP ${res.status} for ${url}` }
          const ct = (res.headers.get("content-type") || "").toLowerCase()
          const extByCt: Record<string, string> = {
            "image/png": ".png", "image/gif": ".gif", "image/jpeg": ".jpg", "image/webp": ".webp", "image/bmp": ".bmp",
          }
          let ext = extByCt[ct.split(";")[0].trim()] || ""
          if (!ext) {
            const m = url.split("?")[0].match(/\.(png|gif|jpe?g|webp|bmp)$/i)
            if (!m) {
              return {
                content:
                  `ERROR: URL is not a direct image (content-type: ${ct || "unknown"}). ` +
                  "Open the page, find the <img> src / og:image URL, and fetch that instead.",
              }
            }
            ext = "." + m[1].toLowerCase().replace("jpeg", "jpg")
          }
          const buf = Buffer.from(await res.arrayBuffer())
          if (buf.length < 64) return { content: "ERROR: downloaded file too small (" + buf.length + " bytes)" }
          if (buf.length > 20 * 1024 * 1024) return { content: "ERROR: image larger than 20 MB" }
          const base =
            (String(input.name || "").replace(/[^\w.-]+/g, "_").trim() ||
              path.basename(url.split("?")[0]).replace(/\.[^.]+$/, "") || "ref") + ext
          const dir = path.join(config.outputDir, "ref")
          await fs.mkdir(dir, { recursive: true })
          const file = path.join(dir, base)
          await fs.writeFile(file, buf)
          return { content: `SAVED ${file} (${Math.round(buf.length / 1024)} KB, ${ct.split(";")[0]})\nnext: aseprite.analyze { file: "${file.replace(/\\/g, "/")}" }` }
        },
      })

      // -- compare: my drawing vs the reference, side by side -----------------
      editor.add({
        name: "compare",
        description:
          "Side-by-side ASCII of the reference and your drawing (same grid width) plus both " +
          "palettes, so the model can self-check likeness: silhouette, colours, proportions.",
        input: {
          type: "object",
          properties: {
            reference: { type: "string", description: "path to the reference image" },
            mine: { type: "string", description: "path to the sprite you drew (any format Aseprite opens)" },
            max_cols: { type: "integer", description: "grid width per side, default 32 (max 48)" },
          },
          required: ["reference", "mine"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const ref = String(input.reference || "")
          const mine = String(input.mine || "")
          if (!(await exists(ref))) return { content: "ERROR: file not found: " + ref }
          if (!(await exists(mine))) return { content: "ERROR: file not found: " + mine }
          const maxCols = Math.min(48, Math.max(8, Number(input.max_cols) > 0 ? Math.floor(Number(input.max_cols)) : 32))
          const lua =
            flattenAndReportLua(JSON.stringify(ref), maxCols, 16, "REF") +
            "\nprint(string.rep('-', " + (maxCols + 8) + "))\n" +
            flattenAndReportLua(JSON.stringify(mine), maxCols, 16, "MINE")
          const { code, output } = await runLua(lua, 180000)
          return { content: (code === 0 ? "" : `exit=${code}\n`) + output }
        },
      })
    })
  },
}
