# AIprite OpenCode 插件

让 OpenCode 直接驱动 Aseprite（无需任何 Aseprite 扩展，抗自动更新）。

## 安装

1. 把 `plugins/aiprite` 复制到你的 `.opencode/plugins/`（项目）或任意目录并在
   `~/.config/opencode/opencode.json` 的 `plugins` 里登记绝对路径。
2. 把 `skills/aseprite` 复制到 `.opencode/skills/` 或 `~/.config/opencode/skills/`。
3. （可选）指定 Aseprite 路径：`%APPDATA%\Aseprite\AIrite\opencode.json` 写
   `{ "aseprite_path": "D:/your/Aseprite/aseprite.exe" }`（不写则自动搜索）。

## 工具

- `aseprite.run` —— 在 Aseprite 里跑任意 Lua（批模式 = 完整 Lua API）
- `aseprite.preview` —— 导出 PNG 预览（模型可以亲眼检查画面）
- `aseprite.open` —— 在 GUI 打开文件
- `aseprite.status` —— 查看 exe 路径与版本
