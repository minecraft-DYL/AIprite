-- AIprite covers: 16:9 (320x180 -> 4x = 1280x720) and 4:3 (320x240 -> 3x = 960x720).
-- Reuses the promo glyph/font/sprite assets. No title text on the cover (by design):
-- brand AIPRITE + hero fish + feature tagline only.
--   aseprite -b -script examples/make_covers.lua   (AIPRITE_SCRIPT_DIR=AIPRITE_SCRIPT_DIR)
local dir = os.getenv("AIPRITE_OUTPUT_DIR") or "."

local C = {
  bg0 = { 8, 9, 14 }, bg1 = { 16, 17, 26 }, bg2 = { 26, 28, 40 },
  white = { 255, 255, 255 }, dim = { 92, 96, 116 }, text = { 168, 174, 196 },
  cyan = { 110, 231, 255 }, purple = { 192, 132, 252 }, orange = { 245, 158, 66 },
}

-- 5x7 bitmap font (same as make_promo_canvas.lua)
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
  ["-"] = ".....|.....|.....|#####|.....|.....|.....",
  ["/"] = "....#|....#|...#.|..#..|.#...|#....|#....",
  ["."] = ".....|.....|.....|.....|.....|.##..|.##..",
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
}

-- CJK glyphs (16x16 SimHei 1-bit)
local G = {}
do
  local cands = {}
  local envDir = os.getenv("AIPRITE_SCRIPT_DIR")
  if envDir and envDir ~= "" then cands[#cands + 1] = envDir .. "/aiprite_glyphs.lua" end
  cands[#cands + 1] = "aiprite_glyphs.lua"
  for _, p in ipairs(cands) do
    local ok, lib = pcall(dofile, p)
    if ok and type(lib) == "table" then G = lib break end
  end
end

local function isCJK(code)
  return (code >= 0x2E80 and code <= 0x9FFF) or (code >= 0x3000 and code <= 0x303F)
      or (code >= 0xFF00 and code <= 0xFFEF) or code == 0xB7
end

local function rgba(c, a) return app.pixelColor.rgba(c[1], c[2], c[3], a or 255) end

local function makeCanvas(w, h)
  local s = Sprite(w, h, ColorMode.RGB)
  return s, s.layers[1]:cel(1).image
end

local function drawCover(img, W, H)
  local function rect(x0, y0, w, h, c, a)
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
  local function frameRect(x, y, w, h, c, t)
    rect(x, y, w, t, c)
    rect(x, y + h - t, w, t, c)
    rect(x, y, t, h, c)
    rect(x + w - t, y, t, h, c)
  end
  local function disc(cx, cy, r, c, a)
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
  local function dashedFrame(x, y, w, h, c, dash, gap)
    -- selection-style dashed frame with corner handles
    for x1 = x, x + w - 1, dash + gap do
      rect(x1, y, math.min(dash, x + w - x1), 1, c)
      rect(x1, y + h - 1, math.min(dash, x + w - x1), 1, c)
    end
    for y1 = y, y + h - 1, dash + gap do
      rect(x, y1, 1, math.min(dash, y + h - y1), c)
      rect(x + w - 1, y1, 1, math.min(dash, y + h - y1), c)
    end
    for _, hx in ipairs({ x - 1, x + w }) do
      for _, hy in ipairs({ y - 1, y + h }) do
        rect(hx, hy, 2, 2, C.white)
        frameRect(hx, hy, 2, 2, C.bg0, 1)
      end
    end
  end
  local function text(str, x, y, scale, c, a)
    local hasCJK = false
    for _, code in utf8.codes(str) do if isCJK(code) then hasCJK = true break end end
    local asciiDy = hasCJK and math.floor(4.5 * scale) or 0
    local cx = x
    for _, code in utf8.codes(str) do
      local ch = utf8.char(code)
      local gl = FONT[ch] or FONT[ch:upper()]
      if gl then
        local ry = 0
        for row in gl:gmatch("[^|]+") do
          for rx = 1, #row do
            if row:sub(rx, rx) == "#" then
              rect(cx + (rx - 1) * scale, y + asciiDy + ry * scale, scale, scale, c, a)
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
                rect(cx + (rx - 1) * scale, y + (ry - 1) * scale, scale, scale, c, a)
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
  local function textWidth(str, scale)
    local w = 0
    for _, code in utf8.codes(str) do
      w = w + (isCJK(code) and 17 or 6) * scale
    end
    return w - scale
  end
  local function textCenter(str, y, scale, c, a)
    text(str, math.floor((W - textWidth(str, scale)) / 2), y, scale, c, a)
  end
  local function sprite(map, pal, x, y, scale, shadow)
    if shadow then
      local sp = { 6, 18, 28 }
      for ry = 1, #map do
        for rx = 1, #map[ry] do
          if pal[map[ry]:sub(rx, rx)] then
            rect(x + (rx - 1) * scale + 4, y + (ry - 1) * scale + 5, scale, scale, sp)
          end
        end
      end
    end
    for ry = 1, #map do
      local row = map[ry]
      for rx = 1, #row do
        local col = pal[row:sub(rx, rx)]
        if col then rect(x + (rx - 1) * scale, y + (ry - 1) * scale, scale, scale, col) end
      end
    end
  end

  local FISH = {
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
  local FPAL = {
    f = { 226, 118, 52 }, d = { 206, 102, 44 }, o = { 242, 140, 66 },
    l = { 252, 186, 120 }, t = { 190, 92, 40 }, w = { 255, 255, 255 }, k = { 24, 16, 12 },
  }

  -- background: deep navy + subtle dot grid
  rect(0, 0, W, H, C.bg0)
  for y = 0, H - 1, 8 do
    for x = 0, W - 1, 8 do
      if ((x + y) / 8) % 2 == 0 then img:drawPixel(x, y, rgba(C.bg2)) end
    end
  end
  -- scanlines
  for y = 1, H - 1, 3 do
    for x = 0, W - 1 do img:drawPixel(x, y, rgba({ 0, 0, 0 }, 26)) end
  end
  -- corner vignette
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local dx, dy = math.abs(x - W / 2) / (W / 2), math.abs(y - H / 2) / (H / 2)
      local d = math.sqrt(dx * dx + dy * dy) / 1.42
      local a = math.floor(math.max(0, (d - 0.55) / 0.45) ^ 2 * 130)
      if a > 0 then img:drawPixel(x, y, rgba({ 0, 0, 0 }, a)) end
    end
  end

  -- hero fish + editor selection frame (right side on 16:9, top-centre on 4:3)
  local wide = (H == 180)
  local scl = wide and 5 or 7
  local fx = wide and 196 or math.floor((W - 22 * scl) / 2)
  local fy = wide and 74 or 36
  local fw, fh = 22 * scl, 11 * scl
  sprite(FISH, FPAL, fx, fy, scl, true)
  -- ink dots flicking off the tail
  local ink = { { -14, -6 }, { -26, 2 }, { -38, 10 } }
  for i, p in ipairs(ink) do
    disc(fx + p[1], fy + p[2], i % 2 + 1, C.cyan, 220)
  end
  dashedFrame(fx - 8, fy - 8, fw + 16, fh + 16, C.cyan, 4, 4)
  -- bubbles rising from the mouth
  for i, b in ipairs({ { 26, -10, 2 }, { 38, -22, 1 }, { 20, -32, 2 } }) do
    disc(fx + fw - b[1], fy + b[2] + 24, b[3], { 150, 216, 240 })
  end

  -- brand block (left-aligned on 16:9, centred on 4:3)
  local brandScale = wide and 4 or 4
  local bw = textWidth("AIPRITE", brandScale)
  local bx = wide and 14 or math.floor((W - bw) / 2)
  local by = wide and 26 or math.floor(H * 0.56)
  text("AIPRITE", bx, by, brandScale, C.white)
  rect(bx, by + 7 * brandScale + 4, math.floor(bw * 0.86), 2, C.cyan)
  rect(bx + math.floor(bw * 0.86) + 4, by + 7 * brandScale + 4, bw - math.floor(bw * 0.86) - 4, 2, C.purple)

  -- feature tagline (not the video title)
  if wide then
    text("OPENCODE PLUGIN", bx, by + 7 * brandScale + 14, 1, C.dim)
    text("FULL LUA API", bx, by + 7 * brandScale + 26, 1, { 120, 170, 140 })
  else
    textCenter("OPENCODE PLUGIN", by + 7 * brandScale + 14, 1, C.dim)
    textCenter("像素画 - 时间轴 - 成片", by + 7 * brandScale + 28, 1, { 170, 200, 220 })
  end

  -- repo footer
  textCenter("GITHUB.COM/MINECRAFT-DYL/AIPRITE", H - 14, 1, C.text)

  -- frame
  frameRect(0, 0, W, H, { 40, 46, 66 }, 1)
  for _, p in ipairs({ { 0, 0 }, { W - 4, 0 }, { 0, H - 4 }, { W - 4, H - 4 } }) do
    rect(p[1], p[2], 4, 4, C.cyan)
    rect(p[1] + 1, p[2] + 1, 2, 2, C.bg0)
  end
end

-- 16:9 master
do
  local s, img = makeCanvas(320, 180)
  drawCover(img, 320, 180)
  s:saveAs(dir .. "/cover_16x9_raw.png")
  s:close()
end
-- 4:3 master
do
  local s, img = makeCanvas(320, 240)
  drawCover(img, 320, 240)
  s:saveAs(dir .. "/cover_4x3_raw.png")
  s:close()
end
print("covers: 320x180 + 320x240 masters written")
