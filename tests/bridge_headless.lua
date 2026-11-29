-- bridge_headless.lua - run with: aseprite -b --script tests/bridge_headless.lua
-- Headless end-to-end: creates a sprite, then acts as the plugin side of the
-- file bridge (poll loop) while the Python driver + NIM do the painting.
-- Usage env: AIPRITE_TEST_SESSION=<dir>  AIPRITE_TEST_TIMEOUT=<seconds>
package.path = (debug.getinfo(1, "S").source:sub(2):match("^(.*)[\\/]")) .. "/../?.lua;" .. package.path
local json = require("lib.json")
local Util = require("lib.util")
local Bridge = require("bridge")

local session = os.getenv("AIPRITE_TEST_SESSION")
if not session or session == "" then
  session = Util.bridge_root() .. Util.SEP .. "sessions" .. Util.SEP .. ("headless-%s"):format(os.date("%Y%m%d-%H%M%S"))
end
local timeout = tonumber(os.getenv("AIPRITE_TEST_TIMEOUT") or "420")

Util.ensure_dir(session)

-- seed sprite: fresh 64x64 rgb doc for the agent to paint on
local s = Sprite(64, 64, ColorMode.RGB)
app.activeSprite = s

-- write request.json for the driver
local cfg = Util.load_config()
local req = {
  mode = os.getenv("AIPRITE_TEST_MODE") or "run",
  prompt = os.getenv("AIPRITE_TEST_PROMPT") or "Draw a 32x32 red heart centered in the 64x64 canvas",
  language = cfg.language or "zh",
  vision = cfg.vision ~= false,
  created = os.date("%Y-%m-%d %H:%M:%S"),
  attachments = {}
}
local f = io.open(session .. Util.SEP .. "request.json", "wb")
f:write(json.encode(req))
f:close()

Bridge.set_session(session, req.vision)
Bridge.set_status("headless bridge ready")
print("BRIDGE-TEST session=" .. session)
print("BRIDGE-TEST timeout=" .. timeout)

-- busy poll loop (no Timer in batch mode)
local t0 = os.time()
local done = false
while os.time() - t0 < timeout do
  Bridge.poll()
  local sumf = io.open(session .. Util.SEP .. "summary.json", "rb")
  if sumf then
    local data = sumf:read("*a")
    sumf:close()
    local summ = json.decode(data)
    if type(summ) == "table" then
      print("BRIDGE-TEST summary: " .. json.encode(summ))
      done = true
      break
    end
  end
  -- spin ~150ms
  local t = os.clock()
  while os.clock() - t < 0.15 do end
end

print(done and "BRIDGE-TEST DONE" or ("BRIDGE-TEST TIMEOUT after " .. timeout .. "s"))
