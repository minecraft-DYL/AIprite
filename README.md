# AIprite — an OpenCode plugin that drives Aseprite

Let an AI coding agent **paint inside Aseprite** through its CLI. No Aseprite
extension is installed, so Aseprite updates can never break it: every tool call
runs `aseprite.exe -b --script <generated Lua>` and therefore exposes the **full
Aseprite Lua API** — sprites, layers, frames, tags, palettes, color modes,
export, and `app.command.*` for any built-in command.

![AIprite promo](docs/promo.gif)

*22-second promo drawn frame-by-frame with this plugin, with an 8-bit soundtrack
synthesized in `examples/make_audio.mjs`.*

## Why it works

```
OpenCode ──► aseprite.run / preview / open / status
                    │
                    ▼
        aseprite.exe -b --script file.lua   (headless batch, full Lua API)
                    │
                    ▼
        sprite.aseprite / .png / .gif / ... in your output dir
```

- **Update-proof** — nothing is installed into the Aseprite folder, no extension,
  no scripts inside `%APPDATA%\Aseprite\extensions`. Reinstalling or auto-updating
  Aseprite changes nothing.
- **Complete API coverage** — the agent writes real Lua, so it can do anything the
  Lua API can do, plus `app.command.*` for every menu command.
- **Self-checking** — `aseprite.preview` exports a PNG and returns its path, so the
  model can *look* at its own artwork and iterate.
- **Token-frugal** — tool output is capped (`max_output_chars`, default 4000) and
  the bundled skill tells the model to print one-line summaries only.

## Install

1. Copy `plugins/aiprite` into your OpenCode plugins directory, e.g.
   `~/.config/opencode/plugins/aiprite` (or keep it anywhere and reference the
   absolute path).
2. Register it in `~/.config/opencode/opencode.json`:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "plugins": [
    {
      "package": "D:/path/to/plugins/aiprite",
      "options": {
        "output_dir": "D:/art/output",
        "max_output_chars": 4000
      }
    }
  ]
}
```

3. Copy `skills/aseprite` into `~/.config/opencode/skills/aseprite` (or your
   project's `.opencode/skills/`) so the agent gets the pixel-art workflow.
4. Make sure `aseprite.exe` is on a known path (`D:\软件2\Aseprite\aseprite.exe`,
   `C:\Program Files\Aseprite\aseprite.exe`), or set `aseprite_path` in the options
   above / in `%APPDATA%\Aseprite\AIprite\opencode.json`.

## Options

| Option | Default | Meaning |
|---|---|---|
| `output_dir` | `%APPDATA%\Aseprite\AIprite\workspace` | Where sprites, previews and exports are written. Created automatically. Also exposed to Lua as `AIPRITE_OUTPUT_DIR`. |
| `aseprite_path` | auto-detected | Explicit path to `aseprite.exe`. |
| `max_output_chars` | `4000` | Cap on tool output to keep token usage low. |

Options in `opencode.json` override `%APPDATA%\Aseprite\AIprite\opencode.json`.

## Tools

| Tool | What it does |
|---|---|
| `aseprite.run` | Run arbitrary Lua inside Aseprite (headless batch, full API). `print()` is the output channel. |
| `aseprite.preview` | Export a `.aseprite`/`.png`/`.gif` to a PNG and return the path so the model can read it. |
| `aseprite.open` | Open a file in the visible Aseprite GUI. |
| `aseprite.status` | Show the detected `aseprite.exe`, version, output dir and where settings came from. |

### Example

```lua
-- aseprite.run
local dir = os.getenv("AIPRITE_OUTPUT_DIR")
local s = Sprite(16, 16, ColorMode.RGB)
local img = s.layers[1]:cel(1).image
for y = 4, 11 do
  for x = 4, 11 do img:drawPixel(x, y, app.pixelColor.rgba(74, 222, 128, 255)) end
end
s:saveCopyAs(dir .. "/slime.aseprite")
s:saveCopyAs(dir .. "/slime.png")
print("saved 16x16")
```

Then call `aseprite.preview` on `slime.aseprite` and read the returned PNG.

## Notes & gotchas

- Batch mode has no GUI state: if `saveCopyAs` occasionally writes an empty file,
  call `app.refresh()` and retry.
- Use forward slashes in Lua paths.
- `s:close()` when done so files are not left locked.
- Non-ASCII output paths are handled by injecting the path as a Lua global (Aseprite's
  ANSI `getenv` would otherwise mangle them).
- Large loops can exceed the 60 s script timeout — split the work.

## License

MIT — see [LICENSE](LICENSE).
