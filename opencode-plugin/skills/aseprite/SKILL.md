---
name: aseprite-draw
description: 画、改、动画、导出像素画 / MC 素材 / 游戏素材时使用。通过 aseprite.* 工具驱动 Aseprite 完整 Lua API。画完必须 preview 自查。
---

# Aseprite 像素画工作流

通过 `aseprite.*` 工具直接驱动 Aseprite（CLI 批模式，完整 Lua API，抗更新）。

## 铁律

1. **每次画完必须 `aseprite.preview` + read 那个 PNG 亲眼检查**，不满意自己改，直到达标
2. 所有文件放 `%APPDATA%\Aseprite\AIprite\workspace\`（Lua 里用正斜杠路径）
3. 每完成一个世代 `saveCopyAs` 存版本：`<名字>_v01.aseprite`、`_v02`…（存工作区，别覆盖原件）
4. 交付时用 `aseprite.open` 在 GUI 里打开给用户看
5. Lua 里 `print()` 是唯一输出通道；出错时输出为空/exit≠0，先 print 检查中间状态

## 快速配方

### 新建 + 画
```lua
local s = Sprite(64, 64, ColorMode.RGB)   -- 新精灵即活动文档
local img = s.layers[1]:cel(1).image
img:drawPixel(x, y, app.pixelColor.rgba(r, g, b, a))
s:saveCopyAs("C:/Users/Administrator/AppData/Roaming/Aseprite/AIprite/workspace/name.aseprite")
```

### 画形状（无 drawRect API，手写循环）
- 实心圆/椭圆：`dx*dx/a2 + dy*dy/b2 <= 1` 判定逐像素
- 线：Bresenham 或步进插值
- 矩形：双层 for
- 泛洪：队列 BFS，比较 rgbaR/G/B/A

### 编辑已有文件
```lua
local s = app.open("C:/.../file.aseprite")   -- 载入
-- ...改...
s:saveCopyAs(".../file_v02.aseprite")        -- 存新版本
s:close()                                    -- 批模式里关掉，避免占锁
```

### 动画
```lua
local s = app.open("...")
for f = 2, 4 do s:newEmptyFrame(f) end
-- 逐帧画: s.layers[1]:cel(f).image
s:newTag(1, 4)  -- 不存在则用: app.command.NewFrameTag? 用 Tag 对象:
-- 标准: local tag = s:newTag(1, 4); tag.name = "idle"; tag.direction = AniDir.FORWARD
s:saveCopyAs(".../anim_v01.aseprite")
```

### 导出
```lua
s:saveCopyAs("out.png")            -- png/jpg/bmp/tga/gif(动画)/ico/webp 均可
app.command.ExportSpriteSheet { }  -- 精灵表（先查参数再调）
```

### 调色板 / 颜色模式
```lua
local pal = s.palettes[1]
pal:setColor(0, Color{ r=184, g=115, b=51 })
s:convertColorMode(ColorMode.INDEXED)   -- RGB/GRAYSCALE/INDEXED
```

### 逃生舱：任意内置命令
```lua
app.command.Flip { target = "mask", orientation = "horizontal" }
app.command.InvertColor {}
```

## 像素画风格基准

- **剪影优先**：25% 缩小仍能认出是什么；先大形后细节
- **3 阶明暗**：亮/中/暗，光源统一**左上**；高光只给最亮点 1px
- **轮廓**：1px，用主色的深变体，**不要纯黑**（除非底色深）
- **克制**：每物件 ≤5 色；禁抗锯齿、禁渐变；抖动只在转场/材质纹理时用
- **MC 尺度**：物品 16×16，方块贴图 16×16，生物 16×16 / 32×32

### MC Mod 风格速查

| 风格 | 调色锚点 | 要点 |
|---|---|---|
| 机械动力 | 黄铜 #b87333/#d9a066/#8a5a2b，安山岩灰 #9a9a92/#6e6e68，铜绿 #4fa387，机座 #3a3a3a | 铆钉单像素点缀，管道 2px 身+1px 高光带，材质暗色勾边 |
| AE2 | 面板 #cfd2d6/#a9adb3/#7d8187，底 #2b2d31，石英紫 #a678f0/#7a3fd4/#d0b6ff，青 #58e6d9 | 平坦大面+1px 倒角，晶体 45° 切角内嵌白高光，发光件外圈 1px 暗隔离 |
| MC GUI | 面板 #c6c6c6，按钮 #8b8b8b，高光 #ffffff，暗边 #373737 | 2px 硬倒角（上左亮下右暗），四角 1px 切角，无渐变无半透明 |
| Ore UI | 底 #212121/#2a2a2e，面板 #313135，边线 #46464c，强调 #3fbf46 或 #4a90d9 | 扁平，1px 亮边线分层，2px 切角模拟圆角，强调色占比 <15% |

## 陷阱

- 批模式没有 GUI 渲染状态：`saveCopyAs` 导 PNG 偶发空文件 → 先 `app.refresh()` 再重试
- 路径正斜杠 `/` 最稳；含空格的路径在 Lua 字符串里没问题，拼命令行才要引号
- `s:close()` 用完关掉，防止占文件锁
- 索引模式画 RGB 会自动映射最近调色板色——想要精确色先 `setColor`
- 大循环（>10 万像素）拆批跑，单脚本超时 60s

## 自查清单（交付前）

1. preview 看过 ≥1 次，剪影/配色/明暗过关
2. 版本文件已存（_v01/_v02…）
3. `aseprite.open` 已在 GUI 里打开给用户
4. 告诉用户文件路径和版本列表
