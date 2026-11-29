-- executor.lua - executes action batches sent by the agent driver
local Util = require("lib.util")
local Tools = require("tools")
local Versions = require("versions")

local Executor = {}

-- ctx factories ---------------------------------------------------------------
-- session_dir: where screenshots live for this session (created by caller)

function Executor.make_ctx(session_dir, cfg)
  local ctx = {}
  ctx.session_dir = session_dir
  ctx.cfg = cfg
  ctx.finish_requested = nil
  ctx.actions_executed = 0

  function ctx.sprite()
    local s = app.activeSprite
    if not s then
      s = Sprite(64, 64, ColorMode.RGB)
      app.activeSprite = s
    end
    return s
  end

  -- export flattened current frame as png, downscaled if needed.
  -- Composites layers in Lua (RGB) + Image:saveAs - independent from the
  -- editor's render state, so it works in GUI and batch mode alike.
  function ctx.screenshot(max_side_override)
    local s = ctx.sprite()
    if not s then error("no active sprite") end
    Util.ensure_dir(session_dir)
    local max_side = max_side_override and max_side_override > 0 and max_side_override
      or (tonumber(ctx.cfg.screenshot_max_side) or 512)
    local norm = session_dir:gsub("/", "\\")
    local fnum = 1
    if app.frame and app.frame.sprite == s then fnum = app.frame.frameNumber end
    local comp = Image(s.width, s.height, ColorMode.RGB)
    -- transparency = checkerboard (what the user sees in the editor), so the
    -- model never mistakes an empty canvas for a black-filled one
    local cell = 8
    for yy = 0, s.height - 1 do
      for xx = 0, s.width - 1 do
        local odd = (math.floor(xx / cell) + math.floor(yy / cell)) % 2 == 1
        comp:drawPixel(xx, yy, app.pixelColor.rgba(odd and 204 or 255, odd and 204 or 255, odd and 204 or 255, 255))
      end
    end
    for _, layer in ipairs(s.layers) do
      if layer.isVisible then
        local cel = layer:cel(fnum)
        if cel and cel.image then
          comp:drawImage(cel.image, cel.position.x, cel.position.y, layer.opacity)
        end
      end
    end
    local w, h = s.width, s.height
    if math.max(w, h) > max_side then
      local scale = max_side / math.max(w, h)
      local nw = math.max(1, math.floor(w * scale + 0.5))
      local nh = math.max(1, math.floor(h * scale + 0.5))
      comp:resize(nw, nh)
      w, h = nw, nh
    end
    local final = norm .. Util.SEP .. "shot.png"
    comp:saveAs(final)
    if not app.fs.isFile(final) then
      app.refresh()
      comp:saveAs(final)
    end
    if not app.fs.isFile(final) then
      error("screenshot save failed: " .. final)
    end
    return final, w, h
  end

  function ctx.save_version(label, evaluation)
    local s = ctx.sprite()
    if not s then error("no active sprite") end
    local msg, n, base = Versions.save(s, label, evaluation)
    ctx.last_version = n
    return msg .. " [" .. s.width .. "x" .. s.height .. ", " .. #s.frames .. " frames]"
  end

  return ctx
end

-- execute one action table {tool=..., args={...}} -> result string
local function execute_action(action, ctx)
  if type(action) ~= "table" then return "ERROR: action is not a table" end
  local name = action.tool or action.name or action.action
  if not name then return "ERROR: action missing 'tool'" end
  local t = Tools.get(name)
  if not t then return "ERROR: unknown tool '" .. tostring(name) .. "'" end
  local args = action.args or action.arguments or {}
  if type(args) == "string" then
    local json = require("lib.json")
    local parsed = json.decode(args)
    if type(parsed) == "table" then args = parsed else args = {} end
  end
  local ok, res = pcall(t.exec, args, ctx)
  ctx.actions_executed = ctx.actions_executed + 1
  if ok then
    if type(res) == "table" then
      local json = require("lib.json")
      return json.encode(res)
    end
    return tostring(res)
  end
  return "ERROR: " .. tostring(res)
end

-- execute a batch of actions; returns results table (serializable)
function Executor.run(actions, ctx)
  local results = {}
  app.refresh()
  for i, action in ipairs(actions) do
    -- GUI Aseprite refuses to create/destroy sprites inside a transaction
    -- (e.g. new_sprite / open_file with no document open). Try a transaction
    -- first (nice undo grouping); if the app rejects it, run the action bare.
    local name = action and (action.tool or action.name or action.action)
    local bare = (name == "new_sprite") or (name == "open_file") or (name == "close_file")
    local ok, res
    if bare then
      ok, res = pcall(execute_action, action, ctx)
    else
      ok, res = pcall(function()
        local out
        app.transaction("AIprite", function()
          out = execute_action(action, ctx)
        end)
        return out
      end)
      local need_retry = (not ok)
      if ok and type(res) == "string" and res:find("transaction failed", 1, true) then
        need_retry = true
      end
      if need_retry then
        ok, res = pcall(execute_action, action, ctx)
      end
    end
    if ok then
      results[i] = res
    else
      results[i] = "ERROR: " .. tostring(res)
    end
    if ctx.finish_requested then break end
  end
  app.refresh()
  return results
end

return Executor
