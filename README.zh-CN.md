# AIprite — Aseprite AI 画师

让大模型**在 Aseprite 里画画**。你给一段提示词，AI 看着画布作画，对照提示词自查，不满意就重画——一版一版迭代到满意为止。底层用 **NVIDIA NIM 免费模型 `z-ai/glm-5.3-flash`**（带视觉 + 函数调用，免刷卡、零费用）。

## 特性

- **AI 能看画布** —— 每轮迭代都会把当前画布截图喂给模型，对照你的提示词自查（视觉循环）。
- **真·画图** —— 像素、直线、矩形、椭圆、油漆桶、替换颜色、位移/翻转/旋转、选区、撤销重做。
- **Aseprite 功能全覆盖** —— 图层与图层组（不透明度/混合模式/排序）、帧与动画（时长、标签 Tag）、调色板（读/写/加载/保存）、颜色模式（RGB / 灰度 / 索引）、画布与精灵缩放、裁剪、网格、打开/保存/另存，导出 **png / jpg / gif / ico / bmp / tga / pcx / webp**。还有 `run_command` 逃生舱，能驱动任意 Aseprite 内置命令。
- **版本化管理** —— 每个世代自动快照（`v01.aseprite` + `v01.png` + 元数据），存在你的精灵文件旁边。版本管理器（Ctrl+Shift+V）可打开/删除/查看评估。
- **提示词可带附件** —— 图片（png/jpg/webp）直接作为视觉输入；文本文件内联；其他类型会向模型说明文件信息。
- **随时手动结束** —— 面板 Stop 按钮（写停止标记，智能体下一轮退出），或直接关掉驱动控制台。
- **抗更新** —— 插件装在 Aseprite **用户扩展目录**（`%APPDATA%\Aseprite\extensions`），自更新/重编译永远不会碰它；重跑一次 `install.bat` 即可修复或升级。

## 工作原理

```
┌────────────── Aseprite ──────────────┐         ┌──── aiprite-agent（Rust 单文件）────┐
│  AIprite 扩展                         │         │  NVIDIA NIM（chat + tools）        │
│   ├─ 50 个画图工具（Lua）              │ ◄──────► │  视觉：画布截图 → base64 → VLM     │
│   ├─ WebSocket 客户端 ────────────────┼─ ws ───►│  ▲ 工具调用      │ 截图            │
│   └─ Timer + 文件队列兜底             │  文件    │  └── 智能体循环：画 → 看 → 自查     │
└──────────────────────────────────────┘         └────────────────────────────────────┘
```

扩展负责执行工具调用；驱动负责对话与 API 调用（Aseprite 的 Lua 沙箱不能启动进程也不能发 HTTP）。驱动是**编译好的单个 exe（约 1.8 MB，零依赖、无需 Python）**，从 Aseprite 面板启动时通过 VBS 包装器隐藏控制台窗口。传输优先 WebSocket（实时、不卡界面），自动降级为 JSON 文件队列。

## 安装

需求：**Aseprite 1.3+**。驱动已编译好随包提供，**不需要 Python、不需要 Node**。

1. 下载/克隆本仓库（或直接下 release 里的 `AIprite-extension-vX.zip` 解压）。
2. 双击 `install.bat`（把扩展装进 `%APPDATA%\Aseprite\extensions\AIprite` 并生成默认配置）。
3. 配置 NVIDIA NIM 密钥：若存在 `D:\key.jsonl` 会自动读取其中的 `NVIDIA_API_KEY`；否则编辑 `%APPDATA%\Aseprite\AIprite\config.json`：

```json
{ "api_key": "nvapi-...", "model": "z-ai/glm-5.3-flash" }
```

   （免费密钥在 [build.nvidia.com](https://build.nvidia.com) 申请；也支持用 `key_file`/`key_field` 指向任意含密钥的文件。）

4. 重启 Aseprite。首次使用时允许脚本的 socket/文件权限弹窗。

## 使用

1. 打开或新建一个精灵。
2. `View → AIprite: AI Painter Panel`（或 **Ctrl+Shift+A**）。
3. 输入提示词，可附参考图，点 **Run Agent**。
4. 版本出现在 `<精灵目录>/<文件名>.ai-versions\`；**Suggest** 按钮让 AI 只评审不动笔，给出具体改进建议（含坐标/颜色）。

提示词示例：

- `32x32 迷你史莱姆，4 帧 idle 动画，绿紫渐变，每代保存版本，满意后结束`
- `把当前画布重画成 16 色索引的黄昏风景，天空加抖动`
- `给角色加一圈 2px 深色描边，放在独立图层`

## 配置

`%APPDATA%\Aseprite\AIprite\config.json`（也可在 Settings 对话框里改）：

| 键 | 默认 | 说明 |
|---|---|---|
| `model` | `z-ai/glm-5.3-flash` | 任意 NIM 模型 id |
| `vision_model` | （同 model） | 评审用的视觉模型 |
| `key_file` / `key_field` | `D:\key.jsonl` / `NVIDIA_API_KEY` | 密钥文件 |
| `max_iterations` | `40` | 智能体迭代上限 |
| `screenshot_max_side` | `512` | 视觉截图降采样 |
| `reasoning_effort` | `low` | `low`/`high`/`max` |
| `ws_port` | `18777` | 桥接端口 |
| `language` | `zh` | 智能体系统提示词语言 |

## 卸载

运行 `uninstall.bat`（移除扩展；桥接数据保留在 `%APPDATA%\Aseprite\AIprite`）。

## 已知限制

- Aseprite 脚本 API 没有暴露文字渲染（无 `Image:drawText`），AI 无法直接往画布上写字。
- NIM 免费额度有限流，内容安全筛查偶有误判——AIprite 会自动退避重试并对历史做消毒处理。
- 超大画布（>2048px）的视觉截图会降采样。

## 许可

MIT — 见 [LICENSE](LICENSE)。
