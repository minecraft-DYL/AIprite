# AIprite — AI Painter for Aseprite

Let an LLM paint **inside Aseprite**. You type a prompt, the AI sees the canvas, draws, checks its own work against your prompt, and repaints version by version until it's right — using **NVIDIA NIM's free `z-ai/glm-5.3-flash`** (vision + function calling, no card, no cost).

![AIprite](docs/banner.png)

## Highlights

- **Sees the canvas** — every iteration the AI gets a fresh flattened screenshot and critiques itself against your prompt (vision loop).
- **Draws for real** — pixels, lines, rects, ellipses, flood fill, replace color, shift/flip/rotate, selections, undo/redo.
- **Full Aseprite coverage** — layers & groups (opacity/blend/reorder), frames & animation (durations, tags), palettes (get/set/load/save), color modes (RGB / grayscale / indexed), canvas & sprite resize, crop, grid, open/save/save-as, and export to **png / jpg / gif / ico / bmp / tga / pcx / webp**. Plus a `run_command` escape hatch to drive *any* built-in Aseprite command.
- **Versioned generations** — every generation is snapshotted (`v01.aseprite` + `v01.png` + metadata) next to your sprite. Review, open, or delete versions from the Version Manager.
- **Attach anything** — images (png/jpg/webp) go straight into the prompt as vision input; text files are inlined; anything else is described to the model.
- **Manual stop anytime** — a `Stop` button (writes a stop file the agent honors) or simply close the driver console.
- **Update-proof ("抗更新")** — the extension installs into Aseprite's *user* extensions folder (`%APPDATA%\Aseprite\extensions`), which self-updaters and rebuilds never touch. Re-running `install.bat` repairs/updates in one second.

## How it works

```
┌────────────── Aseprite ──────────────┐         ┌───── aiprite-agent (Rust, single exe) ──┐
│  AIprite extension                   │         │  NVIDIA NIM  (chat completions + tools) │
│   ├─ 50 painting tools (Lua)         │ ◄──────► │  vision: canvas screenshot → b64 → VLM  │
│   ├─ WebSocket client ───────────────┼─ ws ───►│  ▲ tool calls            │ screenshots │
│   └─ Timer + file-queue fallback     │  files  │  └── agent loop: draw → look → critique  │
└──────────────────────────────────────┘         └──────────────────────────────────────────┘
```

The plugin executes tool calls; the driver owns the conversation and calls the API (Aseprite's Lua sandbox can't spawn processes or speak HTTP). The driver is a **single compiled ~1.8 MB exe with zero dependencies — no Python, no Node**. Started from the panel through a tiny VBS wrapper so no console window pops up. Transport is WebSocket (live, non-blocking) with an automatic JSON file-queue fallback.

## Install

Requirements: **Aseprite 1.3+**. The agent binary ships prebuilt — **Python is not required**.

1. Clone or download this repo (or grab `AIprite-extension-vX.zip` from Releases and unzip it).
2. Run `install.bat` (copies the extension into `%APPDATA%\Aseprite\extensions\AIprite` and writes a default config).
3. Point the config at your NVIDIA NIM key — default key file is `D:\key.jsonl` if present; otherwise edit `%APPDATA%\Aseprite\AIprite\config.json`:

```json
{ "api_key": "nvapi-...", "model": "z-ai/glm-5.3-flash" }
```

   (Get a free key at [build.nvidia.com](https://build.nvidia.com) — or set `key_file`/`key_field` to any file that contains one.)

4. Restart Aseprite. First use: allow the script's socket/file permission prompts.

## Use

1. Open a sprite (or create one).
2. `View → AIprite: AI Painter Panel` (or **Ctrl+Shift+A**).
3. Type a prompt, optionally attach reference images, hit **Run Agent**.
4. Watch versions appear in `<your sprite folder>/<name>.ai-versions\` — **Ctrl+Shift+V** for the Version Manager. **Suggest** asks the AI for a critique + improvement list without touching the canvas.

Example prompts:

- `32x32 迷你史莱姆，4 帧 idle 动画，绿紫渐变，保存版本后结束`
- `Redraw this canvas as a 16-color indexed sunset landscape with dithered sky`
- `Add a 2px dark outline around the character on its own layer`

## Configuration

`%APPDATA%\Aseprite\AIprite\config.json` (editable in Settings dialog):

| key | default | notes |
|---|---|---|
| `model` | `z-ai/glm-5.3-flash` | any NIM model id |
| `vision_model` | *(same)* | override for the critique pass |
| `key_file` / `key_field` | `D:\key.jsonl` / `NVIDIA_API_KEY` | key file scraping |
| `max_iterations` | `40` | agent loop cap |
| `screenshot_max_side` | `512` | vision snapshot downscale |
| `reasoning_effort` | `low` | `low`/`high`/`max` |
| `ws_port` | `18777` | bridge port |
| `language` | `zh` | agent system prompt language |

## Uninstall

Run `uninstall.bat` (removes the extension; bridge data stays in `%APPDATA%\Aseprite\AIprite`).

## Known limits

- Text rendering into the canvas is not exposed by Aseprite's scripting API (no `Image:drawText`).
- The NIM free tier rate-limits and occasionally false-positives its content screen — AIprite auto-retries with backoff and sanitizes history when that happens.
- Very large canvases (>2048px) are downscaled for vision snapshots.

## License

MIT — see [LICENSE](LICENSE).
