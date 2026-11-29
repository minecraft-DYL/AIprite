-- ui.lua - AIprite dialogs: main panel, version manager, settings
local json = require("lib.json")
local Util = require("lib.util")
local Bridge = require("bridge")
local Versions = require("versions")

local UI = {}

local panel = nil
local panel_timer = nil
local session_id = nil

local function agent_launcher_path()
  local dir = Util.extension_dir() .. Util.SEP .. "agent"
  -- Rust driver: single exe, no Python needed. The VBS wrapper keeps the
  -- console window hidden (the exe is a console app so CLI use still works).
  local vbs = dir .. Util.SEP .. "aiprite-agent-hidden.vbs"
  if app.fs.isFile(vbs) then return vbs end
  local exe = dir .. Util.SEP .. "aiprite-agent.exe"
  if app.fs.isFile(exe) then return exe end
  -- legacy fallback: Python driver
  return Util.extension_dir() .. Util.SEP .. "AIprite Agent.cmd"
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
    app.alert { title = "AIprite", text = "Driver not found:\n" .. cmd, buttons = "OK" }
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

local function attachments_label()
  if #attachments == 0 then return "attachments: (none)" end
  local names = {}
  for i, a in ipairs(attachments) do
    names[#names + 1] = i .. "." .. app.fs.fileName(a)
  end
  return "attachments: " .. table.concat(names, ", ")
end

local function run_agent(mode)
  local d = panel.data
  local prompt = (mode == "review") and "" or (d.prompt or "")
  if mode ~= "review" and #prompt:gsub("%s", "") == 0 then
    app.alert { title = "AIprite", text = "Enter a prompt first.", buttons = "OK" }
    return
  end
  local cfg = Util.load_config()
  cfg.vision = d.vision
  Util.save_config(cfg)

  local dir, id = new_session_dir()
  session_id = id
  local request = {
    mode = mode or "run",
    prompt = prompt,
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
    panel:modify { id = "status", text = "agent running (session " .. id .. ") - see console window" }
  end
end

function UI.stop_session()
  local cur = Bridge.read_current_session()
  local dir = cur and cur.session or Bridge.bridge_root()
  local f = io.open(dir .. Util.SEP .. "stop", "wb")
  if f then f:write("stop"); f:close() end
  Bridge.set_status("stop requested")
  app.alert { title = "AIprite", text = "Stop signal written. The agent will stop before its next step.", buttons = "OK" }
end

function UI.show_panel()
  if panel then
    panel:close()
    panel = nil
    if panel_timer then panel_timer:stop(); panel_timer = nil end
  end
  local cfg = Util.load_config()
  panel = Dialog {
    title = "AIprite - AI Painter",
    onclose = function()
      if panel_timer then panel_timer:stop(); panel_timer = nil end
      panel = nil
    end
  }

  panel:label { id = "status", text = "bridge: starting...", focus = false }
  panel:separator { text = "Prompt" }
  panel:entry { id = "prompt", text = "", focus = true }
  panel:file { id = "attachfile", title = "Attach file (any type)", open = true }
  panel:button { id = "addattach", text = "+ Attach", onclick = function()
    local d = panel.data
    if d.attachfile and d.attachfile ~= "" then
      attachments[#attachments + 1] = d.attachfile
      panel:modify { id = "attachlabel", text = attachments_label() }
    end
  end }
  panel:button { id = "clearattach", text = "Clear", onclick = function()
    attachments = {}
    panel:modify { id = "attachlabel", text = attachments_label() }
  end }
  panel:label { id = "attachlabel", text = attachments_label() }
  panel:check { id = "vision", text = "Let the AI see the canvas (vision)", selected = cfg.vision ~= false }

  panel:separator { text = "Agent" }
  panel:button { id = "run", text = "Run Agent", focus = false, onclick = function() run_agent("run") end }
  panel:button { id = "review", text = "Suggest", onclick = function() run_agent("review") end }
  panel:button { id = "stop", text = "Stop", onclick = function() UI.stop_session() end }

  panel:separator { text = "More" }
  panel:button { id = "versions", text = "Versions", onclick = function() UI.show_versions() end }
  panel:button { id = "settings", text = "Settings", onclick = function() UI.show_settings() end }
  panel:button { id = "newsprite", text = "New 64x64", onclick = function()
    local s = Sprite(64, 64, ColorMode.RGB)
    app.activeSprite = s
  end }

  panel:label { id = "info", text = "NVIDIA NIM - z-ai/glm-5.3-flash (free)" }

  panel:show { wait = false }

  panel_timer = Timer {
    interval = 0.6,
    ontick = function()
      pcall(function()
        local st = read_file(Bridge.bridge_root() .. Util.SEP .. "status.json")
        local text = "bridge: idle"
        if st then
          local s = json.decode(st)
          if type(s) == "table" and s.status then text = s.status end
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
              local msg = ("Session %s done: %d iteration(s), %d version(s)."):format(session_id, sm.iterations or 0, sm.versions or 0)
              if sm.stopped_by_user then msg = msg .. " (stopped by user)" end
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
  local sprite = app.activeSprite
  if vdlg then vdlg:close(); vdlg = nil end
  vdlg = Dialog { title = "AIprite Versions", onclose = function() vdlg = nil end }
  if not sprite then
    vdlg:label { text = "No active sprite." }
    vdlg:show { wait = false }
    return
  end
  local list, items = version_items(sprite)
  local dir = Versions.dir_for(sprite)
  vdlg:label { text = "store: " .. dir }
  if #items == 0 then
    vdlg:label { text = "No versions yet. The agent saves one per generation." }
  end
  local combo = nil
  if #items > 0 then
    combo = vdlg:combobox { id = "vsel", option = items[#items], options = items }
  end
  vdlg:label { id = "vdetail", text = "" }
  vdlg:button { id = "vopen", text = "Open", onclick = function()
    if not combo then return end
    local sel = vdlg.data.vsel or ""
    local n = tonumber(sel:match("^v(%d+)"))
    if n then Versions.open(sprite, n) end
  end }
  vdlg:button { id = "vdel", text = "Delete", onclick = function()
    if not combo then return end
    local sel = vdlg.data.vsel or ""
    local n = tonumber(sel:match("^v(%d+)"))
    if n then
      Versions.delete(sprite, n)
      app.alert { title = "AIprite", text = ("v%02d deleted."):format(n), buttons = "OK" }
      vdlg:close()
      UI.show_versions()
    end
  end }
  vdlg:button { id = "vrefresh", text = "Refresh", onclick = function()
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
  local cfg = Util.load_config()
  local dlg = Dialog { title = "AIprite Settings" }
  dlg:entry { id = "model", label = "Model:", text = cfg.model or "" }
  dlg:entry { id = "vision_model", label = "Vision model (empty=same):", text = cfg.vision_model or "" }
  dlg:entry { id = "base_url", label = "Base URL:", text = cfg.base_url or "" }
  dlg:entry { id = "key_file", label = "Key file:", text = cfg.key_file or "" }
  dlg:entry { id = "key_field", label = "Key field:", text = cfg.key_field or "" }
  dlg:entry { id = "api_key", label = "API key (inline, optional):", text = cfg.api_key or "" }
  dlg:slider { id = "max_iterations", label = "Max iterations:", min = 1, max = 100, value = math.min(tonumber(cfg.max_iterations) or 40, 100) }
  dlg:slider { id = "screenshot_max_side", label = "Screenshot max side:", min = 128, max = 1024, value = math.min(tonumber(cfg.screenshot_max_side) or 512, 1024) }
  dlg:slider { id = "ws_port", label = "WS port:", min = 1024, max = 65535, value = math.min(tonumber(cfg.ws_port) or 18777, 65535) }
  dlg:combobox { id = "language", label = "Agent language:", option = cfg.language or "zh", options = { "zh", "en" } }
  dlg:check { id = "vision", text = "Vision enabled", selected = cfg.vision ~= false }
  dlg:button { id = "save", text = "Save", onclick = function()
    local d = dlg.data
    cfg.model = d.model
    cfg.vision_model = d.vision_model
    cfg.base_url = d.base_url
    cfg.key_file = d.key_file
    cfg.key_field = d.key_field
    cfg.api_key = d.api_key
    cfg.max_iterations = d.max_iterations
    cfg.screenshot_max_side = d.screenshot_max_side
    cfg.ws_port = d.ws_port
    cfg.language = d.language
    cfg.vision = d.vision
    Util.save_config(cfg)
    app.alert { title = "AIprite", text = "Settings saved to " .. Util.config_path(), buttons = "OK" }
    dlg:close()
  end }
  dlg:button { id = "cancel", text = "Cancel", onclick = function() dlg:close() end }
  dlg:show()
end

function UI.init(plugin)
  -- nothing extra yet; commands registered in main.lua
end

return UI
