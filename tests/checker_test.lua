-- checker_test.lua - run with: aseprite -b --script tests/checker_test.lua
-- Verifies the screenshot compositor paints a checkerboard behind transparent
-- pixels (so the model sees "empty canvas", not "black canvas") and that
-- new_sprite reuses an existing blank sprite instead of opening a new tab.
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[\\/]")
package.path = here .. "/../?.lua;" .. here .. "/../lib/?.lua;" .. package.path

local Executor = require("executor")
local Tools = require("tools")

local failures = 0
local function check(name, cond, extra)
  if cond then print("PASS  " .. name)
  else failures = failures + 1; print("FAIL  " .. name .. "  " .. tostring(extra)) end
end

local sprite = Sprite(64, 64, ColorMode.RGB)
app.activeSprite = sprite
local ctx = Executor.make_ctx(".", { screenshot_max_side = 64 })

-- 1) screenshot of a fully transparent canvas must contain checkerboard grays
local ok, path, w, h = pcall(function() return ctx.screenshot(64) end)
check("screenshot ok", ok and path and app.fs.isFile(path), tostring(path))
local img = ok and Image { fromFile = path }
if img then
  local function gray(x, y)
    local p = img:getPixel(x, y)
    local r = app.pixelColor.rgbaR(p)
    local g = app.pixelColor.rgbaG(p)
    local b = app.pixelColor.rgbaB(p)
    return (r == g and g == b) and r or -1
  end
  local a, b = gray(0, 0), gray(8, 0)
  print("  DBG gray(0,0)=" .. a .. " gray(8,0)=" .. b)
  check("checkerboard present", (a == 204 or a == 255) and (b == 204 or b == 255) and a ~= b, a .. "/" .. b)
  check("not solid black", gray(4, 4) ~= 0, gray(4, 4))
end

-- 2) new_sprite must reuse the blank sprite rather than create a tab
local before = #app.sprites
local t_new = Tools.get("new_sprite")
local res = t_new.exec({ width = 64, height = 64, color_mode = "rgb" }, ctx)
print("  DBG new_sprite: " .. tostring(res))
check("new_sprite reused", #app.sprites == before, #app.sprites .. " sprites")
check("reuse message", tostring(res):find("reusing") ~= nil, res)

-- 3) after painting, a different size still creates a new sprite
Executor.run({ { tool = "draw_rect", args = { x = 4, y = 4, width = 20, height = 20, color = "#e83535" } } }, ctx)
local res2 = t_new.exec({ width = 32, height = 32, color_mode = "rgb" }, ctx)
check("painted sprite not reused at other size", tostring(res2):find("created") ~= nil, res2)

print(failures == 0 and "ALL PASS" or ("FAILURES: " .. failures))
