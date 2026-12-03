// aiprite - OpenCode plugin that drives Aseprite DIRECTLY through its CLI.
// No Aseprite extension needed: every tool runs `aseprite.exe -b --script`
// with generated Lua, which exposes the FULL Aseprite Lua API (sprites,
// layers, frames, palettes, color modes, export, app.command escape hatch).
// Survives Aseprite updates: nothing is installed inside the Aseprite folder.
import { execFile } from "node:child_process"
import { promises as fs } from "node:fs"
import os from "node:os"
import path from "node:path"

// ---------------------------------------------------------------- config ----

const APPDATA = process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming")
const CFG_DIR = path.join(APPDATA, "Aseprite", "AIprite")
const CFG_FILE = path.join(CFG_DIR, "opencode.json")
const WORK_DIR = path.join(CFG_DIR, "workspace")
const KNOWN_PATHS = [
  "D:\\软件2\\Aseprite\\aseprite.exe",
  "C:\\Program Files\\Aseprite\\aseprite.exe",
]

let cachedExe: string | null = null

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
  try {
    const cfg = JSON.parse(await fs.readFile(CFG_FILE, "utf8"))
    if (cfg.aseprite_path && (await exists(cfg.aseprite_path))) {
      cachedExe = cfg.aseprite_path
      return cachedExe
    }
  } catch {}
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
    `aseprite.exe not found. Put its full path in ${CFG_FILE} as {"aseprite_path":"..."}`,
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
      { timeout: timeoutMs, maxBuffer: 16 * 1024 * 1024, windowsHide: true },
      (err, stdout, stderr) => {
        const code = err && typeof (err as any).code === "number" ? (err as any).code : err ? 1 : 0
        resolve({ code: code as number, stdout: String(stdout || ""), stderr: String(stderr || "") })
      },
    )
  })
}

async function runLua(script: string, timeoutMs: number): Promise<{ code: number; output: string }> {
  const exe = await findAseprite()
  await fs.mkdir(WORK_DIR, { recursive: true })
  const file = path.join(WORK_DIR, `script_${Date.now()}_${Math.floor(Math.random() * 1e6)}.lua`)
  // BOM-free UTF-8
  await fs.writeFile(file, script, "utf8")
  try {
    const r = await runProcess(exe, ["-b", "--script", file], timeoutMs)
    const output = [r.stdout, r.stderr].filter((s) => s.trim()).join("\n").trim()
    return { code: r.code, output: output || "(no output)" }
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
  setup(ctx: any) {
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
          "print() for output. Files: prefer paths under %APPDATA%/Aseprite/AIprite/workspace.",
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
          },
          required: ["file"],
          additionalProperties: false,
        },
        options: { namespace: "aseprite", codemode: true },
        execute: async (input: any) => {
          const file = String(input.file || "")
          const maxSide = Number(input.max_side) > 0 ? Number(input.max_side) : 512
          if (!(await exists(file))) return { content: "ERROR: file not found: " + file }
          await fs.mkdir(WORK_DIR, { recursive: true })
          const png = path.join(
            WORK_DIR,
            path.basename(file).replace(/\.[^.]+$/, "") + `_preview_${Date.now() % 100000}.png`,
          )
          const lua = `
local s = app.open(${JSON.stringify(file)})
app.refresh()
local ok = pcall(function() s:saveCopyAs(${JSON.stringify(png)}) end)
if not ok or not app.fs.isFile(${JSON.stringify(png)}) then
  app.refresh()
  s:saveCopyAs(${JSON.stringify(png)})
end
local w, h = s.width, s.height
if math.max(w, h) > ${maxSide} then
  local scale = ${maxSide} / math.max(w, h)
  local img = Image(s.width, s.height, s.colorMode)
  for _, layer in ipairs(s.layers) do
    if layer.isVisible then
      for f = 1, #s.frames do
        local cel = layer:cel(f)
        if cel and cel.image then img:drawImage(cel.image, cel.position.x, cel.position.y, layer.opacity) end
      end
    end
  end
  img:resize(math.max(1, math.floor(w * scale + 0.5)), math.max(1, math.floor(h * scale + 0.5)))
  img:saveAs(${JSON.stringify(png)})
  w, h = img.width, img.height
end
print("PREVIEW " .. ${JSON.stringify(png)} .. " " .. w .. "x" .. h .. " frames=" .. #s.frames .. " layers=" .. #s.layers)
s:close()
`
          const { code, output } = await runLua(lua, 60000)
          if (await exists(png)) {
            return { content: `PNG written: ${png}\n${output}` }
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
        description: "Show the Aseprite exe path and version used by this plugin.",
        input: { type: "object", properties: {}, additionalProperties: false },
        options: { namespace: "aseprite", codemode: true },
        execute: async () => {
          const exe = await findAseprite()
          const r = await runProcess(exe, ["--version"], 15000)
          return { content: `${exe}\n${r.stdout.trim() || r.stderr.trim()}` }
        },
      })
    })
  },
}
