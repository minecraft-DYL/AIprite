-- AIprite promo — 320x180 @ 15fps, 330 frames (22s)
-- Slower pacing: 2-6s per scene, black-bar wipes instead of hard cuts.
local dir = os.getenv("AIPRITE_OUTPUT_DIR") or "."
local W, H, FPS, N = 320, 180, 15, 330
-- PROMO_GRAIN=false / PROMO_SUFFIX="_nograin" can be set by a wrapper script
-- (used to export a clean, small GIF for the README)
local GRAIN = (PROMO_GRAIN == nil) and true or PROMO_GRAIN
local SUFFIX = PROMO_SUFFIX or ""

local C = {
  bg     = {11, 11, 18},
  bg2    = {20, 20, 32},
  grid   = {26, 26, 40},
  white  = {255, 255, 255},
  dim    = {100, 100, 125},
  text   = {170, 170, 195},
  cyan   = {110, 231, 255},
  purple = {192, 132, 252},
  green  = {74, 222, 128},
}

local function rgba(c, a)
  return app.pixelColor.rgba(c[1], c[2], c[3], a or 255)
end

local function rect(img, x0, y0, w, h, c, a)
  if w <= 0 or h <= 0 then return end
  local col = rgba(c, a)
  local x1, y1 = x0 + w - 1, y0 + h - 1
  if x0 < 0 then x0 = 0 end
  if y0 < 0 then y0 = 0 end
  if x1 > W - 1 then x1 = W - 1 end
  if y1 > H - 1 then y1 = H - 1 end
  for y = y0, y1 do
    for x = x0, x1 do img:drawPixel(x, y, col) end
  end
end

local function frameRect(img, x0, y0, w, h, c, t)
  rect(img, x0, y0, w, t, c)
  rect(img, x0, y0 + h - t, w, t, c)
  rect(img, x0, y0, t, h, c)
  rect(img, x0 + w - t, y0, t, h, c)
end

-- 5x7 bitmap font: one line per glyph, rows split by |
local FONT = {
  A = ".###.|#...#|#...#|#####|#...#|#...#|#...#",
  B = "####.|#...#|#...#|####.|#...#|#...#|####.",
  C = ".####|#....|#....|#....|#....|#....|.####",
  D = "####.|#...#|#...#|#...#|#...#|#...#|####.",
  E = "#####|#....|#....|####.|#....|#....|#####",
  F = "#####|#....|#....|####.|#....|#....|#....",
  G = ".####|#....|#....|#..##|#...#|#...#|.####",
  H = "#...#|#...#|#...#|#####|#...#|#...#|#...#",
  I = "#####|..#..|..#..|..#..|..#..|..#..|#####",
  J = "....#|....#|....#|....#|#...#|#...#|.###.",
  K = "#...#|#..#.|#.#..|##...|#.#..|#..#.|#...#",
  L = "#....|#....|#....|#....|#....|#....|#####",
  M = "#...#|##.##|#.#.#|#...#|#...#|#...#|#...#",
  N = "#...#|##..#|#.#.#|#..##|#...#|#...#|#...#",
  O = ".###.|#...#|#...#|#...#|#...#|#...#|.###.",
  P = "####.|#...#|#...#|####.|#....|#....|#....",
  Q = ".###.|#...#|#...#|#...#|#.#.#|#..#.|.##.#",
  R = "####.|#...#|#...#|####.|#.#..|#..#.|#...#",
  S = ".####|#....|#....|.###.|....#|....#|####.",
  T = "#####|..#..|..#..|..#..|..#..|..#..|..#..",
  U = "#...#|#...#|#...#|#...#|#...#|#...#|.###.",
  V = "#...#|#...#|#...#|#...#|#...#|.#.#.|..#..",
  W = "#...#|#...#|#...#|#...#|#.#.#|##.##|#...#",
  X = "#...#|#...#|.#.#.|..#..|.#.#.|#...#|#...#",
  Y = "#...#|#...#|.#.#.|..#..|..#..|..#..|..#..",
  Z = "#####|....#|...#.|..#..|.#...|#....|#####",
  ["0"] = ".###.|#...#|#..##|#.#.#|##..#|#...#|.###.",
  ["1"] = "..#..|.##..|..#..|..#..|..#..|..#..|.###.",
  ["2"] = ".###.|#...#|....#|...#.|..#..|.#...|#####",
  ["3"] = "#####|...#.|..#..|...#.|....#|#...#|.###.",
  ["4"] = "...#.|..##.|.#.#.|#..#.|#####|...#.|...#.",
  ["5"] = "#####|#....|####.|....#|....#|#...#|.###.",
  ["6"] = ".###.|#....|#....|####.|#...#|#...#|.###.",
  ["7"] = "#####|....#|...#.|..#..|.#...|.#...|.#...",
  ["8"] = ".###.|#...#|#...#|.###.|#...#|#...#|.###.",
  ["9"] = ".###.|#...#|#...#|.####|....#|....#|.###.",
  [" "] = ".....|.....|.....|.....|.....|.....|.....",
  ["."] = ".....|.....|.....|.....|.....|.##..|.##..",
  ["-"] = ".....|.....|.....|#####|.....|.....|.....",
  ["/"] = "....#|....#|...#.|..#..|.#...|#....|#....",
  [":"] = ".....|.##..|.##..|.....|.##..|.##..|.....",
  ["!"] = "..#..|..#..|..#..|..#..|..#..|.....|..#..",
  ["+"] = ".....|..#..|..#..|#####|..#..|..#..|.....",
  ["*"] = ".....|#.#.#|.###.|#####|.###.|#.#.#|.....",
}

local function textWidth(str, scale)
  return #str * 6 * scale - scale
end

local function text(img, str, x, y, scale, c, a)
  local cx = x
  for i = 1, #str do
    local g = FONT[str:sub(i, i)]
    if g then
      local ry = 0
      for row in g:gmatch("[^|]+") do
        for rx = 1, #row do
          if row:sub(rx, rx) == "#" then
            rect(img, cx + (rx - 1) * scale, y + ry * scale, scale, scale, c, a)
          end
        end
        ry = ry + 1
      end
    end
    cx = cx + 6 * scale
  end
end

local function textCenter(img, str, y, scale, c, a)
  text(img, str, math.floor((W - textWidth(str, scale)) / 2), y, scale, c, a)
end

-- background built once, blitted every frame
local bgGrid = Image(W, H, ColorMode.RGB)
bgGrid:clear(rgba(C.bg))
for y = 0, H - 1, 16 do
  for x = 0, W - 1 do bgGrid:drawPixel(x, y, rgba(C.grid)) end
end
for x = 0, W - 1, 16 do
  for y = 0, H - 1 do bgGrid:drawPixel(x, y, rgba(C.grid)) end
end

-- ---------------------------------------------------------------- fx assets ----
-- drawPixel ignores alpha, but drawImage blends it. So every overlay is baked
-- once into an RGBA image and blitted per frame (cheap).

local function clampv(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

-- CRT scanlines: darken every other row
local scan = Image(W, H, ColorMode.RGB)
scan:clear(rgba({ 0, 0, 0 }, 0))
for y = 1, H - 1, 2 do
  for x = 0, W - 1 do scan:drawPixel(x, y, rgba({ 0, 0, 0 }, 26)) end
end

-- vignette: darker toward the corners
local vig = Image(W, H, ColorMode.RGB)
vig:clear(rgba({ 0, 0, 0 }, 0))
for y = 0, H - 1 do
  for x = 0, W - 1 do
    local dx = (x - W / 2) / (W / 2)
    local dy = (y - H / 2) / (H / 2)
    local d = math.sqrt(dx * dx + dy * dy) / 1.414
    local a = math.floor(clampv((d - 0.45) / 0.55, 0, 1) ^ 2 * 120)
    if a > 0 then vig:drawPixel(x, y, rgba({ 0, 0, 0 }, a)) end
  end
end

-- white flash, one image per fade step
local flashes = {}
for i, a in ipairs({ 120, 82, 52, 30, 14 }) do
  local im = Image(W, H, ColorMode.RGB)
  im:clear(rgba({ 255, 255, 255 }, a))
  flashes[i] = im
end

-- film grain variants (sparse alpha pixels)
local grains = {}
for g = 1, 6 do
  local im = Image(W, H, ColorMode.RGB)
  im:clear(rgba({ 0, 0, 0 }, 0))
  for _ = 1, 600 do
    local v = math.random(120, 255)
    im:drawPixel(math.random(0, W - 1), math.random(0, H - 1), rgba({ v, v, v }, 13))
  end
  grains[g] = im
end

-- card scanner band + draw-scene scan line
local sweep = Image(18, H, ColorMode.RGB)
sweep:clear(rgba({ 255, 255, 255 }, 26))
local drawScan = Image(120, 3, ColorMode.RGB)
drawScan:clear(rgba(C.cyan, 70))


-- jellyfish (the one we drew), scaled 6x in the montage
local JELLY = {
  "................",
  "......oooo......",
  "....ooglmmoo....",
  "...ogllmmmmdo...",
  "..ollmmmmmmddo..",
  "..ollmmmmmmddo..",
  "..olmmmmmmmddo..",
  "...oddddddddo...",
  "...oo..oo..oo...",
  "....t..t...t....",
  "....t...t..t....",
  "...t....t...t...",
  "...t...t....t...",
  "....T..t...T....",
  "....T...T..T....",
  ".......T........",
}
local JPAL = {
  o = {58, 26, 68}, m = {168, 86, 190}, l = {222, 148, 232},
  g = {250, 226, 252}, d = {116, 50, 132}, t = {148, 72, 166}, T = {96, 44, 112},
}
local jpx = {}
for y = 1, 16 do
  for x = 1, 16 do
    local ch = JELLY[y]:sub(x, x)
    if JPAL[ch] then jpx[#jpx + 1] = { x - 1, y - 1, JPAL[ch] } end
  end
end

-- icons (drawn dark on bright cards)
local function iconLayers(img, x, y, c)
  for i = 3, 1, -1 do
    local o = (i - 1) * 7
    frameRect(img, x + o, y + o, 52, 30, c, 2)
  end
end

local function iconFrames(img, x, y, c)
  for i = 0, 2 do
    frameRect(img, x + i * 22, y + 4, 18, 26, c, 2)
  end
end

local function iconExport(img, x, y, c)
  frameRect(img, x + 2, y + 26, 48, 18, c, 2)
  rect(img, x + 23, y + 10, 6, 20, c)
  for i = 0, 8 do
    rect(img, x + 24 - i, y + 8 + i, 2, 2, c)
    rect(img, x + 26 + i, y + 8 + i, 2, 2, c)
  end
end

local LOGO = "AIPRITE"
local URL = "GITHUB.COM/MINECRAFT-DYL/AIPRITE"

local function sceneBoot(img, f)
  -- CRT power-on: a bright line that widens, then expands vertically
  if f <= 6 then
    img:clear(rgba({ 0, 0, 0 }))
    local w = math.min(W, math.floor(f * 56))
    local h = f <= 3 and 2 or math.min(H, (f - 3) * 60)
    rect(img, math.floor((W - w) / 2), math.floor((H - h) / 2), w, h, { 190, 235, 255 })
    return
  end
  img:drawImage(bgGrid)
  if f <= 9 then
    if f % 4 < 2 then rect(img, 157, 87, 6, 6, C.cyan) end
  else
    local r = (f - 9) / 21 * 230
    for gy = 12, H - 1, 24 do
      for gx = 12, W - 1, 24 do
        local dx, dy = gx - W / 2, gy - H / 2
        local d = math.sqrt(dx * dx + dy * dy)
        if d <= r then
          local s = math.max(1, math.floor(3 * (1 - d / 230) + 1))
          rect(img, gx, gy, s, s, C.cyan)
        end
      end
    end
    if f > 13 then textCenter(img, "INITIALIZING", 156, 1, C.dim) end
  end
end

local function sceneLogo(img, f)
  img:drawImage(bgGrid)
  local n = math.min(7, math.floor((f - 1) / 6) + 1)
  local scale = 6
  local tw = textWidth(LOGO, scale)
  local x = math.floor((W - tw) / 2)
  local y = 48
  text(img, LOGO:sub(1, n), x, y, scale, C.white)
  if n < 7 then
    if f % 6 < 3 then rect(img, x + n * 6 * scale, y, 4, 7 * scale, C.cyan) end
  elseif f % 10 < 5 then
    rect(img, x + tw + 6, y, 4, 7 * scale, C.cyan)
  end
  if f >= 40 then
    textCenter(img, "AI * ASEPRITE", 116, 2, f >= 46 and C.cyan or C.dim)
  end
  if f >= 48 then
    local w = math.floor(tw * math.min(1, (f - 48) / 8))
    rect(img, math.floor((W - tw) / 2), 108, w, 2, C.cyan)
  end
end

local function sceneDraw(img, f)
  img:drawImage(bgGrid)
  local cx, cy, cw, ch = 24, 30, 120, 120
  for gy = 0, 9 do
    for gx = 0, 9 do
      local col = ((gx + gy) % 2 == 0) and { 34, 34, 48 } or { 26, 26, 38 }
      rect(img, cx + 2 + gx * 12, cy + 2 + gy * 12, 11, 11, col)
    end
  end
  frameRect(img, cx, cy, cw, ch, C.cyan, 2)
  local p = math.min(1, f / 90)
  local reveal = math.floor(#jpx * p)
  for i = 1, reveal do
    local q = jpx[i]
    rect(img, cx + 12 + q[1] * 6, cy + 12 + q[2] * 6, 6, 6, q[3])
  end
  if reveal < #jpx then
    local q = jpx[reveal + 1]
    if f % 4 < 2 then
      frameRect(img, cx + 12 + q[1] * 6 - 1, cy + 12 + q[2] * 6 - 1, 8, 8, C.white, 1)
    end
  end
  local dots = string.rep(".", math.floor(f / 8) % 4)
  text(img, "DRAWING" .. dots, 160, 36, 3, C.white)
  text(img, "16 * 16 / MC STYLE", 160, 64, 1, C.dim)
  rect(img, 160, 84, 132, 12, C.bg2)
  rect(img, 160, 84, math.floor(132 * p), 12, C.cyan)
  frameRect(img, 160, 84, 132, 12, C.dim, 1)
  text(img, tostring(math.floor(p * 100)) .. "%", 160, 104, 2, C.cyan)
  text(img, "AUTOPILOT", 160, 132, 1, C.dim)
  -- scanner line sweeping down the pixel canvas
  local sy = cy + 2 + ((f * 3) % (ch - 8))
  img:drawImage(drawScan, cx + 2, math.floor(sy))
end

local CARDS = {
  { bg = C.cyan, label = "LAYERS", icon = iconLayers },
  { bg = C.purple, label = "FRAMES", icon = iconFrames },
  { bg = C.green, label = "EXPORT", icon = iconExport },
}

local function sceneCards(img, f)
  local idx = math.floor((f - 1) / 30) + 1
  local t = ((f - 1) % 30) + 1
  local card = CARDS[idx]
  img:clear(rgba(card.bg))
  frameRect(img, 8, 8, W - 16, H - 16, C.bg, 2)
  local ease = 1 - (1 - math.min(1, t / 8)) ^ 3
  local off = math.floor((1 - ease) * -70)
  card.icon(img, math.floor(W / 2 - 26 + off), 26, C.bg)
  local toff = math.floor((1 - ease) * 60)
  local tw = textWidth(card.label, 5)
  text(img, card.label, math.floor((W - tw) / 2 + toff), 104, 5, C.bg)
  for i = 1, 3 do
    rect(img, math.floor(W / 2 - 20 + (i - 1) * 16), 160, 8, 8, i == idx and C.bg or C.white)
  end
  -- light band sweeping across the card
  local sx = math.floor(((t - 1) / 30) * (W + 60)) - 30
  img:drawImage(sweep, sx, 0)
end

local function sceneEnd(img, f)
  img:drawImage(bgGrid)
  textCenter(img, LOGO, 24, 4, C.white)
  textCenter(img, "OPEN SOURCE", 76, 2, C.cyan)
  local uw = textWidth(URL, 1)
  local ux = math.floor((W - uw) / 2)
  text(img, URL, ux, 106, 1, C.text)
  if f % 10 < 5 then rect(img, ux + uw + 4, 106, 5, 7, C.cyan) end
  for i = 1, 6 do
    local ang = f * 0.12 + i * 1.05
    local sx = W / 2 + math.cos(ang) * (70 + i * 14)
    local sy = 46 + math.sin(ang * 1.4) * 26
    if f % (5 + i) < 3 then
      rect(img, math.floor(sx), math.floor(sy), 2, 2, (i % 2 == 0) and C.cyan or C.purple)
    end
  end
  textCenter(img, "AN OPENCODE PLUGIN", 146, 1, C.dim)
end

local SCENE_STARTS = { 31, 91, 181, 271 }
local CARD_STARTS = { 181, 211, 241 }

local function wipeBars(img, t)
  local bar = math.floor((1 - t) * H / 2)
  if bar > 0 then
    rect(img, 0, 0, W, bar, { 0, 0, 0 })
    rect(img, 0, H - bar, W, bar, { 0, 0, 0 })
  end
end

-- ---------------------------------------------------------------- compositor ----

local canvas = Image(W, H, ColorMode.RGB)
local splitSrc = Image(W, H, ColorMode.RGB)

-- frames since a scene cut / a card cut, or -1
local function sceneAge(f)
  for _, st in ipairs(SCENE_STARTS) do
    if f >= st and f < st + 10 then return f - st end
  end
  return -1
end

local function cardAge(f)
  for _, st in ipairs(CARD_STARTS) do
    if f >= st and f < st + 6 then return f - st end
  end
  return -1
end

-- shift a few horizontal bands sideways (glitch tearing)
local function glitchSlices(img, count, amp)
  for _ = 1, count do
    local bh = math.random(6, 22)
    local y0 = math.random(0, H - bh - 1)
    local shift = math.random(-amp, amp)
    if shift ~= 0 then
      local tmp = Image(W, bh, ColorMode.RGB)
      tmp:drawImage(img, 0, -y0)
      img:drawImage(tmp, shift, y0)
    end
  end
end

-- chromatic aberration: R from the left, B from the right
local function rgbSplit(img, off)
  splitSrc:clear(rgba({ 0, 0, 0 }))
  splitSrc:drawImage(img)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local l = splitSrc:getPixel(clampv(x - off, 0, W - 1), y)
      local c = splitSrc:getPixel(x, y)
      local r = splitSrc:getPixel(clampv(x + off, 0, W - 1), y)
      img:drawPixel(
        x,
        y,
        app.pixelColor.rgba(app.pixelColor.rgbaR(l), app.pixelColor.rgbaG(c), app.pixelColor.rgbaB(r), 255)
      )
    end
  end
end

local function compose(img, f)
  local sa = sceneAge(f)
  local ca = sa < 0 and cardAge(f) or -1

  -- screen shake right after a scene cut
  local dx, dy = 0, 0
  if sa >= 0 and sa < 5 then
    local amp = 5 - sa
    dx = math.floor(math.sin(f * 2.3) * amp)
    dy = math.floor(math.cos(f * 3.1) * amp * 0.6)
  end
  img:clear(rgba({ 0, 0, 0 }))
  img:drawImage(canvas, dx, dy)

  -- glitch tearing: heavy on scene cuts, light on card cuts
  if sa >= 0 and sa < 4 then
    glitchSlices(img, sa < 2 and 4 or 2, sa < 2 and 10 or 5)
  elseif ca >= 0 and ca < 3 then
    glitchSlices(img, 2, 5)
  end
  -- chromatic aberration on impact frames
  if sa >= 0 and sa < 3 then
    rgbSplit(img, sa == 0 and 3 or 2)
  elseif ca == 0 then
    rgbSplit(img, 1)
  end

  -- overlays
  if sa >= 0 and sa <= 3 then img:drawImage(flashes[sa + 1]) end
  if GRAIN then img:drawImage(grains[(f % 6) + 1]) end
  img:drawImage(scan)
  img:drawImage(vig)
end

local s = Sprite(W, H, ColorMode.RGB)
local layer = s.layers[1]
for f = 1, N do
  if f > 1 then
    s:newEmptyFrame(f)
    s:newCel(layer, f)
  end
  local img = layer:cel(f).image
  if f <= 30 then
    sceneBoot(canvas, f)
  elseif f <= 90 then
    sceneLogo(canvas, f - 30)
  elseif f <= 180 then
    sceneDraw(canvas, f - 90)
  elseif f <= 270 then
    sceneCards(canvas, f - 180)
  else
    sceneEnd(canvas, f - 270)
  end
  for _, st in ipairs(SCENE_STARTS) do
    if f >= st and f < st + 6 then
      wipeBars(canvas, (f - st) / 6)
      break
    end
  end
  compose(img, f)
  s.frames[f].duration = 1 / FPS
end

s:saveCopyAs(dir .. "/aiprite_promo" .. SUFFIX .. ".aseprite")
s:saveCopyAs(dir .. "/aiprite_promo" .. SUFFIX .. ".gif")
print("promo: " .. N .. " frames / " .. (N / FPS) .. "s / " .. #jpx .. " jelly pixels")
s:close()
