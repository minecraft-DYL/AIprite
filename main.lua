-- main.lua - AIprite entry point (extension script; runs at every Aseprite start)
local this_dir = (function()
  if type(_PLUGIN) == "table" and type(_PLUGIN.path) == "string" then return _PLUGIN.path end
  local ok, info = pcall(debug.getinfo, 1, "S")
  if ok and info and info.source and info.source:sub(1, 1) == "@" then
    return info.source:sub(2):match("^(.*)[\\/][^\\/]+$") or "."
  end
  return "."
end)()

-- extension modules live at the extension root (Aseprite's require resolves
-- relative to the extension dir); make sure our folder wins
package.path = this_dir .. "/?.lua;" .. this_dir .. "/lib/?.lua;" .. package.path

local Util = require("lib.util")
local ui = require("ui")
local Bridge = require("bridge")

function init(plugin)
  Util.log("extension init")
  -- commands live in File > Scripts (group id "file_scripts" in gui.xml;
  -- "view_scripts" does not exist, commands registered there show nowhere)
  plugin:newMenuSeparator { group = "file_scripts" }

  plugin:newCommand {
    id = "AIprite-OpenPanel",
    title = "AIprite: AI 画师面板 / AI Painter Panel",
    group = "file_scripts",
    onclick = function() ui.show_panel() end
  }

  plugin:newCommand {
    id = "AIprite-Versions",
    title = "AIprite: 版本管理 / Version Manager",
    group = "file_scripts",
    onclick = function() ui.show_versions() end
  }

  plugin:newCommand {
    id = "AIprite-StopSession",
    title = "AIprite: 停止会话 / Stop Agent Session",
    group = "file_scripts",
    onclick = function() ui.stop_session() end
  }

  -- start the bridge (WS + timer) right away so externally-launched driver
  -- sessions are picked up without opening the panel
  Bridge.start()

  ui.init(plugin)

  -- open the painter panel automatically so it's discoverable; the keyboard
  -- shortcut may not be imported when the extension is copied in manually.
  -- opt out with "auto_open_panel": false in config.json
  local ok, cfg = pcall(function() return Util.load_config() end)
  if ok and cfg and cfg.auto_open_panel ~= false then
    pcall(function() ui.show_panel() end)
  end
end

function exit(plugin)
  pcall(function() Bridge.stop() end)
end
