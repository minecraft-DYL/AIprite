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
    })
  },
}
