# AIprite - OpenCode 插件驱动 Aseprite (完整 Lua API)

AIprite 是一个 OpenCode 插件，用于驱动 Aseprite，支持完整的 Lua API，并提供了像素画/宣传片的生成能力。

## 功能
- 通过 OpenCode 插件直接调用 Aseprite CLI，不依赖扩展
- 支持 Aseprite 所有能力，包括自定义字体、动画、特效
- 宣传片生成：Lua 逐帧绘制 320×180 @ 15fps / 52 秒 / 780 帧 → PNG 序列 → 1280×720 MP4
- 52 秒成熟音轨：120 BPM 谐波网格，Am9–Fmaj7–Cmaj7–G6 循环，失谐锯齿 pad + 滤波拨弦 + sub bass；加侧链泵动、riser、impact、glitch stutter
- 画面特效：闪白、屏幕抖动、glitch 切片、RGB 错位、扫描线、暗角、胶片颗粒、爆炸、黑白板粉笔质感
- 支持 16px 中文字形，可自定义输出目录

## 模仿参考图(analyze / pixelize / fetch / compare)
让 AI 照着参考画画,而不是凭空想象:
- `aseprite.analyze` — 参考图 → 主色板(hex+占比)+ ASCII 像素网格,模型直接"看懂"构图与用色
- `aseprite.pixelize` — 任意图(照片/大图/截图)→ 目标尺寸 + 限色量化,输出像素画底稿 PNG + 同款报告,拿来当起手稿
- `aseprite.fetch` — 下载图片直链到 `<output_dir>/ref/`(先用 websearch 找页面,再取 `<img>` 直链),回来自动提示 analyze
- `aseprite.compare` — 成品 vs 参考图同宽并排 ASCII + 两份色板,模型自查"像不像"再迭代

典型工作流:`fetch`(或用户本地图)→ `analyze` 读色板和网格 → `pixelize` 出底稿(要"像")或照网格临摹(要"风格")→ 画完 `compare` 自查 → 迭代。

## 安装
1. 安装 OpenCode
2. 在 OpenCode 中安装 AIprite 插件
3. 配置输出目录（`output_dir`）
4. 运行 `examples/make_promo_canvas.lua` 或 `examples/make_promo_canvas_audio.mjs`

## 使用示例
```bash
# 1. 用 Aseprite 渲染 52 秒动画（通过 aseprite.run 调用）
#    dofile("examples/make_promo_canvas.lua")

# 2. 导出 PNG 序列
#    for f = 1, #s.frames do s.layers[1]:cel(f).image:saveAs(...) end

# 3. 生成音轨 (52 秒 WAV)
node examples/make_promo_canvas_audio.mjs output/promo_canvas_audio.wav

# 4. 用 PNG 序列 + 音轨编码成片
ffmpeg -framerate 15 -i output/frames/f_%04d.png -i output/promo_canvas_audio.wav \
  -c:v libx264 -pix_fmt yuv420p -vf "scale=1280:720:flags=neighbor" \
  -c:a aac -b:a 160k -shortest -movflags +faststart output/aiprite_promo_v2.mp4

# 5. 生成 B站封面（鲸鲸梗图：原图擦除旧气泡文字 + GDI+ 重绘，禁止像素化）
#    注意 <outDir> 必须是 ASCII 路径（GDI+ 遇中文路径报 generic error），跑完拷回 output/
#    powershell -NoProfile -ExecutionPolicy Bypass -File examples/make_covers_bubble.ps1 <srcJpg> <outDir>
```

## 分镜（52 秒）
| 时间 | 内容 |
| --- | --- |
| 0–4s | 开场钩子：三连闪切 → AIPRITE logo 落下 +「AI 画像素画 · 开源插件 / 完整 LUA API」→ 水面擦除 |
| 4–18s | 来源：海洋里的大鱼用尾巴写字 → 排水 → Aseprite / AI 时间线（含 TRANSFORMER）→ 动机（没有人做 / 那就自己动手 / 所以我们做了） |
| 18–24s | 介绍：炸弹引线倒计时 → 爆炸 → 「OpenCode × Aseprite」 |
| 24–30s | 限制：只画像素素材，插图请找别的工具 |
| 30–40s | 工作流：提示词 → 智能体 → aseprite.run → 自检 → 交付，不通过就改代码重跑 |
| 40–46s | AIprite-Video：素材 + 时间轴 → 成片（Remotion + ffmpeg） |
| 46–52s | 结束：Dots 跳走，两个 GitHub 地址 |

## 特效清单
- **全局质感**：CRT 扫描线、暗角、胶片颗粒（6 组循环）
- **转场/切点**：闪白、屏幕震动、glitch 撕裂、RGB 错位
- **场景专属**：水下滑动光影、鱼尾逐字写出文案、排水扫频、爆炸冲击环与碎片、黑板粉笔框/粉笔灰
- **输出**：1280×720 / 52 秒 / 3.2 MB，含音轨（-16.7 LUFS，真峰 -2.7 dBFS）

## 文档视频
- [宣传视频](docs/promo.mp4) (1280x720, 52s, 3.2MB)
- [宣传 GIF](docs/promo.gif) (640x360, 15fps, 2.8MB, 前 16 秒循环)
- [B站封面 16:9](docs/cover_16x9.png) (1280x720)
- [B站封面 4:3](docs/cover_4x3.png) (960x720)

## 开源
- [GitHub 仓库](https://github.com/minecraft-DYL/AIprite)
