-- bridge.lua - transport layer between the agent driver (Python) and Aseprite.
-- Primary: WebSocket client (driver runs a local server). Fallback: Timer +
-- JSON files in %APPDATA%/Aseprite/AIprite/bridge/sessions/<id>/.
local json = require("lib.json")
local b64 = require("lib.base64")
local Util = require("lib.util")
local Executor = require("executor")

local Bridge = {}

local B = {
  ws = nil,
  ws_connected = false,
  timer = nil,
  busy = false,
  last_result_id = -1,
  session_dir = nil,
  vision = true,
  status = "idle",
  started_at = nil,
  commands_done = 0
}

function Bridge.bridge_root()
  return Util.bridge_dir()
end

function Bridge.current_session_file()
  return Bridge.bridge_root() .. Util.SEP .. "current.json"
end

function Bridge.read_current_session()
  local f = io.open(Bridge.current_session_file(), "rb")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  local cur = json.decode(data)
  if type(cur) ~= "table" or type(cur.session) ~= "string" then return nil end
  return cur
end

function Bridge.set_session(session_dir, vision)
  B.session_dir = session_dir
  B.vision = vision ~= false
  B.commands_done = 0
  B.status = "waiting for driver"
  Util.ensure_dir(Bridge.bridge_root())  -- current.json lives here
  Util.ensure_dir(session_dir)
  local f = io.open(Bridge.current_session_file(), "wb")
  if f then
    f:write(json.encode({ session = session_dir, vision = B.vision }))
    f:close()
  end
end

function Bridge.set_status(s)
  B.status = s
  local f = io.open(Bridge.bridge_root() .. Util.SEP .. "status.json", "wb")
  if f then
    f:write(json.encode({ status = s, commands = B.commands_done, session = B.session_dir }))
    f:close()
  end
end

function Bridge.get_status()
  return { status = B.status, ws = B.ws_connected, commands = B.commands_done, session = B.session_dir }
end

-- build the screenshot payload (b64) for results
local function screenshot_payload(ctx)
  if not B.vision then return nil end
  local ok, path, w, h = pcall(ctx.screenshot)
  if not ok or not path then
    Util.log("screenshot failed: " .. tostring(path))
    return nil
  end
  local f = io.open(path, "rb")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return { w = w, h = h, b64 = b64.encode(data), path = path }
end

-- central command handling (called from WS callback or timer poll)
function Bridge.handle_command(msg)
  if B.busy then
    return { type = "error", error = "busy" }
  end
  B.busy = true
  local ok, result = pcall(function()
    local cfg = Util.load_config()
    local session_dir = msg.session or B.session_dir or Util.bridge_root() .. Util.SEP .. "adhoc"
    local ctx = Executor.make_ctx(session_dir, cfg)
    local actions = msg.actions or {}
    local results = Executor.run(actions, ctx)
    B.commands_done = B.commands_done + #actions
    Bridge.set_status("executed " .. B.commands_done .. " actions")
    local out = {
      type = "result",
      id = msg.id,
      results = results,
      version = ctx.last_version,
      finish = ctx.finish_requested
    }
    local shot = screenshot_payload(ctx)
    if shot then out.screenshot = shot end
    return out
  end)
  B.busy = false
  if not ok then
    return { type = "result", id = (msg and msg.id or -1), results = { "ERROR: " .. tostring(result) } }
  end
  return result
end

-- ---------------- WebSocket transport ----------------------------------------

local function ws_send(obj)
  if B.ws and B.ws_connected then
    local ok, err = pcall(function() B.ws:sendText(json.encode(obj)) end)
    if ok then return true end
    Util.log("ws send failed: " .. tostring(err))
    B.ws_connected = false
  end
  return false
end

function Bridge.start_ws(port)
  if type(WebSocket) ~= "function" and type(WebSocket) ~= "table" then
    Util.log("WebSocket class not available in this build")
    return false
  end
  local url = "ws://127.0.0.1:" .. tostring(port or 18777) .. "/aiprite"
  local ok, err = pcall(function()
    B.ws = WebSocket {
      url = url,
      deflate = false,
      onreceive = function(msgType, data, error_)
        if msgType == WebSocketMessageType.OPEN then
          B.ws_connected = true
          Bridge.set_status("connected (ws)")
          ws_send { type = "hello", side = "plugin" }
        elseif msgType == WebSocketMessageType.CLOSE then
          B.ws_connected = false
          if B.status == "connected (ws)" then Bridge.set_status("driver disconnected") end
        elseif msgType == WebSocketMessageType.ERROR then
          B.ws_connected = false
        elseif msgType == WebSocketMessageType.TEXT then
          local msg = json.decode(data or "")
          if type(msg) == "table" then
            if msg.type == "command" then
              local result = Bridge.handle_command(msg)
              ws_send(result)
            elseif msg.type == "ping" then
              ws_send { type = "pong", t = msg.t }
            end
          end
        end
      end
    }
    B.ws:connect()
  end)
  if not ok then
    Util.log("ws connect failed: " .. tostring(err))
    B.ws = nil
    return false
  end
  return true
end

-- ---------------- file-queue transport ---------------------------------------

-- oldest pending (unanswered) command id in a session dir, or nil
local function pending_command(cmds_dir, res_dir)
  if not app.fs.isDirectory(cmds_dir) then return nil end
  local best = nil
  for _, f in ipairs(app.fs.listFiles(cmds_dir)) do
    local id = f:match("^cmd_(%d+)%.json$")
    if id and not app.fs.isFile(res_dir .. Util.SEP .. ("res_%s.json"):format(id)) then
      if best == nil or tonumber(id) < tonumber(best) then best = id end
    end
  end
  return best
end

local function execute_command(session_dir, id)
  local cmds_dir = session_dir .. Util.SEP .. "commands"
  local res_dir = session_dir .. Util.SEP .. "results"
  local fp = io.open(cmds_dir .. Util.SEP .. ("cmd_%s.json"):format(id), "rb")
  if not fp then return end
  local data = fp:read("*a")
  fp:close()
  local msg = json.decode(data)
  if type(msg) ~= "table" then return end
  msg.session = session_dir
  B.session_dir = session_dir
  local result = Bridge.handle_command(msg)
  Util.ensure_dir(res_dir)
  local out = io.open(res_dir .. Util.SEP .. ("res_%s.json"):format(id), "wb")
  if out then
    out:write(json.encode(result))
    out:close()
  end
end

-- multi-session: serve pending commands from every known session
-- (current.json target + everything under bridge/sessions), oldest id first,
-- so several agent sessions can interleave without starving each other.
local function poll_queue()
  pcall(function()
    if B.busy then return end
    local candidates = {}
    local cur = Bridge.read_current_session()
    if cur and cur.session and cur.vision ~= nil then
      B.vision = cur.vision ~= false
      candidates[cur.session] = true
    end
    local sessions_root = Bridge.bridge_root() .. Util.SEP .. "sessions"
    if app.fs.isDirectory(sessions_root) then
      for _, name in ipairs(app.fs.listFiles(sessions_root)) do
        local d = sessions_root .. Util.SEP .. name
        -- skip finished sessions (summary.json present) so stale retries from
        -- crashed agents don't paint into old conversations
        if app.fs.isDirectory(d) and not app.fs.isFile(d .. Util.SEP .. "summary.json") then
          candidates[d] = true
        end
      end
    end
    local best_dir, best_id = nil, nil
    for dir in pairs(candidates) do
      local id = pending_command(dir .. Util.SEP .. "commands", dir .. Util.SEP .. "results")
      if id and (best_id == nil or tonumber(id) < tonumber(best_id)) then
        best_dir, best_id = dir, id
      end
    end
    if best_dir then
      execute_command(best_dir, best_id)
    end
  end)
end

function Bridge.start_timer()
  if B.timer then return end
  B.timer = Timer {
    interval = 0.4,
    ontick = poll_queue
  }
  B.timer:start()
end

-- ---------------- lifecycle ---------------------------------------------------

function Bridge.start()
  if B.started_at then return end
  B.started_at = os.time()
  local okStart, startErr = pcall(function()
    Util.ensure_dir(Bridge.bridge_root())
    local cfg = Util.load_config()
    if cfg.ws_enabled then
      Bridge.start_ws(cfg.ws_port)
    end
    Bridge.start_timer()
    Bridge.set_status("bridge running")
  end)
  Util.log("bridge started ok=" .. tostring(okStart) .. (okStart and "" or (" err=" .. tostring(startErr))))
end

function Bridge.stop()
  if B.timer then
    B.timer:stop()
    B.timer = nil
  end
  if B.ws then
    pcall(function() B.ws:close() end)
    B.ws = nil
  end
  B.ws_connected = false
  B.started_at = nil
  Bridge.set_status("bridge stopped")
end

-- exposed for headless testing (aseprite -b): drive the queue manually
Bridge.poll = poll_queue

return Bridge
