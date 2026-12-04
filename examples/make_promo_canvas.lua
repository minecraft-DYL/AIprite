-- AIprite promo v2 — built from the storyboard "aiprite宣传片.canvas".
-- 320x180 @ 15fps, 74 s, 1110 frames.
--   0-6    opening: AI / PRITE mask reveal
--   6-24   origin: ocean + fish writing, drain, Aseprite timeline, motivation
--   24-34  intro: bomb, explosion, what this is
--   34-44  limits: pixels only, where to go for illustrations
--   44-58  workflow: prompt / agent / aseprite.run / self-check / deliver + loop
--   58-66  AIprite-Video: assets + script -> Remotion -> mp4/gif
--   66-74  ending: Dots jumps and leaves, both GitHub URLs
local dir = os.getenv("AIPRITE_OUTPUT_DIR") or "."
local W, H, FPS, N = 320, 180, 15, 1110
local T = 1 / FPS

local C = {
  bg0 = { 8, 9, 14 },
  bg1 = { 16, 17, 26 },
  bg2 = { 26, 28, 40 },
  white = { 255, 255, 255 },
  black = { 0, 0, 0 },
  dim = { 92, 96, 116 },
  text = { 168, 174, 196 },
  cyan = { 110, 231, 255 },
  purple = { 192, 132, 252 },
  green = { 74, 222, 128 },
  orange = { 245, 158, 66 },
  yellow = { 250, 220, 100 },
  red = { 240, 74, 74 },
  board = { 30, 54, 44 },
  boardDark = { 20, 38, 31 },
  wood = { 104, 68, 40 },
  woodLight = { 146, 98, 58 },
  waterTop = { 22, 74, 108 },
  waterBot = { 4, 16, 30 },
  sand = { 120, 104, 72 },
}

local function rgba(c, a)
  return app.pixelColor.rgba(c[1], c[2], c[3], a or 255)
end
local function lerp(a, b, p)
  return { a[1] + (b[1] - a[1]) * p, a[2] + (b[2] - a[2]) * p, a[3] + (b[3] - a[3]) * p }
end
local function clampv(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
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

local function frameRect(img, x, y, w, h, c, t)
  rect(img, x, y, w, t, c)
  rect(img, x, y + h - t, w, t, c)
  rect(img, x, y, t, h, c)
  rect(img, x + w - t, y, t, h, c)
end

local function line(img, x0, y0, x1, y1, c, a)
  local col = rgba(c, a)
  local dx, dy = math.abs(x1 - x0), math.abs(y1 - y0)
  local sx = x0 < x1 and 1 or -1
  local sy = y0 < y1 and 1 or -1
  local err = dx - dy
  while true do
    if x0 >= 0 and x0 < W and y0 >= 0 and y0 < H then img:drawPixel(x0, y0, col) end
    if x0 == x1 and y0 == y1 then break end
    local e2 = err * 2
    if e2 > -dy then err = err - dy; x0 = x0 + sx end
    if e2 < dx then err = err + dx; y0 = y0 + sy end
  end
end

local function disc(img, cx, cy, r, c, a)
  local col = rgba(c, a)
  for y = -r, r do
    for x = -r, r do
      if x * x + y * y <= r * r then
        local px, py = cx + x, cy + y
        if px >= 0 and px < W and py >= 0 and py < H then img:drawPixel(px, py, col) end
      end
    end
  end
end

local function ring(img, cx, cy, r, c, a)
  local col = rgba(c, a)
  local r2 = (r + 0.8) * (r + 0.8)
  local r1 = (r - 0.8) * (r - 0.8)
  for y = -r - 1, r + 1 do
    for x = -r - 1, r + 1 do
      local d = x * x + y * y
      if d <= r2 and d >= r1 then
        local px, py = cx + x, cy + y
        if px >= 0 and px < W and py >= 0 and py < H then img:drawPixel(px, py, col) end
      end
    end
  end
end

-- 5x7 bitmap font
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
  [","] = ".....|.....|.....|.....|.##..|.##..|..#..",
  ["-"] = ".....|.....|.....|#####|.....|.....|.....",
  ["_"] = ".....|.....|.....|.....|.....|.....|#####",
  ["/"] = "....#|....#|...#.|..#..|.#...|#....|#....",
  [":"] = ".....|.##..|.##..|.....|.##..|.##..|.....",
  ["!"] = "..#..|..#..|..#..|..#..|..#..|.....|..#..",
  ["?"] = ".###.|#...#|....#|...#.|..#..|.....|..#..",
  ["+"] = ".....|..#..|..#..|#####|..#..|..#..|.....",
  ["*"] = ".....|#.#.#|.###.|#####|.###.|#.#.#|.....",
  [">"] = ".#...|..#..|...#.|....#|...#.|..#..|.#...",
  ["<"] = "...#.|..#..|.#...|#....|.#...|..#..|...#.",
  ["="] = ".....|.....|#####|.....|#####|.....|.....",
  ["("] = "...#.|..#..|.#...|.#...|.#...|..#..|...#.",
  [")"] = ".#...|..#..|...#.|...#.|...#.|..#..|.#...",
  ["'"] = "..#..|..#..|.....|.....|.....|.....|.....",
  ["#"] = ".#.#.|#####|.#.#.|.#.#.|.#.#.|#####|.#.#.",
}

-- CJK glyphs (16x16 SimHei 1-bit); try several locations, first hit wins
local G = {}
do
  local candidates = {}
  if AIPRITE_SCRIPT_DIR and AIPRITE_SCRIPT_DIR ~= "" then
    candidates[#candidates + 1] = AIPRITE_SCRIPT_DIR .. "/aiprite_glyphs.lua"
  end
  local here = (arg and arg[0] or ""):match("^(.*)[/\\]")
  if here and here ~= "" then
    candidates[#candidates + 1] = here .. "/aiprite_glyphs.lua"
  end
  candidates[#candidates + 1] = "aiprite_glyphs.lua"
  for _, path in ipairs(candidates) do
    local ok, lib = pcall(dofile, path)
    if ok and type(lib) == "table" then G = lib break end
  end
end

local function isCJK(code)
  return (code >= 0x2E80 and code <= 0x9FFF) or (code >= 0x3000 and code <= 0x303F)
      or (code >= 0xFF00 and code <= 0xFFEF) or code == 0xB7
end

local CJK_CELL, ASCII_CELL = 16, 7

local function textWidth(str, scale)
  local w = 0
  for _, code in utf8.codes(str) do
    w = w + (isCJK(code) and 17 or 6) * scale
  end
  return w - scale
end

local function text(img, str, x, y, scale, c, a)
  local hasCJK = false
  for _, code in utf8.codes(str) do if isCJK(code) then hasCJK = true break end end
  -- ASCII glyphs are 7 rows; CJK cells are 16. Centre the short one against the tall one.
  local asciiDy = hasCJK and math.floor(4.5 * scale) or 0
  local cx = x
  for _, code in utf8.codes(str) do
    local ch = utf8.char(code)
    -- lowercase ASCII has no glyphs of its own: fall back to the capital (small-caps)
    local gl = FONT[ch] or FONT[ch:upper()]
    if gl then
      local ry = 0
      for row in gl:gmatch("[^|]+") do
        for rx = 1, #row do
          if row:sub(rx, rx) == "#" then
            rect(img, cx + (rx - 1) * scale, y + asciiDy + ry * scale, scale, scale, c, a)
          end
        end
        ry = ry + 1
      end
      cx = cx + 6 * scale
    else
      local g = G[code]
      if g then
        for ry = 1, g.h do
          local bits = g.r[ry]
          for rx = 1, #bits do
            if bits:sub(rx, rx) == "1" then
              rect(img, cx + (rx - 1) * scale, y + (ry - 1) * scale, scale, scale, c, a)
            end
          end
        end
        cx = cx + 17 * scale
      else
        cx = cx + 6 * scale
      end
    end
  end
end

local function textCenter(img, str, y, scale, c, a)
  text(img, str, math.floor((W - textWidth(str, scale)) / 2), y, scale, c, a)
end

-- draw a line centred (both axes) inside a box; handles 16px CJK cells vs 7px ASCII
local function anyCJK(str)
  for _, code in utf8.codes(str) do
    if isCJK(code) then return true end
  end
  return false
end

local function textInBox(img, str, bx, by, bw, bh, scale, c, a)
  local tw = textWidth(str, scale)
  local th = (anyCJK(str) and CJK_CELL or ASCII_CELL) * scale
  text(img, str, bx + math.floor((bw - tw) / 2), by + math.floor((bh - th) / 2), scale, c, a)
end

-- typewriter helper: characters revealed over `dur` seconds
local function typed(str, elapsed, dur)
  if elapsed <= 0 then return "" end
  if elapsed >= dur then return str end
  -- reveal by CHARACTER (utf8-safe), never by raw bytes
  local chars = 0
  for _ in utf8.codes(str) do chars = chars + 1 end
  local want = math.floor(chars * (elapsed / dur) + 0.0001)
  local cnt, last = 0, 0
  for pos in utf8.codes(str) do
    cnt = cnt + 1
    if cnt > want then break end
    last = pos
  end
  if cnt <= want then return str end
  return str:sub(1, math.max(0, last - 1))
end

local function arrow(img, x0, y0, x1, y1, c, head)
  line(img, x0, y0, x1, y1, c)
  head = head or 3
  local dx, dy = x1 - x0, y1 - y0
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 1 then return end
  local ux, uy = dx / len, dy / len
  line(img, x1, y1, math.floor(x1 - ux * head - uy * head), math.floor(y1 - uy * head + ux * head), c)
  line(img, x1, y1, math.floor(x1 - ux * head + uy * head), math.floor(y1 - uy * head - ux * head), c)
end

-- ---------------------------------------------------------------- sprites ----

local function sprite(img, map, pal, x, y, scale)
  for ry = 1, #map do
    local row = map[ry]
    for rx = 1, #row do
      local ch = row:sub(rx, rx)
      local col = pal[ch]
      if col then
        rect(img, x + (rx - 1) * scale, y + (ry - 1) * scale, scale, scale, col)
      end
    end
  end
end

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
  o = { 58, 26, 68 }, m = { 168, 86, 190 }, l = { 222, 148, 232 },
  g = { 250, 226, 252 }, d = { 116, 50, 132 }, t = { 148, 72, 166 }, T = { 96, 44, 112 },
}

local DOTS = {
  "..............",
  "....oooooo....",
  "...okkkkkko...",
  "..okkkkkkkko..",
  "..okkkkkkkko..",
  "..oobbbbbboo..",
  ".obbbbbbbbbbo.",
  ".obbbbbbbbbbo.",
  ".obbkkbbkkbbo.",
  ".obbkkbbkkbbo.",
  ".obbbbbbbbbbo.",
  "..obbbbbbbbo..",
  "...oooooooo...",
  "..............",
}
local DPAL = { o = { 18, 62, 112 }, b = { 70, 160, 230 }, k = { 18, 20, 26 } }

-- ---------------------------------------------------------------- fx assets ----

local scan = Image(W, H, ColorMode.RGB)
scan:clear(rgba({ 0, 0, 0 }, 0))
for y = 1, H - 1, 2 do
  for x = 0, W - 1 do scan:drawPixel(x, y, rgba({ 0, 0, 0 }, 24)) end
end

local vig = Image(W, H, ColorMode.RGB)
vig:clear(rgba({ 0, 0, 0 }, 0))
for y = 0, H - 1 do
  for x = 0, W - 1 do
    local dx = (x - W / 2) / (W / 2)
    local dy = (y - H / 2) / (H / 2)
    local d = math.sqrt(dx * dx + dy * dy) / 1.414
    local a = math.floor(clampv((d - 0.45) / 0.55, 0, 1) ^ 2 * 115)
    if a > 0 then vig:drawPixel(x, y, rgba({ 0, 0, 0 }, a)) end
  end
end

local flashes = {}
for i, a in ipairs({ 150, 105, 68, 38, 18 }) do
  local im = Image(W, H, ColorMode.RGB)
  im:clear(rgba({ 255, 255, 255 }, a))
  flashes[i] = im
end

local grains = {}
for g = 1, 6 do
  local im = Image(W, H, ColorMode.RGB)
  im:clear(rgba({ 0, 0, 0 }, 0))
  for _ = 1, 600 do
    local v = math.random(120, 255)
    im:drawPixel(math.random(0, W - 1), math.random(0, H - 1), rgba({ v, v, v }, 12))
  end
  grains[g] = im
end

-- ocean background gradient
local oceanGrad = Image(W, H, ColorMode.RGB)
for y = 0, H - 1 do
  local c = lerp(C.waterTop, C.waterBot, y / H)
  for x = 0, W - 1 do oceanGrad:drawPixel(x, y, rgba(c)) end
end

-- ---------------------------------------------------------------- scene 1 ----
-- Opening: white curtain on the right, "AI" revealed by a white flash mask,
-- "PRITE" revealed from under a black mask, then the logo unifies.

local SPLIT = 160

-- text that flips colour pixel-by-pixel across a vertical seam:
-- black letters on the white half, white letters on the black half
local function splitText(img, str, x, y, scl, seam)
  local cx = x
  for i = 1, #str do
    local g = FONT[str:sub(i, i)]
    if g then
      local ry = 0
      for row in g:gmatch("[^|]+") do
        for rx = 1, #row do
          if row:sub(rx, rx) == "#" then
            local px0 = cx + (rx - 1) * scl
            local col = (px0 + math.floor(scl / 2) < seam) and C.black or C.white
            rect(img, px0, y + ry * scl, scl, scl, col)
          end
        end
        ry = ry + 1
      end
      cx = cx + 6 * scl
    end
  end
end

local function sceneOpen(img, t)
  img:clear(rgba(C.bg0))
  local logoY, scl = 58, 5

  if t < 3.40 then
    -- split masks in the style of 术曲「歌姫失格」: white on the left (AI),
    -- black on the right (the R side). Just before the drop both masks flicker.
    if t >= 0.30 then
      -- fixed split: white on the left (AI), black on the right (the R side)
      rect(img, 0, 0, SPLIT, H, C.white)
      rect(img, SPLIT, 0, W - SPLIT, H, C.bg0)
      -- the word blinks out for a frame now and then, then vanishes (歌姫失格)
      local shown = t < 2.93 and math.floor((t - 0.55) / 0.0667) % 7 ~= 3
      if t >= 0.55 and shown then
        -- whole word centred on the canvas, flipping colour at the seam
        splitText(img, "AIPRITE", math.floor((W - textWidth("AIPRITE", scl)) / 2), logoY, scl, SPLIT)
      end
      if t >= 2.2 then
        -- tagline straddles the seam: black letters on the white half, white on the black half
        local tag = "一个 OpenCode 插件"
        local tx0 = math.floor((W - textWidth(tag, 1)) / 2)
        local ccx = tx0
        for _, code in utf8.codes(tag) do
          local ch = utf8.char(code)
          local cw = isCJK(code) and 17 or 6
          local col = (ccx + cw / 2 < SPLIT) and C.black or C.white
          text(img, ch, ccx, 122 + (isCJK(code) and 0 or 4), 1, col)
          ccx = ccx + cw
        end
      end
    end
  else
    -- unify: the white half wipes upward, then the logo snaps together
    local p = clampv((t - 3.40) / 0.55, 0, 1)
    if p < 1 then
      -- both halves collapse to black, the whole word snaps together in white
      rect(img, 0, 0, W, H, C.bg0)
      text(img, "AIPRITE", math.floor((W - textWidth("AIPRITE", scl)) / 2), logoY, scl, C.white)
      -- the old white half slides off to the left
      rect(img, -math.floor(p * SPLIT), 0, SPLIT, H, C.white)
    elseif t < 4.05 then
      rect(img, 0, 0, W, H, C.white)
    else
      textCenter(img, "AIPRITE", 56, 6, C.white)
      local u = clampv((t - 4.15) / 0.5, 0, 1)
      rect(img, 57, 104, math.floor(205 * u), 2, C.cyan)
      textCenter(img, "用 AI 画像素画", 122, 1, C.dim)
    end
  end

  -- water rises at the end, wiping into the ocean scene
  if t > 5.35 then
    local p = clampv((t - 5.35) / 0.65, 0, 1)
    local top = math.floor(H - p * H)
    for y = top, H - 1 do
      local c = lerp(C.waterTop, C.waterBot, (y - top) / math.max(1, H - top))
      for x = 0, W - 1 do img:drawPixel(x, y, rgba(c)) end
    end
    rect(img, 0, top, W, 2, C.cyan)
  end
end

-- ---------------------------------------------------------------- scene 2 ----
-- Origin: ocean + fish -> drain -> Aseprite timeline -> motivation.

local MILESTONES = {
  { year = "2001", label = "诞生", pos = 0.07 },
  { year = "2015", label = "开源", pos = 0.25 },
  { year = "2017", label = "Transformer", pos = 0.43 },
  { year = "2020", label = "扩展", pos = 0.61 },
  { year = "2023", label = "LLM 写码", pos = 0.79 },
  { year = "2026", label = "AIPRITE", pos = 0.96 },
}

-- pixel-art fish, facing right; two frames so the tail flicks
local FPAL = {
  f = { 226, 118, 52 },  -- fins
  d = { 206, 102, 44 },  -- back
  o = { 242, 140, 66 },  -- body
  l = { 252, 186, 120 }, -- belly
  t = { 190, 92, 40 },   -- tail
  w = { 255, 255, 255 },
  k = { 24, 16, 12 },
}
local FISH_A = {
  "........fff...........",
  "tt.....fffff..........",
  "ttt...ffdddddd........",
  "ttttt.ddoooododd......",
  "...ttdoooooodowkd.....",
  "...ttdoooooodowwd.....",
  "...ttdlllllldllld.....",
  "ttttt.ddlllllldd......",
  "ttt.....dddddd........",
  "tt......fff...........",
  "t.....................",
}
local FISH_B = {
  "........fff...........",
  ".......fffff..........",
  "t.....ffdddddd........",
  "tttt..ddoooododd......",
  "...ttdoooooodowkd.....",
  "...ttdoooooodowwd.....",
  "...ttdlllllldllld.....",
  "tttt..ddlllllldd......",
  "t.......dddddd........",
  "........fff...........",
  "......................",
}

-- flat silhouette, offset behind the fish for a drop shadow
local FISH_SHADOW = {
  f = { 6, 18, 28 }, d = { 6, 18, 28 }, o = { 6, 18, 28 }, l = { 6, 18, 28 },
  t = { 6, 18, 28 }, w = { 6, 18, 28 }, k = { 6, 18, 28 },
}

-- the line the tail writes, char by char
local CAPTION = "每个像素都有一段历史"
local CAP_X0, CAP_Y = 75, 150

local function drawFish(img, x, y, t)
  sprite(img, math.floor(t * 3) % 2 == 0 and FISH_A or FISH_B, FPAL, x, y, 3)
end

-- only the characters the tail has already passed; the freshest ones flash bright
local function drawTailCaption(img, tailX, tint)
  local i = 0
  for _, code in utf8.codes(CAPTION) do
    i = i + 1
    local cx = CAP_X0 + (i - 1) * 17
    local center = cx + 8
    if tailX >= center then
      local fresh = tailX - center < 26
      text(img, utf8.char(code), cx, CAP_Y, 1, fresh and { 236, 250, 255 } or tint)
    end
  end
end

local function sceneOrigin(img, t)
  if t < 7 then
    -- ---------------- ocean ----------------
    img:drawImage(oceanGrad)
    -- light shafts: narrow and soft, 2px core + 1px edge
    for i = 1, 4 do
      local ox = (i * 70 + math.floor(t * 5)) % 360 - 40
      for y = 0, 120 do
        local x = ox + math.floor(y * 0.35)
        for w = 0, 2 do
          if x + w >= 0 and x + w < W then
            img:drawPixel(x + w, y, rgba(w == 1 and { 24, 82, 112 } or { 30, 96, 130 }))
          end
        end
      end
    end
    -- waves
    for x = 0, W - 1 do
      local y = 22 + math.floor(math.sin(x * 0.05 + t * 2.2) * 3 + math.sin(x * 0.11 - t * 1.4) * 1.5)
      rect(img, x, y, 1, 2, { 78, 160, 196 })
      rect(img, x, y + 2, 1, 1, { 44, 118, 152 })
    end
    -- bubbles
    for i = 1, 26 do
      local speed = 9 + (i % 5) * 5
      local bx = (i * 37) % W
      local by = H - ((t * speed + i * 23) % (H + 30))
      local r = (i % 3 == 0) and 2 or 1
      disc(img, bx, math.floor(by), r, { 120, 196, 224 })
      if r > 1 then img:drawPixel(bx - 1, math.floor(by) - 1, rgba(C.white)) end
    end
    -- seaweed
    for i, sx in ipairs({ 18, 34, 286, 302 }) do
      for y = 120, H - 1 do
        local sway = math.sin(t * 1.6 + y * 0.08 + i) * 3
        img:drawPixel(sx + math.floor(sway), y, rgba({ 30, 92, 64 }))
        img:drawPixel(sx + 1 + math.floor(sway), y, rgba({ 22, 74, 52 }))
      end
    end
    -- sand: two calm layers + sparse pebbles, no busy checkerboard
    for y = H - 16, H - 1 do
      local c = (y < H - 9) and { 128, 112, 78 } or { 98, 86, 60 }
      for x = 0, W - 1 do
        img:drawPixel(x, y, rgba(c))
      end
    end
    rect(img, 0, H - 16, W, 1, { 146, 128, 90 })
    for y = H - 15, H - 1 do
      for x = 0, W - 1 do
        local hsh = (x * 13 + y * 7 + (x * y) % 17) % 53
        if hsh == 0 then
          img:drawPixel(x, y, rgba({ 150, 134, 96 }))
        elseif hsh == 1 then
          img:drawPixel(x, y, rgba({ 78, 68, 48 }))
        end
      end
    end
    -- fish: it swims in and writes the caption with its tail
    local W0, W1 = 1.0, 5.2
    local fx, fy
    if t < W0 then
      fx = -96 + (t / W0) * 176              -- swim in
    elseif t < W1 then
      fx = 80 + ((t - W0) / (W1 - W0)) * 172 -- steady writing pace
    else
      local k = t - W1
      fx = 252 + k * k * 300                 -- dash off
    end
    fy = 114 + math.sin(t * 1.7) * 5

    sprite(img, FISH_A, FISH_SHADOW, fx + 5, fy + 6, 3)
    drawTailCaption(img, fx, { 150, 200, 220 })
    drawFish(img, fx, fy, t)

    -- ink flicking off the tail while it writes
    if t > W0 and t < W1 + 0.3 then
      local j = math.floor(t * 14)
      for k = 0, 2 do
        local ox = (k * 5 + j * 3) % 13
        local oy = (k * 3 + j) % 5
        img:drawPixel(fx - 2 - ox, CAP_Y - 2 + oy, rgba(k == 0 and C.white or { 120, 200, 232 }))
      end
    end

    -- bubbles trailing from the mouth
    for i = 1, 4 do
      local ph = (t * 0.55 + i * 0.27) % 1
      local bx = fx + 60 + math.floor(math.sin(t * 2 + i) * 3)
      local by = fy + 12 - math.floor(ph * 26)
      disc(img, bx, by, i % 2 == 0 and 1 or 0, { 150, 216, 240 })
    end
  elseif t < 7.6 then
    -- ---------------- drain ----------------
    img:drawImage(oceanGrad)
    local p = (t - 7) / 0.6
    local waterline = math.floor(p * H)
    rect(img, 0, 0, W, waterline, C.bg0)
    rect(img, 0, waterline, W, 2, C.cyan)
    if waterline > 4 then
      rect(img, 0, waterline - 4, W, 2, { 60, 140, 180 })
    end
  elseif t < 13 then
    -- ---------------- timeline ----------------
    img:clear(rgba(C.bg0))
    local u = t - 7.6
    textCenter(img, "ASEPRITE 与插件的时间线", 24, 1, C.dim)
    local p = clampv(u / 4.2, 0, 1)
    local x0, x1 = 26, 294
    local lx = math.floor(x0 + (x1 - x0) * p)
    rect(img, x0, 104, lx - x0, 2, C.text)
    for mi, m in ipairs(MILESTONES) do
      local mx = math.floor(x0 + (x1 - x0) * m.pos)
      if p >= m.pos then
        local age = (p - m.pos) * 4.2
        local r = age < 0.25 and 5 or 3
        disc(img, mx, 105, r, age < 0.25 and C.cyan or C.white)
        text(img, m.year, mx - math.floor(textWidth(m.year, 2) / 2), 78, 2, age < 0.25 and C.cyan or C.white)
        -- stagger labels on two rows so neighbouring ones never collide
        local ly = (mi % 2 == 1) and 116 or 129
        text(img, m.label, mx - math.floor(textWidth(m.label, 1) / 2), ly, 1, C.text)
      end
    end
    if u > 4.4 then
      textCenter(img, "但那时还没有人做像AIprite一样的插件", 146, 1, C.dim)
    end
  else
    -- ---------------- motivation ----------------
    img:clear(rgba(C.bg0))
    local u = t - 13
    if u < 1.7 then
      textCenter(img, typed("没有人做", u, 0.6), 64, 1, C.dim)
      textCenter(img, typed("那就自己动手", u - 0.5, 0.8), 92, 2, C.white)
    elseif u < 3.3 then
      local v = u - 1.7
      textCenter(img, typed("所以我们做了", v, 0.7), 92, 2, C.cyan)
    else
      local v = u - 3.3
      textCenter(img, typed("没有别的插件", v, 0.6), 40, 3, C.white)
      textCenter(img, typed("能做到这些", v - 0.5, 0.5), 92, 3, C.white)
      if v > 1.0 then textCenter(img, "直到现在。", 148, 2, C.cyan) end
    end
  end
end

-- ---------------------------------------------------------------- scene 3 ----
-- Intro: bomb drops, fuse burns, explosion, then what this plugin is.

local function drawBomb(img, cx, cy, fuseT)
  disc(img, cx, cy, 17, C.black)
  disc(img, cx, cy, 15, { 26, 27, 34 })
  -- highlight
  for i = 1, 8 do
    img:drawPixel(cx - 8 + math.floor(i * 0.4), cy - 9 + math.floor(i * 0.2), rgba({ 70, 72, 86 }))
  end
  disc(img, cx - 6, cy - 6, 3, { 60, 62, 76 })
  -- cap
  rect(img, cx - 4, cy - 21, 9, 5, { 60, 62, 76 })
  rect(img, cx - 2, cy - 23, 5, 3, { 90, 92, 108 })
  -- fuse
  for i = 0, 9 do
    local fx = cx + 2 + math.floor(i * 0.9)
    local fy = cy - 24 - math.floor(math.sin(i * 0.5) * 3) - i
    img:drawPixel(fx, fy, rgba({ 150, 120, 70 }))
  end
  -- spark
  local sx = cx + 10
  local sy = cy - 38
  if fuseT > 0 then
    local r = 2 + (math.floor(fuseT * 12) % 2)
    disc(img, sx, sy, r, C.yellow)
    disc(img, sx, sy, 1, C.white)
    for k = 0, 3 do
      local ang = fuseT * 9 + k * 1.57
      local ex = sx + math.floor(math.cos(ang) * 5)
      local ey = sy + math.floor(math.sin(ang) * 5)
      img:drawPixel(ex, ey, rgba(C.orange))
    end
  end
end

local function sceneBomb(img, t)
  img:clear(rgba(C.bg0))
  local boomT = 3.5

  if t < boomT then
    -- drop with a small bounce
    local p = clampv(t / 0.7, 0, 1)
    local cy = math.floor(-30 + (122 + 30) * (1 - (1 - p) ^ 2))
    if t > 0.7 then cy = 122 - math.floor(math.abs(math.sin((t - 0.7) * 8)) * 4 * math.exp(-(t - 0.7) * 4)) end
    -- fuse jitter
    local shake = math.floor(clampv((t - 0.8) / 2.5, 0, 1) * 3)
    local dx = 0
    if t > 0.8 then dx = math.floor(math.sin(t * 40) * shake) end
    drawBomb(img, 160 + dx, cy, t)
    if t > 1.4 then
      -- countdown 3 -> 2 -> 1, one step every 0.7 s
      local remain = 3 - math.floor((t - 1.4) / 0.7)
      if remain < 1 then remain = 1 end
      textCenter(img, tostring(remain), 150, 2, C.red)
    end
  else
    -- explosion
    local u = t - boomT
    if u < 0.15 then
      rect(img, 0, 0, W, H, C.white)
    else
      img:clear(rgba(C.bg0))
      local e = clampv(u / 0.9, 0, 1)
      if e < 1 then
        local r = math.floor(e * 150)
        ring(img, 160, 96, r, C.orange)
        ring(img, 160, 96, math.max(0, r - 12), C.yellow)
      end
      if u < 0.5 then
        disc(img, 160, 96, math.floor((0.5 - u) * 60), C.white)
      end
      -- debris
      for i = 1, 26 do
        local ang = i * 0.618 * 6.28
        local sp = 60 + (i % 7) * 18
        local px = 160 + math.floor(math.cos(ang) * sp * e)
        local py = 96 + math.floor(math.sin(ang) * sp * e + 40 * e * e)
        local col = (i % 3 == 0) and C.orange or ((i % 3 == 1) and C.yellow or C.red)
        rect(img, px, py, 2, 2, col)
      end
    end

    -- intro text after the blast
    if t > 4.3 then
      local v = t - 4.3
      textCenter(img, typed("一个架在", v, 0.5), 40, 1, C.dim)
      local a = typed("OPENCODE", v - 0.4, 0.5)
      local b = typed("ASEPRITE", v - 0.8, 0.5)
      text(img, a, 34, 60, 2, C.cyan)
      text(img, "x", 34 + textWidth("OPENCODE", 2) + 10, 60, 2, C.dim)
      text(img, b, 34 + textWidth("OPENCODE", 2) + 34, 60, 2, C.purple)
    end
    if t > 6.2 then
      local v = t - 6.2
      local chips = { { "自然语言", C.text }, { "视觉 LLM", C.cyan }, { "像素画", C.purple } }
      local total = 0
      for _, ch in ipairs(chips) do total = total + textWidth(ch[1], 1) + 18 end
      local cx = math.floor((W - total) / 2)
      for i, ch in ipairs(chips) do
        local appear = clampv((v - (i - 1) * 0.35) / 0.4, 0, 1)
        if appear > 0 then
          frameRect(img, cx, 102, textWidth(ch[1], 1) + 10, 19, C.dim, 1)
          textInBox(img, ch[1], cx, 102, textWidth(ch[1], 1) + 10, 19, 1, ch[2])
        end
        cx = cx + textWidth(ch[1], 1) + 18
        if i < 3 then
          -- arrow fully inside the 8 px gap between the two chip frames
          arrow(img, cx - 8, 111, cx - 2, 111, C.dim, 2)
        end
      end
    end
    if t > 8.2 then
      textCenter(img, "完整 ASEPRITE LUA API", 140, 1, C.dim)
    end
  end
end

-- ---------------------------------------------------------------- scene 4 ----
-- Limits: pixels only. Big red X over a "photo", then alternatives.

local function sceneLimits(img, t)
  img:clear(rgba(C.bg0))
  -- centre text inside a panel instead of the whole screen
  local function ltext(str, x0, w, y, scale, c, a)
    text(img, str, x0 + math.floor((w - textWidth(str, scale)) / 2), y, scale, c, a)
  end
  if t < 5 then
    -- split panels
    local lw = 156
    rect(img, 4, 12, lw, 156, { 14, 16, 24 })
    frameRect(img, 4, 12, lw, 156, C.bg2, 1)
    ltext("像素素材", 4, lw, 22, 1, C.green)
    -- left: jelly sprite
    local scl = 4
    local jx = 4 + math.floor((lw - 16 * scl) / 2)
    sprite(img, JELLY, JPAL, jx, 54, scl)
    ltext("它能做什么", 4, lw, 132, 1, C.dim)
    ltext("能", 4, lw, 146, 2, C.green)

    -- right: photo frame with a big red X
    local rx = 164
    rect(img, rx, 12, 152, 156, { 18, 20, 30 })
    frameRect(img, rx, 12, 152, 156, C.bg2, 1)
    ltext("照片级", rx, 152, 22, 1, C.red)
    -- fake photo
    local px, py, pw, ph = rx + 10, 44, 132, 78
    for y = 0, ph - 1 do
      local c = lerp({ 96, 150, 200 }, { 226, 170, 120 }, y / ph)
      for x = 0, pw - 1 do img:drawPixel(px + x, py + y, rgba(c)) end
    end
    disc(img, px + 100, py + 20, 10, { 252, 226, 150 })
    -- mountains
    for x = 0, pw - 1 do
      local h1 = 30 + math.floor(math.sin(x * 0.06) * 14)
      local h2 = 18 + math.floor(math.sin(x * 0.11 + 2) * 9)
      for y = 0, h1 do img:drawPixel(px + x, py + ph - 1 - y, rgba({ 78, 96, 120 })) end
      for y = 0, h2 do img:drawPixel(px + x, py + ph - 1 - y, rgba({ 52, 68, 90 })) end
    end
    ltext("1024 x 1024", rx, 152, 130, 1, C.dim)

    -- X stamp
    if t > 2.2 then
      local p = clampv((t - 2.2) / 0.25, 0, 1)
      local sc = 1 + (1 - p) * 2
      local x0, y0 = px + 22, py + 8
      local w = math.floor((pw - 44) * sc)
      local h = math.floor((ph - 16) * sc)
      local cx, cy = px + pw / 2, py + ph / 2
      for i = 0, 3 do
        line(img, math.floor(cx - w / 2), math.floor(cy - h / 2 + i), math.floor(cx + w / 2), math.floor(cy + h / 2 + i), C.red)
        line(img, math.floor(cx + w / 2), math.floor(cy - h / 2 + i), math.floor(cx - w / 2), math.floor(cy + h / 2 + i), C.red)
      end
      ltext("不是这个", rx, 152, 150, 1, C.red)
    end
  else
    -- alternatives
    local u = t - 5
    textCenter(img, typed("需要插画?", u, 0.6), 28, 2, C.white)
    if u > 0.8 then
      textCenter(img, "本插件只画像素", 66, 1, C.dim)
    end
    local boxes = { "GPT-IMAGE", "SEED", "DOUBAO" }
    local bw, gap = 88, 14
    local total = bw * 3 + gap * 2
    local bx = math.floor((W - total) / 2)
    for i, name in ipairs(boxes) do
      local appear = clampv((u - 1.0 - (i - 1) * 0.25) / 0.3, 0, 1)
      if appear > 0 then
        local x = bx + (i - 1) * (bw + gap)
        local y = 94 + math.floor((1 - appear) * 10)
        frameRect(img, x, y, bw, 24, C.dim, 1)
        text(img, name, x + math.floor((bw - textWidth(name, 1)) / 2), y + 9, 1, C.text)
        arrow(img, W / 2, 86, x + bw / 2, y - 4, C.dim, 3)
      end
    end
    if u > 2.6 then
      textCenter(img, "我们专注本行", 136, 1, C.cyan)
    end
  end
end

-- ---------------------------------------------------------------- scene 5 ----
-- Workflow: the loop the agent actually runs (prompt -> code -> render -> check).

local FLOW = {
  { x = 24,  y = 50,  w = 64, label = "提示词",       at = 1.6 },
  { x = 104, y = 50,  w = 64, label = "智能体",       at = 2.8 },
  { x = 184, y = 50,  w = 88, label = "ASEPRITE.RUN", at = 4.0 },
  { x = 196, y = 104, w = 64, label = "自检",         at = 5.2 },
  { x = 104, y = 104, w = 64, label = "交付",         at = 6.4 },
}
local CHALK = { 180, 196, 176 }

local function chalkBox(img, x, y, w, h, reveal, col)
  if reveal <= 0 then return end
  local per = (w + h) * 2
  local n = math.floor(per * clampv(reveal, 0, 1))
  for k = 0, n - 1 do
    local d = k % per
    local px, py
    if d < w then px, py = x + d, y
    elseif d < w + h then px, py = x + w, y + (d - w)
    elseif d < w * 2 + h then px, py = x + w - (d - w - h), y + h
    else px, py = x, y + h - (d - w * 2 - h) end
    img:drawPixel(px, py, rgba(col))
  end
end

-- feedback path: down out of 自检, along the bottom, up between the boxes, into 智能体
local LOOP_PTS = { { 228, 126 }, { 228, 142 }, { 180, 142 }, { 180, 82 }, { 136, 82 }, { 136, 72 } }

local function loopPoint(p)
  local total = 0
  for i = 1, #LOOP_PTS - 1 do
    total = total + math.abs(LOOP_PTS[i + 1][1] - LOOP_PTS[i][1]) + math.abs(LOOP_PTS[i + 1][2] - LOOP_PTS[i][2])
  end
  local dist = clampv(p, 0, 1) * total
  for i = 1, #LOOP_PTS - 1 do
    local dx = LOOP_PTS[i + 1][1] - LOOP_PTS[i][1]
    local dy = LOOP_PTS[i + 1][2] - LOOP_PTS[i][2]
    local len = math.abs(dx) + math.abs(dy)
    if dist <= len then
      local u = len == 0 and 0 or dist / len
      return math.floor(LOOP_PTS[i][1] + dx * u), math.floor(LOOP_PTS[i][2] + dy * u)
    end
    dist = dist - len
  end
  return LOOP_PTS[#LOOP_PTS][1], LOOP_PTS[#LOOP_PTS][2]
end

local function sceneFlow(img, t)
  img:clear(rgba(C.bg0))

  -- board
  rect(img, 10, 8, 300, 164, C.wood)
  rect(img, 12, 10, 296, 160, C.woodLight)
  rect(img, 16, 14, 288, 148, C.board)
  frameRect(img, 16, 14, 288, 148, C.boardDark, 2)
  -- chalk tray
  rect(img, 70, 163, 180, 4, C.wood)

  -- title + the claim the diagram has to earn
  textCenter(img, "工作流", 17, 1, { 120, 170, 140 })
  if t > 0.7 then
    textCenter(img, "完整 LUA API / 任意命令", 33, 1, C.cyan)
  end

  -- the five boxes, chalk-drawn one by one
  local passed = t > 9.4
  for i, s in ipairs(FLOW) do
    local age = t - s.at
    if age > 0 then
      local isDeliver = (i == 5)
      local col = (isDeliver and passed) and C.green or { 226, 236, 220 }
      chalkBox(img, s.x, s.y, s.w, 22, age / 0.35, col)
      local lbl = typed(s.label, age - 0.15, 0.3)
      -- centre against the full label so typewriting never shifts it sideways
      local tx = s.x + math.floor((s.w - textWidth(s.label, 1)) / 2)
      local ty = s.y + 3 + (anyCJK(s.label) and 0 or 4)
      text(img, lbl, tx, ty, 1, (isDeliver and passed) and C.green or { 236, 242, 228 })
    end
  end

  -- arrows
  local function arrowAt(idx, x0, y0, x1, y1)
    if t >= FLOW[idx].at + 0.3 then
      arrow(img, x0, y0, x1, y1, CHALK, 3)
    end
  end
  arrowAt(2, 90, 61, 102, 61)
  arrowAt(3, 170, 61, 182, 61)
  arrowAt(4, 228, 73, 228, 102)
  arrowAt(5, 194, 115, 170, 115)

  -- feedback loop: check -> rewrite code -> re-run
  local lp = clampv((t - 7.9) / 1.4, 0, 1)
  if lp > 0 then
    local total = 0
    for i = 1, #LOOP_PTS - 1 do
      total = total + math.abs(LOOP_PTS[i + 1][1] - LOOP_PTS[i][1]) + math.abs(LOOP_PTS[i + 1][2] - LOOP_PTS[i][2])
    end
    local drawn = total * lp
    for i = 1, #LOOP_PTS - 1 do
      local dx = LOOP_PTS[i + 1][1] - LOOP_PTS[i][1]
      local dy = LOOP_PTS[i + 1][2] - LOOP_PTS[i][2]
      local len = math.abs(dx) + math.abs(dy)
      local use = math.min(len, drawn)
      if use > 0 then
        local ux = dx == 0 and 0 or (dx > 0 and 1 or -1)
        local uy = dy == 0 and 0 or (dy > 0 and 1 or -1)
        line(img, LOOP_PTS[i][1], LOOP_PTS[i][2],
             math.floor(LOOP_PTS[i][1] + ux * use), math.floor(LOOP_PTS[i][2] + uy * use), CHALK)
      end
      drawn = drawn - len
      if drawn <= 0 then break end
    end
    if lp >= 1 then
      arrow(img, 136, 82, 136, 71, CHALK, 3)
      textCenter(img, "不通过就改代码", 143, 1, { 170, 196, 176 })
    else
      local dx, dy = loopPoint(lp)
      rect(img, dx - 1, dy - 1, 3, 3, C.cyan)
    end
  end

  -- clean pass: tick inside the delivery box
  if passed then
    line(img, 157, 114, 159, 117, C.green)
    line(img, 159, 117, 164, 109, C.green)
  end
end

-- ---------------------------------------------------------------- scene 6 ----
-- AIprite-Video: AIprite's assets + a script -> Remotion -> mp4/gif.

local function sceneVideo(img, t)
  img:clear(rgba({ 10, 12, 18 }))
  for y = 0, H - 1, 8 do
    for x = 0, W - 1, 8 do img:drawPixel(x, y, rgba({ 16, 19, 28 })) end
  end

  -- title
  textCenter(img, "AIPRITE-VIDEO", 12, 2, C.white)
  local tw = textWidth("AIPRITE-VIDEO", 2)
  rect(img, math.floor((W - tw) / 2), 31, math.floor(tw * clampv((t - 0.2) / 0.8, 0, 1)), 1, C.purple)

  local cards = {
    { x = 20,  label = "素材",   at = 0.6 },
    { x = 118, label = "时间轴", at = 2.2 },
    { x = 216, label = "成片",   at = 3.8 },
  }
  local cw, ch, cy = 84, 96, 40

  for i, cd in ipairs(cards) do
    local age = t - cd.at
    if age > 0 then
      local slide = math.floor((1 - clampv(age / 0.3, 0, 1)) * 10)
      local x, y = cd.x, cy + slide
      rect(img, x, y, cw, ch, { 16, 19, 28 })
      frameRect(img, x, y, cw, ch, i == 3 and C.purple or { 56, 64, 90 }, 1)

      if i == 1 then
        -- the sprite AIprite drew
        local bob = math.floor(math.sin(t * 3) * 2)
        sprite(img, FISH_A, FISH_SHADOW, x + 22, y + 24 + bob, 2)
        sprite(img, math.floor(t * 3) % 2 == 0 and FISH_A or FISH_B, FPAL, x + 20, y + 22 + bob, 2)
      elseif i == 2 then
        -- keyframe strip with a sweeping playhead
        local ly = y + 36
        rect(img, x + 10, ly, cw - 20, 1, { 72, 82, 110 })
        for k = 1, 3 do
          local kx = x + 14 + (k - 1) * 24
          local on = (math.floor(t * 2) % 3) + 1 == k
          disc(img, kx, ly, on and 4 or 3, on and C.purple or { 70, 80, 108 })
        end
        local ph = x + 12 + math.floor(((t - 1) * 30) % (cw - 24))
        rect(img, ph, ly - 12, 1, 25, C.cyan)
        -- preview of the keyframed sprite
        local kk = (math.floor(t * 1.5) % 3) + 1
        rect(img, x + 24, y + 14, 36, 16, { 26, 30, 44 })
        frameRect(img, x + 24, y + 14, 36, 16, { 90, 100, 130 }, 1)
        textInBox(img, tostring(kk), x + 24, y + 14, 36, 16, 1, C.text)
      elseif i == 3 then
        -- rendered clip: sprockets + big play button + progress
        local fx0, fy0, fw, fh = x + 10, y + 14, 64, 34
        rect(img, fx0, fy0, fw, fh, { 6, 8, 14 })
        frameRect(img, fx0, fy0, fw, fh, { 90, 100, 130 }, 1)
        for sx = fx0 + 4, fx0 + fw - 4, 8 do
          rect(img, sx, fy0 - 3, 3, 2, { 70, 80, 108 })
          rect(img, sx, fy0 + fh + 1, 3, 2, { 70, 80, 108 })
        end
        local pcx, pcy = fx0 + fw / 2, fy0 + fh / 2
        disc(img, pcx, pcy, 12, { 0, 0, 0 })
        ring(img, pcx, pcy, 11, C.white)
        -- play triangle: right-pointing, nudged 1px right of centre (optical centring)
        for dy2 = -5, 5 do
          local w2 = 6 - math.abs(dy2)
          rect(img, pcx - 1, pcy + dy2, w2, 1, C.white)
        end
        local pb = clampv((t - 4.6) / 2.2, 0, 1)
        rect(img, fx0, fy0 + fh + 5, fw, 2, { 40, 46, 66 })
        rect(img, fx0, fy0 + fh + 5, math.floor(fw * pb), 2, C.purple)
      end

      textInBox(img, cd.label, x, y + ch - 20, cw, 16, 1, C.text)
    end

    if i < 3 and t > cards[i + 1].at + 0.2 then
      arrow(img, cd.x + cw + 2, cy + 46, cards[i + 1].x - 4, cy + 46, { 100, 110, 140 }, 3)
    end
  end

  if t > 4.6 then
    textCenter(img, "画好的素材，直接变成视频", 146, 1, { 170, 200, 220 })
  end
  if t > 6.2 then
    local u = clampv((t - 6.2) / 0.4, 0, 1)
    rect(img, math.floor((W - 170) / 2), 140, math.floor(170 * u), 1, C.purple)
  end
end

-- ---------------------------------------------------------------- scene 7 ----
-- Ending: Dots jumps, walks away, both GitHub URLs.

local function sceneEnd(img, t)
  img:clear(rgba(C.bg0))

  -- Dots
  local dx = 40
  local dy = 118
  local sq = 1
  if t < 0.7 then
    dx = math.floor(-30 + (t / 0.7) * 90)
  elseif t < 0.9 then
    dx = 60
  elseif t < 1.5 then
    local p = (t - 0.9) / 0.6
    dx = 60 + math.floor(p * 10)
    dy = 118 - math.floor(math.sin(p * math.pi) * 26)
    sq = 1 + math.sin(p * math.pi) * 0.15
  elseif t < 2.6 then
    dx = 70 + math.floor((t - 1.5) * 70)
  else
    dx = 400
  end
  if dx < W + 20 then
    local scl = 2
    local base = #DOTS
    local h = math.floor(base * scl / sq)
    sprite(img, DOTS, DPAL, dx, dy + (base * scl - h), scl)
    -- footprint
    if t > 1.5 and t < 2.6 and math.floor(t * 8) % 2 == 0 then
      rect(img, dx - 6, 148, 4, 2, C.dim)
    end
  end

  -- URL
  if t > 2.9 then
    local u = t - 2.9
    textCenter(img, typed("开源", u, 0.5), 34, 2, C.cyan)
    local url = "GITHUB.COM/MINECRAFT-DYL/AIPRITE"
    local shown = typed(url, u - 0.4, 1.0)
    local uw = textWidth(url, 1)
    local ux = math.floor((W - uw) / 2)
    text(img, shown, ux, 78, 1, C.text)
    if u > 1.4 and math.floor(t * 3) % 2 == 0 then
      rect(img, ux + textWidth(shown, 1) + 3, 78, 5, 7, C.cyan)
    end
    if u > 1.6 then
      -- the companion video plugin repo
      local url2 = "GITHUB.COM/MINECRAFT-DYL/AIPRITE-VIDEO"
      local shown2 = typed(url2, u - 1.6, 1.0)
      text(img, shown2, math.floor((W - textWidth(url2, 1)) / 2), 100, 1, C.dim)
      if u > 2.9 then
        textCenter(img, "视频也能用 AI 画了", 122, 1, { 120, 170, 140 })
      end
    end
  end

  -- stars
  for i = 1, 10 do
    local sx = (i * 53 + 11) % W
    local sy = (i * 31 + 7) % 70
    if (math.floor(t * 4) + i) % 5 < 2 then
      rect(img, sx, sy, 2, 2, i % 2 == 0 and C.purple or C.cyan)
    end
  end
end

-- ---------------------------------------------------------------- compositor ----

local SCENE_STARTS = { 91, 361, 511, 661, 871, 991 }
local SUB_CUTS = { 196, 205, 286, 413, 548, 586 }

local canvas = Image(W, H, ColorMode.RGB)
local splitSrc = Image(W, H, ColorMode.RGB)

local function cutAge(f)
  for _, st in ipairs(SCENE_STARTS) do
    if f >= st and f < st + 10 then return f - st, true end
  end
  for _, st in ipairs(SUB_CUTS) do
    if f >= st and f < st + 6 then return f - st, false end
  end
  return -1, false
end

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

local function rgbSplit(img, off)
  splitSrc:clear(rgba({ 0, 0, 0 }))
  splitSrc:drawImage(img)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local l = splitSrc:getPixel(clampv(x - off, 0, W - 1), y)
      local c = splitSrc:getPixel(x, y)
      local r = splitSrc:getPixel(clampv(x + off, 0, W - 1), y)
      img:drawPixel(x, y, app.pixelColor.rgba(
        app.pixelColor.rgbaR(l), app.pixelColor.rgbaG(c), app.pixelColor.rgbaB(r), 255
      ))
    end
  end
end

local function compose(img, f)
  local age, big = cutAge(f)

  local dx, dy = 0, 0
  if age >= 0 and age < (big and 5 or 3) then
    local amp = (big and 5 or 2) - age
    dx = math.floor(math.sin(f * 2.3) * amp)
    dy = math.floor(math.cos(f * 3.1) * amp * 0.6)
  end
  img:clear(rgba(C.bg0))
  img:drawImage(canvas, dx, dy)

  if age >= 0 and age < (big and 4 or 2) then
    glitchSlices(img, big and (age < 2 and 4 or 2) or 2, big and (age < 2 and 10 or 5) or 4)
  end
  if age >= 0 and age < (big and 3 or 1) then
    rgbSplit(img, big and (age == 0 and 3 or 2) or 1)
  end

  if big and age >= 0 and age <= 3 then img:drawImage(flashes[age + 1]) end
  img:drawImage(grains[(f % 6) + 1])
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
  local t = (f - 1) / FPS
  if t < 6 then
    sceneOpen(canvas, t)
  elseif t < 24 then
    sceneOrigin(canvas, t - 6)
  elseif t < 34 then
    sceneBomb(canvas, t - 24)
  elseif t < 44 then
    sceneLimits(canvas, t - 34)
  elseif t < 58 then
    sceneFlow(canvas, t - 44)
  elseif t < 66 then
    sceneVideo(canvas, t - 58)
  else
    sceneEnd(canvas, t - 66)
  end
  compose(img, f)
  s.frames[f].duration = T
end

s:saveCopyAs(dir .. "/aiprite_promo_v2.aseprite")
print("promo v2: " .. N .. " frames / " .. (N / FPS) .. "s")
s:close()
