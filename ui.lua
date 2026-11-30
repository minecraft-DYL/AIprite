-- ui.lua - AIprite dialogs: main panel, version manager, settings
-- Bilingual (zh/en) UI strings; language follows config.json "language"
local json = require("lib.json")
local Util = require("lib.util")
local Bridge = require("bridge")
local Versions = require("versions")

local UI = {}

-- this file sits at the extension root; derive paths from itself (Util.extension_dir
-- depends on _PLUGIN, which some builds don't set)
local HERE = debug.getinfo(1, "S").source:sub(2):match("^(.*)[\\/]") or "."

local panel = nil
local panel_timer = nil
local session_id = nil

-- ---------------- strings ------------------------------------------------------
-- zh = default; en = fallback for everything missing
local STR = {
  panel_title     = { zh = "AIprite - AI 画师", en = "AIprite - AI Painter" },
  bridge_starting = { zh = "桥接：启动中...", en = "bridge: starting..." },
  bridge_idle     = { zh = "桥接：空闲", en = "bridge: idle" },
  bridge_stopped  = { zh = "桥接：已停止", en = "bridge: stopped" },
  sec_prompt      = { zh = "提示词", en = "Prompt" },
  attach_title    = { zh = "选择附件（任意类型）", en = "Attach file (any type)" },
  attach_add      = { zh = "+ 添加附件", en = "+ Attach" },
  attach_clear    = { zh = "清除", en = "Clear" },
  attach_none     = { zh = "附件：无", en = "attachments: (none)" },
  attach_prefix   = { zh = "附件：", en = "attachments: " },
  vision_check    = { zh = "让 AI 看得见画布（视觉）", en = "Let the AI see the canvas (vision)" },
  sec_agent       = { zh = "智能体", en = "Agent" },
  run             = { zh = "开始作画", en = "Run Agent" },
  review          = { zh = "点评建议", en = "Suggest" },
  stop            = { zh = "停止", en = "Stop" },
  sec_more        = { zh = "更多", en = "More" },
  versions        = { zh = "版本管理", en = "Versions" },
  settings        = { zh = "设置", en = "Settings" },
  newsprite       = { zh = "新建 64×64", en = "New 64x64" },
  log_open        = { zh = "会话", en = "Sessions" },
  info_default    = { zh = "NVIDIA NIM - z-ai/glm-5.3-flash（免费）", en = "NVIDIA NIM - z-ai/glm-5.3-flash (free)" },
  need_prompt     = { zh = "请先输入提示词。", en = "Enter a prompt first." },
  driver_missing  = { zh = "找不到驱动：", en = "Driver not found:" },
  agent_running   = { zh = "智能体运行中（会话 %s），画布上直接看效果", en = "agent running (session %s) - see canvas" },
  stop_confirm    = { zh = "确定要停止当前会话吗？", en = "Stop the current session?" },
  stop_yes        = { zh = "停止", en = "Stop" },
  stop_no         = { zh = "继续跑", en = "Keep going" },
  stop_written    = { zh = "已写入停止信号，智能体会在下一步前停下。", en = "Stop signal written. The agent will stop before its next step." },
  session_done    = { zh = "会话 %s 完成：%d 轮迭代，%d 个版本。", en = "Session %s done: %d iteration(s), %d version(s)." },
  stopped_by_user = { zh = "（已手动停止）", en = "(stopped by user)" },
  -- phases from the agent's state.json
  ph_starting     = { zh = "启动中", en = "starting" },
  ph_thinking     = { zh = "思考中（第 %d/%d 轮）", en = "thinking (iter %d/%d)" },
  ph_executing    = { zh = "作画中（第 %d 轮，%d 个操作）", en = "executing (iter %d, %d actions)" },
  ph_looking      = { zh = "观察画布（第 %d 轮）", en = "looking (iter %d)" },
  ph_done         = { zh = "已完成", en = "done" },
  -- version manager
  vdlg_title      = { zh = "AIprite 版本管理", en = "AIprite Versions" },
  v_no_sprite     = { zh = "没有活动精灵。", en = "No active sprite." },
  v_store         = { zh = "存储位置：", en = "store: " },
  v_empty         = { zh = "还没有版本。AI 每完成一代会自动保存一个。", en = "No versions yet. The agent saves one per generation." },
  v_open          = { zh = "打开", en = "Open" },
  v_delete        = { zh = "删除", en = "Delete" },
  v_refresh       = { zh = "刷新", en = "Refresh" },
  v_deleted       = { zh = "v%02d 已删除。", en = "v%02d deleted." },
  -- sessions
  sess_title      = { zh = "AIprite 会话", en = "AIprite Sessions" },
  sess_new        = { zh = "＋ 新建对话", en = "+ New chat" },
  sess_delete     = { zh = "删除", en = "Delete" },
  sess_delete_confirm = { zh = "删除会话 %s？\n（若正在运行会先发停止信号；删除不可恢复）", en = "Delete session %s?\n(running agents get a stop signal first; this cannot be undone)" },
  sess_deleted    = { zh = "会话已删除。", en = "Session deleted." },
  sess_prompt_prefix = { zh = "提示词：", en = "Prompt: " },
  sess_finished   = { zh = "该会话已结束——选一个绘画中的会话，或在主面板点「开始作画」新开一个。", en = "That session has ended - pick a running one, or start a new chat with Run Agent." },
  log_send        = { zh = "发送", en = "Send" },
  log_say         = { zh = "对 AI 说（下一轮生效）", en = "Say something to the AI (applies next turn)" },
  log_live        = { zh = "实时日志（最新在最后）：", en = "live log (newest last):" },
  log_no_session  = { zh = "没有正在运行的会话。先点「开始作画」。", en = "No running session. Click Run Agent first." },
  log_empty       = { zh = "（还没有日志——AI 开口后这里会显示它的原话和工具调用）", en = "(no log yet - the AI's words and tool calls appear here)" },
  sess_none_yet   = { zh = "（还没有会话）", en = "(no sessions yet)" },
  -- settings
  sdlg_title      = { zh = "AIprite 设置", en = "AIprite Settings" },
  s_model         = { zh = "模型：", en = "Model:" },
  s_vision_model  = { zh = "视觉模型（留空=同模型）：", en = "Vision model (empty=same):" },
  s_base_url      = { zh = "API 地址：", en = "Base URL:" },
  s_key_file      = { zh = "密钥文件：", en = "Key file:" },
  s_key_field     = { zh = "密钥字段：", en = "Key field:" },
  s_api_key       = { zh = "API 密钥（可选，直接填）：", en = "API key (inline, optional):" },
  s_max_iters     = { zh = "最大迭代轮数：", en = "Max iterations:" },
  s_shot_side     = { zh = "截图最长边：", en = "Screenshot max side:" },
  s_ws_port       = { zh = "WS 端口：", en = "WS port:" },
  s_language      = { zh = "界面/AI 语言：", en = "UI/Agent language:" },
  s_vision        = { zh = "启用视觉", en = "Vision enabled" },
  s_auto_open     = { zh = "启动时自动打开面板", en = "Auto-open panel on startup" },
  s_save          = { zh = "保存", en = "Save" },
  s_cancel        = { zh = "取消", en = "Cancel" },
  s_saved         = { zh = "设置已保存到 ", en = "Settings saved to " },
}

local ui_lang = "zh"
local function t(key)
  local entry = STR[key]
  if not entry then return key end
  return entry[ui_lang] or entry.en or key
end

local function refresh_lang()
  local ok, cfg = pcall(function() return Util.load_config() end)
  ui_lang = (ok and cfg and cfg.language == "en") and "en" or "zh"
end

local function agent_launcher_path()
  local dir = HERE .. Util.SEP .. "agent"
  -- Rust driver: single exe, no Python needed. The VBS wrapper keeps the
  -- console window hidden (the exe is a console app so CLI use still works).
  local vbs = dir .. Util.SEP .. "aiprite-agent-hidden.vbs"
  if app.fs.isFile(vbs) then return vbs end
  local exe = dir .. Util.SEP .. "aiprite-agent.exe"
  if app.fs.isFile(exe) then return exe end
  -- legacy fallback: Python driver
  return HERE .. Util.SEP .. "AIprite Agent.cmd"
end

local function new_session_dir()
  local id = os.date("%Y%m%d-%H%M%S")
  local dir = Bridge.bridge_root() .. Util.SEP .. "sessions" .. Util.SEP .. id
  Util.ensure_dir(dir)
  return dir, id
end

local function launch_driver()
  local cmd = agent_launcher_path()
  if not app.fs.isFile(cmd) then
    app.alert { title = "AIprite", text = t("driver_missing") .. "\n" .. cmd, buttons = "OK" }
    return false
  end
  app.command.Launch { path = cmd }
  return true
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local d = f:read("*a")
  f:close()
  return d
end

-- ---------------- main panel --------------------------------------------------

local attachments = {}
local style_names = {}
local style_ids = {}

local function attachments_label()
  if #attachments == 0 then return t("attach_none") end
  local names = {}
  for i, a in ipairs(attachments) do
    names[#names + 1] = i .. "." .. app.fs.fileName(a)
  end
  return t("attach_prefix") .. table.concat(names, ", ")
end

local function run_agent(mode)
  local d = panel.data
  local prompt = (mode == "review") and "" or (d.prompt or "")
  if mode ~= "review" and #prompt:gsub("%s", "") == 0 then
    app.alert { title = "AIprite", text = t("need_prompt"), buttons = "OK" }
    return
  end
  local cfg = Util.load_config()
  cfg.vision = d.vision
  -- remember the picked style preset (id -> config.style)
  if d.style and style_ids and #style_ids > 0 then
    for i, name in ipairs(style_names) do
      if name == d.style then
        cfg.style = style_ids[i]
        break
      end
    end
  end
  Util.save_config(cfg)

  local dir, id = new_session_dir()
  session_id = id
  local request = {
    mode = mode or "run",
    prompt = prompt,
    style = cfg.style or "default",
    language = cfg.language or "zh",
    vision = d.vision,
    created = os.date("%Y-%m-%d %H:%M:%S"),
    attachments = attachments
  }
  local f = io.open(dir .. Util.SEP .. "request.json", "wb")
  if f then f:write(json.encode(request)); f:close() end
  Bridge.set_session(dir, d.vision)
  Bridge.set_status("session " .. id .. " launched")
  if launch_driver() then
    panel:modify { id = "status", text = t("agent_running"):format(id) }
  end
end

function UI.stop_session()
  local res = app.alert {
    title = "AIprite",
    text = t("stop_confirm"),
    buttons = { t("stop_yes"), t("stop_no") }
  }
  if res ~= 1 then return end
  local cur = Bridge.read_current_session()
  local dir = cur and cur.session or Bridge.bridge_root()
  local f = io.open(dir .. Util.SEP .. "stop", "wb")
  if f then f:write("stop"); f:close() end
  Bridge.set_status("stop requested")
  app.alert { title = "AIprite", text = t("stop_written"), buttons = "OK" }
end

-- translate one agent phase (state.json) into a human string
local function phase_text(st)
  if type(st) ~= "table" then return nil end
  local phase = st.phase
  if phase == "thinking" then
    return t("ph_thinking"):format(st.iteration or 0, st.max_iterations or 0)
  elseif phase == "executing" then
    return t("ph_executing"):format(st.iteration or 0, st.actions or 1)
  elseif phase == "looking" then
    return t("ph_looking"):format(st.iteration or 0)
  elseif phase == "done" then
    return t("ph_done")
  elseif phase == "starting" then
    return t("ph_starting")
  end
  return nil
end

function UI.show_panel()
  refresh_lang()
  if panel then
    panel:close()
    panel = nil
    if panel_timer then panel_timer:stop(); panel_timer = nil end
  end
  local cfg = Util.load_config()
  panel = Dialog {
    title = t("panel_title"),
    onclose = function()
      if panel_timer then panel_timer:stop(); panel_timer = nil end
      panel = nil
    end
  }

  panel:label { id = "status", text = t("bridge_starting"), focus = false }
  panel:separator { text = t("sec_prompt") }
  -- style preset picker (styles.json in the extension root)
  style_names = {}
  style_ids = {}
  local style_default = 1
  local ok_doc, doc = pcall(function()
    local raw = read_file(HERE .. Util.SEP .. "styles.json")
    return raw and json.decode(raw) or nil
  end)
  if ok_doc and type(doc) == "table" and type(doc.presets) == "table" then
    for i, p in ipairs(doc.presets) do
      style_names[#style_names + 1] = p.name or p.id
      style_ids[#style_ids + 1] = p.id
      if p.id == (cfg.style or "default") then style_default = i end
    end
  end
  if #style_names > 0 then
    panel:combobox { id = "style", option = style_names[style_default], options = style_names }
  end
  panel:entry { id = "prompt", text = "", focus = true }
  panel:file { id = "attachfile", title = t("attach_title"), open = true }
  panel:button { id = "addattach", text = t("attach_add"), onclick = function()
    local d = panel.data
    if d.attachfile and d.attachfile ~= "" then
      attachments[#attachments + 1] = d.attachfile
      panel:modify { id = "attachlabel", text = attachments_label() }
    end
  end }
  panel:button { id = "clearattach", text = t("attach_clear"), onclick = function()
    attachments = {}
    panel:modify { id = "attachlabel", text = attachments_label() }
  end }
  panel:label { id = "attachlabel", text = attachments_label() }
  panel:check { id = "vision", text = t("vision_check"), selected = cfg.vision ~= false }

  panel:separator { text = t("sec_agent") }
  panel:button { id = "run", text = t("run"), focus = false, onclick = function() run_agent("run") end }
  panel:button { id = "review", text = t("review"), onclick = function() run_agent("review") end }
  panel:button { id = "stop", text = t("stop"), onclick = function() UI.stop_session() end }

  panel:separator { text = t("sec_more") }
  panel:button { id = "versions", text = t("versions"), onclick = function() UI.show_versions() end }
  panel:button { id = "logchat", text = t("log_open"), onclick = function() UI.show_sessions() end }
  panel:button { id = "settings", text = t("settings"), onclick = function() UI.show_settings() end }
  panel:button { id = "newsprite", text = t("newsprite"), onclick = function()
    local s = Sprite(64, 64, ColorMode.RGB)
    app.activeSprite = s
  end }

  panel:label { id = "info", text = t("info_default") }

  panel:show { wait = false }

  panel_timer = Timer {
    interval = 0.6,
    ontick = function()
      pcall(function()
        -- live phase from the agent's state.json (beats static status)
        local text = nil
        if session_id then
          local sdir = Bridge.bridge_root() .. Util.SEP .. "sessions" .. Util.SEP .. session_id
          local raw = read_file(sdir .. Util.SEP .. "state.json")
          if raw then
            local ok, st = pcall(json.decode, raw)
            if ok then text = phase_text(st) end
          end
        end
        if not text then
          local st = read_file(Bridge.bridge_root() .. Util.SEP .. "status.json")
          text = t("bridge_idle")
          if st then
            local s = json.decode(st)
            if type(s) == "table" and s.status then
              if s.status == "bridge stopped" then text = t("bridge_stopped")
              else text = s.status end
            end
          end
        end
        if Bridge.get_status().ws then text = text .. " [ws]" end
        panel:modify { id = "status", text = text }
        -- show latest suggestion / summary if present
        if session_id then
          local dir = Bridge.bridge_root() .. Util.SEP .. "sessions" .. Util.SEP .. session_id
          local summ = read_file(dir .. Util.SEP .. "summary.json")
          if summ then
            local sm = json.decode(summ)
            if type(sm) == "table" and not sm.reported then
              sm.reported = true
              local msg = t("session_done"):format(session_id, sm.iterations or 0, sm.versions or 0)
              if sm.stopped_by_user then msg = msg .. " " .. t("stopped_by_user") end
              if sm.finish and sm.finish.summary then msg = msg .. "\n" .. Util.truncate(sm.finish.summary, 220) end
              panel:modify { id = "info", text = Util.truncate(msg, 240) }
              local wf = io.open(dir .. Util.SEP .. "summary.json", "wb")
              if wf then wf:write(json.encode(sm)); wf:close() end
            end
          end
        end
      end)
    end
  }
  panel_timer:start()
end

-- ---------------- version manager ----------------------------------------------

local vdlg = nil

local function version_items(sprite)
  local list = Versions.list(sprite)
  local items = {}
  for _, m in ipairs(list) do
    items[#items + 1] = string.format("v%02d  %s  %s  %s", m.n, m.time or "", m.size or "", m.label or "")
  end
  return list, items
end

function UI.show_versions()
  refresh_lang()
  local sprite = app.activeSprite
  if vdlg then vdlg:close(); vdlg = nil end
  vdlg = Dialog { title = t("vdlg_title"), onclose = function() vdlg = nil end }
  if not sprite then
    vdlg:label { text = t("v_no_sprite") }
    vdlg:show { wait = false }
    return
  end
  local list, items = version_items(sprite)
  local dir = Versions.dir_for(sprite)
  vdlg:label { text = t("v_store") .. dir }
  if #items == 0 then
    vdlg:label { text = t("v_empty") }
  end
  local combo = nil
  if #items > 0 then
    combo = vdlg:combobox { id = "vsel", option = items[#items], options = items }
  end
  vdlg:label { id = "vdetail", text = "" }
  vdlg:button { id = "vopen", text = t("v_open"), onclick = function()
    if not combo then return end
    local sel = vdlg.data.vsel or ""
    local n = tonumber(sel:match("^v(%d+)"))
    if n then Versions.open(sprite, n) end
  end }
  vdlg:button { id = "vdel", text = t("v_delete"), onclick = function()
    if not combo then return end
    local sel = vdlg.data.vsel or ""
    local n = tonumber(sel:match("^v(%d+)"))
    if n then
      Versions.delete(sprite, n)
      app.alert { title = "AIprite", text = t("v_deleted"):format(n), buttons = "OK" }
      vdlg:close()
      UI.show_versions()
    end
  end }
  vdlg:button { id = "vrefresh", text = t("v_refresh"), onclick = function()
    vdlg:close()
    UI.show_versions()
  end }
  vdlg:show { wait = false }
  if combo and #list > 0 then
    local last = list[#list]
    vdlg:modify { id = "vdetail", text = Util.truncate(("v%02d %s | eval: %s"):format(last.n, last.time or "", last.evaluation or "(none)"), 200) }
  end
end

-- ---------------- settings -------------------------------------------------------

function UI.show_settings()
  refresh_lang()
  local cfg = Util.load_config()
  local dlg = Dialog { title = t("sdlg_title") }
  dlg:entry { id = "model", label = t("s_model"), text = cfg.model or "" }
  dlg:entry { id = "vision_model", label = t("s_vision_model"), text = cfg.vision_model or "" }
  dlg:entry { id = "base_url", label = t("s_base_url"), text = cfg.base_url or "" }
  dlg:entry { id = "key_file", label = t("s_key_file"), text = cfg.key_file or "" }
  dlg:entry { id = "key_field", label = t("s_key_field"), text = cfg.key_field or "" }
  dlg:entry { id = "api_key", label = t("s_api_key"), text = cfg.api_key or "" }
  -- plain number entries (sliders were clunky for exact values)
  dlg:entry { id = "max_iterations", label = t("s_max_iters"), text = tostring(cfg.max_iterations or 40) }
  dlg:entry { id = "screenshot_max_side", label = t("s_shot_side"), text = tostring(cfg.screenshot_max_side or 512) }
  dlg:entry { id = "ws_port", label = t("s_ws_port"), text = tostring(cfg.ws_port or 18777) }
  dlg:combobox { id = "language", label = t("s_language"), option = cfg.language or "zh", options = { "zh", "en" } }
  dlg:check { id = "vision", text = t("s_vision"), selected = cfg.vision ~= false }
  dlg:check { id = "auto_open_panel", text = t("s_auto_open"), selected = cfg.auto_open_panel ~= false }
  dlg:button { id = "save", text = t("s_save"), onclick = function()
    local d = dlg.data
    cfg.model = d.model
    cfg.vision_model = d.vision_model
    cfg.base_url = d.base_url
    cfg.key_file = d.key_file
    cfg.key_field = d.key_field
    cfg.api_key = d.api_key
    -- numbers: keep the old value when the input isn't a valid number
    cfg.max_iterations = tonumber(d.max_iterations) or cfg.max_iterations or 40
    cfg.screenshot_max_side = tonumber(d.screenshot_max_side) or cfg.screenshot_max_side or 512
    cfg.ws_port = tonumber(d.ws_port) or cfg.ws_port or 18777
    cfg.language = d.language
    cfg.vision = d.vision
    cfg.auto_open_panel = d.auto_open_panel
    Util.save_config(cfg)
    app.alert { title = "AIprite", text = t("s_saved") .. Util.config_path(), buttons = "OK" }
    dlg:close()
  end }
  dlg:button { id = "cancel", text = t("s_cancel"), onclick = function() dlg:close() end }
  dlg:show()
end

-- ---------------- sessions (chat-style manager) ---------------------------------

local sdlg = nil
local sdlg_timer = nil
local sessions_list = {}    -- scanned session infos, newest first
local sessions_sel_dir = nil
local LOG_LINES = 22        -- rendered console lines (wrapped)
local LOG_WIDTH = 46        -- display columns per line (CJK counts 2)

-- wrap text into display-width chunks; CJK chars count as 2 columns
local function wrap_log_text(text, width)
  text = Util.utf8_safe(text)  -- invalid bytes would crash the font layout
  local out = {}
  local line = ""
  local w = 0
  local ok = pcall(function()
    for _, code in utf8.codes(text) do
      local ch = utf8.char(code)
      if ch == "\n" then
        out[#out + 1] = line
        line = ""
        w = 0
      else
        line = line .. ch
        w = w + (#ch > 1 and 2 or 1)
        if w >= width then
          out[#out + 1] = line
          line = ""
          w = 0
        end
      end
    end
  end)
  if not ok then
    -- non-utf8 fallback: byte chunks
    for i = 1, #text, width do out[#out + 1] = text:sub(i, i + width - 1) end
    return out
  end
  if #line > 0 or #out == 0 then out[#out + 1] = line end
  return out
end

-- turn one log.jsonl entry into prefixed text (nil = skip)
local function log_entry_text(v)
  if v.t == "think" then
    return "[思考] " .. (v.text or "")
  elseif v.t == "ai" then
    local txt = "[AI] " .. (v.text or "")
    if v.tools and #v.tools > 0 then
      txt = txt .. "（工具: " .. table.concat(v.tools, ", ") .. "）"
    end
    return txt
  elseif v.t == "run" then
    local parts = {}
    if v.calls then
      for _, c in ipairs(v.calls) do
        parts[#parts + 1] = tostring(c.tool) .. " → " .. tostring(c.result or "")
      end
    end
    return "[工具] " .. table.concat(parts, " | ")
  elseif v.t == "user" then
    return "[你] " .. (v.text or "")
  elseif v.t == "search" then
    return "[搜索] " .. (v.kind or "?") .. ": " .. (v.query or "") .. " → " .. Util.truncate(v.result or "", 120)
  elseif v.t == "style" then
    return "[风格] 已加载预设: " .. (v.name or v.id or "?")
  end
  return nil
end

-- delete a whole session dir (stop a running agent first)
local function delete_session_dir(dir)
  -- stop signal: a running agent exits before its next step
  pcall(function()
    local f = io.open(dir .. Util.SEP .. "stop", "wb")
    if f then f:write("stop"); f:close() end
  end)
  for _, name in ipairs(app.fs.listFiles(dir)) do
    local p = dir .. Util.SEP .. name
    if app.fs.isDirectory(p) then
      for _, f2 in ipairs(app.fs.listFiles(p)) do
        pcall(os.remove, p .. Util.SEP .. f2)
      end
      pcall(function() app.fs.removeDirectory(p) end)
      if app.fs.isDirectory(p) then pcall(os.remove, p) end
    else
      pcall(os.remove, p)
    end
  end
  pcall(function() app.fs.removeDirectory(dir) end)
  if app.fs.isDirectory(dir) then pcall(os.remove, dir) end
  return not app.fs.isDirectory(dir)
end

-- open (or refresh) the sessions dialog for the given list + selection

-- one session dir -> {dir, name, label, status, prompt, running}
local function session_info(dir)
  local name = app.fs.fileName(dir)
  local state = nil
  local summ = nil
  local req = nil
  do
    local a = read_file(dir .. Util.SEP .. "state.json")
    if a then local ok, v = pcall(json.decode, a); if ok then state = v end end
    local b = read_file(dir .. Util.SEP .. "summary.json")
    if b then local ok, v = pcall(json.decode, b); if ok then summ = v end end
    local c = read_file(dir .. Util.SEP .. "request.json")
    if c then local ok, v = pcall(json.decode, c); if ok then req = v end end
  end
  local status, running = nil, false
  if type(summ) == "table" and summ.stop_reason then
    local sr = summ.stop_reason
    if sr == "finish" then status = "√ 完成"
    elseif sr == "stopped_by_user" or sr == "ctrl_c" then status = "■ 已停止"
    elseif sr == "api_error" then status = "✗ 失败"
    else status = "已结束" end
  elseif type(state) == "table" and state.phase then
    if state.phase == "done" then
      status = "已完成"
    else
      status = "● " .. (phase_text(state) or tostring(state.phase))
      running = true
    end
  else
    status = "○ 未启动"
    running = true  -- request written, agent starting up
  end
  local prompt = (type(req) == "table" and type(req.prompt) == "string") and req.prompt or ""
  local shown_name = name
  if #name == 15 and name:match("^%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d$") then
    shown_name = name:sub(5, 6) .. "-" .. name:sub(7, 8) .. " " .. name:sub(10, 11) .. ":" .. name:sub(12, 13)
  end
  local label = string.format("%s | %s | %s", shown_name, status, Util.truncate((prompt:gsub("[\r\n]+", " ")), 30))
  return { dir = dir, name = name, label = label, status = status, prompt = prompt, running = running }
end

-- all known sessions, newest first
local function scan_sessions()
  local dirs = {}
  local cur = Bridge.read_current_session()
  if cur and cur.session and app.fs.isDirectory(cur.session) then
    dirs[#dirs + 1] = cur.session
  end
  local root = Bridge.bridge_root() .. Util.SEP .. "sessions"
  if app.fs.isDirectory(root) then
    for _, name in ipairs(app.fs.listFiles(root)) do
      local d = root .. Util.SEP .. name
      if app.fs.isDirectory(d) then dirs[#dirs + 1] = d end
    end
  end
  table.sort(dirs, function(a, b) return a > b end)
  local seen, list = {}, {}
  for _, d in ipairs(dirs) do
    if not seen[d] then
      seen[d] = true
      list[#list + 1] = session_info(d)
    end
  end
  return list
end
local function open_sessions_dialog(sel_dir)
  if sdlg then
    if sdlg_timer then sdlg_timer:stop(); sdlg_timer = nil end
    sdlg:close()
    sdlg = nil
  end
  sdlg = Dialog {
    title = t("sess_title"),
    onclose = function()
      if sdlg_timer then sdlg_timer:stop(); sdlg_timer = nil end
      sdlg = nil
    end
  }

  -- session picker + new chat (combobox needs >=1 option; guard it)
  local options = {}
  for i, s in ipairs(sessions_list) do options[i] = s.label end
  if #options == 0 then
    options[1] = t("sess_none_yet")
  end
  local sel_label = nil
  for _, s in ipairs(sessions_list) do
    if s.dir == sel_dir then sel_label = s.label break end
  end
  sdlg:combobox {
    id = "sess",
    option = sel_label or options[1],
    options = options,
    onchange = function()
      local d = sdlg and sdlg.data or nil
      local picked = d and d.sess or nil
      for _, s in ipairs(sessions_list) do
        if s.label == picked then sessions_sel_dir = s.dir break end
      end
    end
  }
  sdlg:button { id = "newchat", text = t("sess_new"), onclick = function()
    if panel then panel:modify { id = "prompt", text = "" } end
    sessions_sel_dir = nil
    if sdlg then sdlg:close() end
  end }
  sdlg:button { id = "sessdel", text = t("sess_delete"), onclick = function()
    local d = sdlg and sdlg.data or nil
    local picked = d and d.sess or nil
    local target = nil
    for _, s in ipairs(sessions_list) do
      if s.label == picked then target = s.dir break end
    end
    if not target then return end
    local res = app.alert {
      title = "AIprite",
      text = t("sess_delete_confirm"):format(app.fs.fileName(target)),
      buttons = { t("sess_delete"), t("s_cancel") }
    }
    if res ~= 1 then return end
    if delete_session_dir(target) then
      if sessions_sel_dir == target then sessions_sel_dir = nil end
      app.alert { title = "AIprite", text = t("sess_deleted"), buttons = "OK" }
      if sdlg then sdlg:close() end
      UI.show_sessions()
    else
      app.alert { title = "AIprite", text = "delete failed (file in use?)", buttons = "OK" }
    end
  end }
  if sdlg.newrow then sdlg:newrow() end
  sdlg:label { id = "sessstatus", text = "" }
  if sdlg.newrow then sdlg:newrow() end
  sdlg:label { id = "sessprompt", text = "" }
  if sdlg.newrow then sdlg:newrow() end

  sdlg:label { id = "loghint", text = t("log_empty") }
  if sdlg.newrow then sdlg:newrow() end
  for i = 1, LOG_LINES do
    sdlg:label { id = "logline" .. i, text = "" }
    if sdlg.newrow then sdlg:newrow() end  -- Aseprite flows widgets horizontally without this
  end
  sdlg:label { id = "logwidth", text = string.rep("—", 48) }
  if sdlg.newrow then sdlg:newrow() end

  sdlg:separator { text = t("log_say") }
  sdlg:entry { id = "chat", text = "", focus = true }
  sdlg:button { id = "send", text = t("log_send"), onclick = function()
    local d = sdlg and sdlg.data or nil
    local txt = ((d and d.chat) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #txt == 0 or not sessions_sel_dir then return end
    if app.fs.isFile(sessions_sel_dir .. Util.SEP .. "summary.json") then
      app.alert { title = "AIprite", text = t("sess_finished"), buttons = "OK" }
      return
    end
    local f = io.open(sessions_sel_dir .. Util.SEP .. "inbox.jsonl", "a")
    if f then
      f:write(json.encode({ t = "user", text = txt }) .. "\n")
      f:close()
    end
    sdlg:modify { id = "chat", text = "" }
  end }
  if sdlg.newrow then sdlg:newrow() end

  sdlg:show { wait = false }

  sdlg_timer = Timer {
    interval = 0.5,
    ontick = function()
      pcall(function()
        if not sdlg then return end
        -- follow the combobox selection even if onchange missed
        local d = sdlg.data
        local picked = d and d.sess or nil
        for _, s in ipairs(sessions_list) do
          if s.label == picked then sessions_sel_dir = s.dir break end
        end
        local dir = sessions_sel_dir
        -- status + prompt of the selected session
        local status = ""
        local ptit = ""
        for _, s in ipairs(sessions_list) do
          if s.dir == dir then
            status = s.status
            ptit = t("sess_prompt_prefix") .. s.prompt
            break
          end
        end
        sdlg:modify { id = "sessstatus", text = status }
        sdlg:modify { id = "sessprompt", text = Util.truncate(ptit, 60) }
        -- log view
        local lines = {}
        if dir then
          local raw = read_file(dir .. Util.SEP .. "log.jsonl")
          if raw then
            for line in raw:gmatch("[^\r\n]+") do lines[#lines + 1] = line end
          end
        end
        if #lines == 0 then
          sdlg:modify { id = "loghint", text = t("log_empty") }
        else
          sdlg:modify { id = "loghint", text = t("log_live") }
        end
        local console = {}
        for i = 1, #lines do
          local ok, v = pcall(json.decode, lines[i])
          if ok and type(v) == "table" then
            local txt = log_entry_text(v)
            if txt then
              for _, w in ipairs(wrap_log_text(txt, LOG_WIDTH)) do
                console[#console + 1] = w
              end
              console[#console + 1] = ""
            end
          end
        end
        local start = math.max(1, #console - LOG_LINES + 1)
        for i = 1, LOG_LINES do
          sdlg:modify { id = "logline" .. i, text = console[start + i - 1] or "" }
        end
      end)
    end
  }
  sdlg_timer:start()
end

function UI.show_sessions()
  refresh_lang()
  local ok, err = pcall(function()
    sessions_list = scan_sessions()
    -- default selection: newest running session, else newest of all
    local sel = nil
    for _, s in ipairs(sessions_list) do
      if s.running then sel = s.dir break end
    end
    sel = sel or (sessions_list[1] and sessions_list[1].dir) or nil
    sessions_sel_dir = sel
    open_sessions_dialog(sel)
  end)
  if not ok then
    app.alert { title = "AIprite", text = "sessions dialog error: " .. tostring(err), buttons = "OK" }
  end
end
function UI.init(plugin)
  -- nothing extra yet; commands registered in main.lua
end

return UI
