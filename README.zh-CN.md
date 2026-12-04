# AIprite — 让 AI 直接操作 Aseprite 的 OpenCode 插件

让 AI 编码代理**直接在 Aseprite 里画画**。不需要安装任何 Aseprite 扩展，所以
Aseprite 怎么自动更新都不会坏：每次工具调用都会执行
`aseprite.exe -b --script <生成的 Lua>`，因此能用到**完整的 Aseprite Lua API** ——
精灵、图层、帧、标签、调色板、颜色模式、导出，以及 `app.command.*` 覆盖所有内置命令。

![AIprite 宣传片](docs/promo.gif)

*68 秒宣传片，画面按分镜由本插件逐帧绘制（`examples/make_promo_canvas.lua`），
音轨由 `examples/make_promo_canvas_audio.mjs` 纯 JS 合成。*

## 原理

```
OpenCode ──► aseprite.run / preview / open / status
                    │
                    ▼
        aseprite.exe -b --script file.lua   （无头批模式，完整 Lua API）
                    │
                    ▼
        sprite.aseprite / .png / .gif / ... 写到产物目录
```

- **抗更新** —— 不往 Aseprite 目录里装任何东西，没有扩展、没有脚本进
  `%APPDATA%\Aseprite\extensions`。重装或自动更新 Aseprite 都不受影响。
- **能力完整** —— 代理直接写真正的 Lua，Lua API 能做的都能做，还能用
  `app.command.*` 调用任意菜单命令。
- **自己检查画面** —— `aseprite.preview` 导出 PNG 并返回路径，模型可以亲眼看图再迭代。
- **省 Token** —— 工具输出有上限（`max_output_chars`，默认 4000），配套 Skill 要求模型
  只打印一行结论。

## 安装

1. 把 `plugins/aiprite` 复制到 OpenCode 插件目录，例如
   `~/.config/opencode/plugins/aiprite`（也可以放任意位置，在配置里写绝对路径）。
2. 在 `~/.config/opencode/opencode.json` 注册：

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

3. 把 `skills/aseprite` 复制到 `~/.config/opencode/skills/aseprite`（或项目的
   `.opencode/skills/`），让代理拿到像素画工作流。
4. 确保 `aseprite.exe` 在已知路径（`D:\软件2\Aseprite\aseprite.exe`、
   `C:\Program Files\Aseprite\aseprite.exe`），或者在 options 里、或
   `%APPDATA%\Aseprite\AIprite\opencode.json` 里设置 `aseprite_path`。

## 配置项

| 选项 | 默认值 | 说明 |
|---|---|---|
| `output_dir` | `%APPDATA%\Aseprite\AIprite\workspace` | 精灵、预览、导出的产物目录，自动创建。Lua 里通过 `AIPRITE_OUTPUT_DIR` 访问。 |
| `aseprite_path` | 自动探测 | 显式指定 `aseprite.exe` 路径。 |
| `max_output_chars` | `4000` | 工具输出上限，控制 Token 消耗。 |

`opencode.json` 里的 options 优先级高于 `%APPDATA%\Aseprite\AIprite\opencode.json`。

## 工具

| 工具 | 作用 |
|---|---|
| `aseprite.run` | 在 Aseprite 里跑任意 Lua（无头批模式，完整 API）。`print()` 是输出通道。 |
| `aseprite.preview` | 把 `.aseprite`/`.png`/`.gif` 导出成 PNG 并返回路径，模型可直接读图检查。 |
| `aseprite.open` | 在可见的 Aseprite GUI 里打开文件。 |
| `aseprite.status` | 显示探测到的 `aseprite.exe`、版本、产物目录及配置来源。 |

### 示例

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

然后对 `slime.aseprite` 调用 `aseprite.preview`，读返回的 PNG 就能看到画面。

## 注意事项

- 批模式没有 GUI 渲染状态：`saveCopyAs` 偶尔写出空文件，先 `app.refresh()` 再重试。
- Lua 路径统一用正斜杠 `/`。
- 用完 `s:close()`，避免文件被占用。
- 中文产物路径由插件注入 Lua 全局变量处理（Aseprite 的 ANSI `getenv` 会把它变乱码）。
- 大循环可能超过 60 秒脚本超时，拆成多批跑。

## 许可

MIT —— 见 [LICENSE](LICENSE)。
