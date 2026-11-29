-- headless_test.lua - run with: aseprite -b --script tests/headless_test.lua
-- Validates json/base64 libs and the full bridge executor + versions pipeline.
print("T0: enter")
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[\\/]") -- tests dir
package.path = here .. "/../?.lua;" .. here .. "/../lib/?.lua;" .. package.path
print("T1: path set")

local json = require("lib.json")
local b64 = require("lib.base64")
local Util = require("lib.util")
local Executor = require("executor")
local Versions = require("versions")
print("T2: requires done")

local failures = 0
local function check(name, cond, extra)
  if cond then
    print("PASS  " .. name)
  else
    failures = failures + 1
    print("FAIL  " .. name .. "  " .. tostring(extra or ""))
  end
end

-- ---------- json ----------
local obj = {
  str = 'héllo "world" \n \\ ok',
  int = 42,
  float = 3.14159,
  neg = -7,
  bool_true = true,
  bool_false = false,
  nil_val = json.null,
  arr = { 1, 2, 3, { a = "b" } },
  nested = { deep = { deeper = { list = { "x", "y" } } } },
  empty_arr = {},
}
local enc = json.encode(obj)
local dec = json.decode(enc)
check("json roundtrip str", dec.str == obj.str)
check("json roundtrip int", dec.int == 42)
check("json roundtrip float", math.abs(dec.float - 3.14159) < 1e-12)
check("json roundtrip arr", dec.arr[3] == 3 and dec.arr[4].a == "b")
check("json roundtrip nested", dec.nested.deep.deeper.list[2] == "y")
check("json null", json.encode(json.null) == "null")
local dec2 = json.decode('{"a":[1,{"b":true}],"c":"\\u00e9"}')
check("json decode unicode+nest", dec2 ~= nil and dec2.a[2].b == true and dec2.c == "é")

-- ---------- base64 ----------
local raw = string.char(0, 1, 2, 250, 251, 252, 65, 66, 67, 200)
local e = b64.encode(raw)
local d = b64.decode(e)
check("base64 roundtrip", d == raw, e)
check("base64 known vector", b64.encode("hello") == "aGVsbG8=")
check("base64 known vector2", b64.decode("aGVsbG8=") == "hello")

-- ---------- executor e2e ----------
local session = "C:/Users/Administrator/AppData/Local/Temp/opencode/aiprite-test-session"
if app.fs.removeDirectory then pcall(function() app.fs.removeDirectory(session) end) end
if app.fs.isDirectory(session) then
  -- clear manually (removeDirectory may need perms)
  for _, f in ipairs(app.fs.listFiles(session)) do os.remove(session .. "/" .. f) end
end
app.fs.makeAllDirectories(session)

local cfg = Util.load_config()
local ctx = Executor.make_ctx(session, cfg)

-- create a fresh sprite to operate on
local s = Sprite(64, 64, ColorMode.RGB)
app.activeSprite = s
-- the test asserts exactly 2 versions; clean stale snapshots from prior runs
pcall(function()
  local d = Versions.dir_for(s)
  if app.fs.isDirectory(d) then
    for _, f in ipairs(app.fs.listFiles(d)) do os.remove(d .. Util.SEP .. f) end
  end
end)

local actions = {
  { tool = "get_canvas_info", args = {} },
  { tool = "add_layer", args = { name = "bg" } },
  { tool = "draw_rect", args = { x = 8, y = 8, width = 48, height = 48, color = "#204080", fill = true } },
  { tool = "draw_ellipse", args = { x = 16, y = 16, width = 32, height = 32, color = "#ffcc00", fill = true } },
  { tool = "draw_line", args = { x1 = 0, y1 = 0, x2 = 63, y2 = 63, color = "#ff0000" } },
  { tool = "flood_fill", args = { x = 2, y = 2, color = "#101010" } },
  { tool = "add_frame", args = { copy_previous = true } },
  { tool = "set_frame_duration", args = { frame = 2, seconds = 0.25 } },
  { tool = "add_tag", args = { from = 1, to = 2, name = "idle" } },
  { tool = "set_color_mode", args = { mode = "indexed" } },
  { tool = "get_canvas_info", args = {} },
  { tool = "save_version", args = { label = "test gen 1", evaluation = "shapes ok, colors ok" } },
  { tool = "set_color_mode", args = { mode = "rgb" } },
  { tool = "resize_canvas", args = { width = 96, height = 96 } },
  { tool = "save_version", args = { label = "test gen 2", evaluation = "resized" } },
}

local results = Executor.run(actions, ctx)
for i, r in ipairs(results) do
  print(string.format("  [%02d] %-18s %s", i, actions[i].tool, tostring(r):sub(1, 110)))
end

check("no action errors", not table.concat(results, "|"):match("ERROR"), table.concat(results, "|"):match("ERROR"))
check("sprite 96x96", s.width == 96 and s.height == 96)
check("color mode rgb again", s.colorMode == ColorMode.RGB)
check("frames = 2", #s.frames == 2)
check("tag saved", #s.tags == 1 and s.tags[1].name == "idle")

-- versions on disk
local dir = Versions.dir_for(s)
check("version dir exists", app.fs.isDirectory(dir), dir)
print("  DBG dir=" .. dir)
for _, f in ipairs(app.fs.listFiles(dir)) do print("  DBG file: " .. f) end
local list = Versions.list(s)
check("2 versions saved", #list == 2, #list)
check("version meta label", list[1] and list[1].label == "test gen 1")
check("version aseprite file", app.fs.isFile(dir .. "/v01.aseprite"))
check("version png file", app.fs.isFile(dir .. "/v01.png"))

-- screenshot pipeline
local okShot, path, w, h = pcall(function() return ctx.screenshot(48) end)
print("  DBG shot: ok=" .. tostring(okShot) .. " path=" .. tostring(path) .. " w=" .. tostring(w) .. " h=" .. tostring(h))
check("screenshot written", okShot and path and app.fs.isFile(path), tostring(path))
if okShot and w and h then
  check("screenshot downscaled", math.max(w, h) <= 48, w .. "x" .. h)
end

-- flip / shift / replace_color round
local results2 = Executor.run({
  { tool = "flip", args = { what = "layer", orientation = "vertical" } },
  { tool = "shift", args = { dx = 4, dy = -4 } },
  { tool = "replace_color", args = { from = "#ff0000", to = "#00ff00", scope = "all" } },
  { tool = "select", args = { x = 0, y = 0, width = 10, height = 10 } },
  { tool = "deselect", args = {} },
  { tool = "undo", args = {} },
  { tool = "redo", args = {} },
  { tool = "delete_tag", args = { name = "idle" } },
  { tool = "run_command", args = { id = "InvertColor", params = {} } },
  { tool = "finish", args = { summary = "test complete", meets_requirements = true } },
}, ctx)
for i, r in ipairs(results2) do
  print(string.format("  [%02d] %-16s %s", i, actions[i] and "" or "", tostring(r):sub(1, 100)))
end
check("round2 no errors", not table.concat(results2, "|"):match("ERROR"), table.concat(results2, "|"))
check("finish captured", ctx.finish_requested ~= nil and ctx.finish_requested.meets_requirements == true)

print("")
if failures == 0 then
  print("ALL TESTS PASSED")
else
  print(failures .. " TEST(S) FAILED")
end
