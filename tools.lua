-- tools.lua - AIprite tool registry: schemas (for the LLM) + executors (for Aseprite)
-- Every tool: { name, desc, params (schema table), exec = function(args, ctx) -> string|table }
local Util = require("lib.util")

local Tools = {}
Tools.list = {}

local function tool(name, desc, params, exec)
  Tools.list[#Tools.list + 1] = { name = name, desc = desc, params = params, exec = exec }
end

local function num(v, d)
  local n = tonumber(v)
  if n == nil then return d end
  return n
end

local function str(v, d)
  if type(v) == "string" then return v end
  if v == nil then return d end
  return tostring(v)
end

local function bool(v, d)
  if v == nil then return d end
  return v == true or v == "true" or v == 1 or v == "1"
end

local function require_args(args, names)
  for _, n in ipairs(names) do
    if args[n] == nil then
      error(n .. " is required (got: " .. (type(args[n]) == "nil" and "missing" or tostring(args[n])) .. ")")
    end
  end
end

-- ---------- context helpers -------------------------------------------------

function Tools.color_mode_name(mode)
  if mode == ColorMode.RGB then return "rgb" end
  if mode == ColorMode.GRAYSCALE then return "grayscale" end
  if mode == ColorMode.INDEXED then return "indexed" end
  return tostring(mode)
end

function Tools.parse_mode(s)
  s = (str(s, "rgb")):lower()
  if s == "rgb" or s == "rgba" then return ColorMode.RGB end
  if s == "grayscale" or s == "gray" or s == "grey" then return ColorMode.GRAYSCALE end
  if s == "indexed" or s == "index" or s == "palette" then return ColorMode.INDEXED end
  return nil
end

function Tools.resolve_layer(sprite, ref)
  if ref == nil or ref == "" then
    local l = app.layer
    if l and l.sprite == sprite then return l end
    return sprite.layers[#sprite.layers]
  end
  if type(ref) == "number" then
    return sprite.layers[math.floor(ref)]
  end
  local s = tostring(ref):lower()
  for _, l in ipairs(sprite.layers) do
    if l.name:lower() == s then return l end
  end
  for _, l in ipairs(sprite.layers) do
    if l.name:lower():find(s, 1, true) then return l end
  end
  return nil
end

local function resolve_frame(sprite, n)
  if n == nil or n == "" then
    local f = app.frame
    if f and f.sprite == sprite then return f.frameNumber end
    return 1
  end
  local idx = math.floor(num(n, 1))
  if idx < 1 or not sprite.frames[idx] then
    error("frame out of range: " .. idx .. " (total " .. #sprite.frames .. ")")
  end
  return idx
end

-- make sure the cel of (layer, frame) exists and its image covers the whole sprite
local function target_image(sprite, layer, frameNumber)
  local cel = layer:cel(frameNumber)
  if not cel then
    sprite:newCel(layer, frameNumber)
    cel = layer:cel(frameNumber)
  end
  if not cel then error("cannot create cel on layer '" .. layer.name .. "' frame " .. frameNumber) end
  local img = cel.image
  local full = img and img.width == sprite.width and img.height == sprite.height
    and cel.position.x == 0 and cel.position.y == 0
  if not full then
    local merged = Image(sprite.width, sprite.height, sprite.colorMode)
    if img then merged:drawImage(img, cel.position.x, cel.position.y) end
    cel.image = merged
    cel.position = Point(0, 0)
    img = cel.image
  end
  return img, cel
end

local function erase_color(sprite)
  if sprite.colorMode == ColorMode.INDEXED then
    return Color { index = sprite.transparentColor }
  end
  return Color { r = 0, g = 0, b = 0, a = 0 }
end

-- map any color spec to a raw pixel value for the sprite's color mode
local function pixel_value(sprite, spec)
  if spec == nil then return nil end
  if spec == "erase" or spec == "transparent" or spec == "clear" then
    local ec = erase_color(sprite)
    if sprite.colorMode == ColorMode.INDEXED then return sprite.transparentColor end
    if sprite.colorMode == ColorMode.GRAYSCALE then
      return app.pixelColor.graya(0, 0)
    end
    return app.pixelColor.rgba(ec.red, ec.green, ec.blue, 0)
  end
  local c
  if type(spec) == "string" and spec:match("^index:%-?%d+$") then
    c = Color { index = tonumber(spec:match("^index:(%-?%d+)")) }
  else
    c = Util.color_from(spec)
  end
  if c == nil then error("bad color spec: " .. tostring(spec)) end
  if sprite.colorMode == ColorMode.INDEXED then
    if c.index ~= nil and c.index >= 0 then return c.index end
    -- nearest palette entry for hex colors
    local pal = sprite.palettes[1]
    local best, bestd = 0, math.huge
    for i = 0, #pal - 1 do
      local pc = pal:getColor(i)
      local d = (pc.red - c.red) ^ 2 + (pc.green - c.green) ^ 2 + (pc.blue - c.blue) ^ 2
        + (pc.alpha - c.alpha) ^ 2
      if d < bestd then best, bestd = i, d end
    end
    return best
  end
  if sprite.colorMode == ColorMode.GRAYSCALE then
    return app.pixelColor.graya(math.floor((c.red + c.green + c.blue) / 3), c.alpha)
  end
  return app.pixelColor.rgba(c.red, c.green, c.blue, c.alpha)
end

-- ---------- shape rasterization ---------------------------------------------

local function put(img, x, y, pv)
  if x >= 0 and y >= 0 and x < img.width and y < img.height then
    img:drawPixel(x, y, pv)
  end
end

local function draw_line_pixels(x1, y1, x2, y2, fn)
  x1, y1, x2, y2 = math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2)
  local dx = math.abs(x2 - x1)
  local dy = math.abs(y2 - y1)
  local sx = x1 < x2 and 1 or -1
  local sy = y1 < y2 and 1 or -1
  local err = dx - dy
  local x, y = x1, y1
  while true do
    fn(x, y)
    if x == x2 and y == y2 then break end
    local e2 = err * 2
    if e2 > -dy then err = err - dy; x = x + sx end
    if e2 < dx then err = err + dx; y = y + sy end
  end
end

local function draw_ellipse_pixels(x0, y0, w, h, fn)
  local a = w / 2
  local b = h / 2
  local cx = x0 + a
  local cy = y0 + b
  if a < 1 or b < 1 then
    fn(math.floor(cx), math.floor(cy))
    return
  end
  local a2, b2 = a * a, b * b
  local x, y = 0, math.floor(b)
  local dx, dy = 2 * b2 * x, 2 * a2 * y
  local d = b2 - a2 * b + 0.25 * a2
  while dx < dy do
    fn(math.floor(cx + x), math.floor(cy + y)); fn(math.floor(cx - x), math.floor(cy + y))
    fn(math.floor(cx + x), math.floor(cy - y)); fn(math.floor(cx - x), math.floor(cy - y))
    if d < 0 then x = x + 1; dx = dx + 2 * b2; d = d + dx + b2
    else x = x + 1; y = y - 1; dx = dx + 2 * b2; dy = dy - 2 * a2; d = d + dx - dy + b2 end
  end
  d = b2 * (x + 0.5) * (x + 0.5) + a2 * (y - 1) * (y - 1) - a2 * b2
  while y >= 0 do
    fn(math.floor(cx + x), math.floor(cy + y)); fn(math.floor(cx - x), math.floor(cy + y))
    fn(math.floor(cx + x), math.floor(cy - y)); fn(math.floor(cx - x), math.floor(cy - y))
    if d > 0 then y = y - 1; dy = dy - 2 * a2; d = d - dy + a2
    else y = y - 1; x = x + 1; dx = dx + 2 * b2; dy = dy - 2 * a2; d = d + dx - dy + a2 end
  end
end

local function flood_fill(img, sx, sy, pv)
  sx, sy = math.floor(sx), math.floor(sy)
  if sx < 0 or sy < 0 or sx >= img.width or sy >= img.height then return 0 end
  local target = img:getPixel(sx, sy)
  if target == pv then return 0 end
  local count = 0
  local stack = { { sx, sy } }
  local W, H = img.width, img.height
  while #stack > 0 do
    local seg = table.remove(stack)
    local x, y = seg[1], seg[2]
    while x >= 0 and img:getPixel(x, y) == target do x = x - 1 end
    x = x + 1
    local span_up, span_down = false, false
    while x < W and img:getPixel(x, y) == target do
      img:drawPixel(x, y, pv)
      count = count + 1
      if y > 0 then
        local above = img:getPixel(x, y - 1) == target
        if above and not span_up then stack[#stack + 1] = { x, y - 1 }; span_up = true
        elseif not above then span_up = false end
      end
      if y < H - 1 then
        local below = img:getPixel(x, y + 1) == target
        if below and not span_down then stack[#stack + 1] = { x, y + 1 }; span_down = true
        elseif not below then span_down = false end
      end
      x = x + 1
    end
  end
  return count
end

-- ---------- tools ------------------------------------------------------------

tool("get_canvas_info", "Get full info about the active sprite: size, color mode, frames, layers, tags, palette (first 32 colors), selection, filename. Call this first.", {},
function(args, ctx)
  local s = ctx.sprite()
  local out = {}
  out.size = s.width .. "x" .. s.height
  out.color_mode = Tools.color_mode_name(s.colorMode)
  out.frames = #s.frames
  local durs = {}
  for i, f in ipairs(s.frames) do
    durs[#durs + 1] = (i - 1) .. ":" .. string.format("%.2fs", f.duration)
  end
  out.frame_durations = table.concat(durs, " ")
  local layers = {}
  for i, l in ipairs(s.layers) do
    layers[#layers + 1] = i .. "=" .. l.name .. (l.isVisible and "" or "(hidden)")
      .. (l.isBackground and "[bg]" or "") .. " op:" .. l.opacity .. " blend:" .. tostring(l.blendMode)
  end
  out.layers = table.concat(layers, " | ")
  local tags = {}
  for _, t in ipairs(s.tags) do
    tags[#tags + 1] = t.name .. "[" .. t.fromFrame.frameNumber .. "-" .. t.toFrame.frameNumber .. "]"
  end
  out.tags = #tags > 0 and table.concat(tags, " ") or "(none)"
  local pal = s.palettes[1]
  local cols = {}
  for i = 0, math.min(#pal, 32) - 1 do
    cols[#cols + 1] = Util.rgba_to_hex(pal:getColor(i))
  end
  out.palette = "#" .. #pal .. ": " .. table.concat(cols, " ")
  if not s.selection.isEmpty then
    local b = s.selection.bounds
    out.selection = b.x .. "," .. b.y .. " " .. b.width .. "x" .. b.height
  else
    out.selection = "(none)"
  end
  out.grid = s.gridBounds.width .. "x" .. s.gridBounds.height
  out.filename = s.filename ~= "" and s.filename or "(unsaved)"
  out.modified = s.isModified
  if s.colorMode == ColorMode.INDEXED then out.transparent_index = s.transparentColor end
  return out
end)

tool("new_sprite", "Create a NEW sprite document and make it active. color_mode: rgb|grayscale|indexed.", {
  width = { type = "integer", minimum = 1, maximum = 16384 },
  height = { type = "integer", minimum = 1, maximum = 16384 },
  color_mode = { type = "string", enum = { "rgb", "grayscale", "indexed" } }
}, function(args, ctx)
  local w = math.floor(num(args.width, 32))
  local h = math.floor(num(args.height, 32))
  local mode = Tools.parse_mode(args.color_mode) or ColorMode.RGB
  -- Reuse an existing blank sprite of the same size instead of spawning yet
  -- another tab (models that misread the canvas used to create one per turn).
  for _, existing in ipairs(app.sprites) do
    if existing.width == w and existing.height == h and existing.colorMode == mode then
      local blank = true
      for _, layer in ipairs(existing.layers) do
        if layer.isImage then
          local cel = layer:cel(1)
          local img = cel and cel.image
          if img and not img:isEmpty() then
            blank = false
            break
          end
        end
      end
      if blank then
        app.activeSprite = existing
        return "reusing the existing blank " .. w .. "x" .. h .. " sprite (no new tab created)"
      end
    end
  end
  local s = Sprite(w, h, mode)
  app.activeSprite = s
  return "created " .. w .. "x" .. h .. " " .. Tools.color_mode_name(mode)
end)

tool("resize_canvas", "Resize the CANVAS (content stays at top-left, no scaling). To scale content use resize_sprite.", {
  width = { type = "integer", minimum = 1, maximum = 16384 },
  height = { type = "integer", minimum = 1, maximum = 16384 }
}, function(args, ctx)
  local s = ctx.sprite()
  local w, h = math.floor(num(args.width, s.width)), math.floor(num(args.height, s.height))
  s.width, s.height = w, h
  return "canvas now " .. w .. "x" .. h
end)

tool("resize_sprite", "Scale the whole sprite (and its content) to a new size.", {
  width = { type = "integer", minimum = 1, maximum = 16384 },
  height = { type = "integer", minimum = 1, maximum = 16384 }
}, function(args, ctx)
  local s = ctx.sprite()
  local w, h = math.floor(num(args.width, s.width)), math.floor(num(args.height, s.height))
  s:resize(w, h)
  return "sprite scaled to " .. w .. "x" .. h
end)

tool("crop", "Crop the sprite to a region.", {
  x = { type = "integer" }, y = { type = "integer" },
  width = { type = "integer", minimum = 1 }, height = { type = "integer", minimum = 1 }
}, function(args, ctx)
  local s = ctx.sprite()
  s:crop(math.floor(num(args.x, 0)), math.floor(num(args.y, 0)),
    math.floor(num(args.width, s.width)), math.floor(num(args.height, s.height)))
  return "cropped to " .. s.width .. "x" .. s.height
end)

tool("set_color_mode", "Convert the sprite color mode. rgb|grayscale|indexed.", {
  mode = { type = "string", enum = { "rgb", "grayscale", "indexed" } }
}, function(args, ctx)
  local s = ctx.sprite()
  local mode = Tools.parse_mode(args.mode)
  if not mode then error("bad mode") end
  if s.colorMode == mode then return "already " .. args.mode end
  app.activeSprite = s
  local fmt = mode == ColorMode.RGB and "rgb" or (mode == ColorMode.GRAYSCALE and "grayscale" or "indexed")
  app.command.ChangePixelFormat { format = fmt, ui = false }
  return "color mode now " .. Tools.color_mode_name(s.colorMode)
end)

tool("add_layer", "Add a new transparent layer (on top).", { name = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  local l = s:newLayer()
  if args.name then l.name = str(args.name, "Layer") end
  return "added layer '" .. l.name .. "' at stack index " .. l.stackIndex
end)

tool("add_group", "Add a new layer group.", { name = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  local g = s:newGroup()
  if args.name then g.name = str(args.name, "Group") end
  return "added group '" .. g.name .. "'"
end)

tool("delete_layer", "Delete a layer by name or 1-based index.", { layer = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  local l = Tools.resolve_layer(s, args.layer)
  if not l then error("layer not found: " .. tostring(args.layer)) end
  local name = l.name
  s:deleteLayer(l)
  return "deleted layer '" .. name .. "'"
end)

tool("rename_layer", "Rename a layer.", {
  layer = { type = "string" }, name = { type = "string" }
}, function(args, ctx)
  local s = ctx.sprite()
  local l = Tools.resolve_layer(s, args.layer)
  if not l then error("layer not found: " .. tostring(args.layer)) end
  l.name = str(args.name, l.name)
  return "renamed to '" .. l.name .. "'"
end)

tool("set_layer_properties", "Set layer visibility/opacity/blend/continuity. blend_mode: 0 normal,1 multiply,2 screen,3 overlay,4 darken,5 lighten,6 color_dodge,7 color_burn,8 hard_light,9 soft_light,10 difference,11 exclusion,12 hue,13 saturation,14 color,15 luminosity,16 addition,17 subtract,18 divide.", {
  layer = { type = "string" },
  visible = { type = "boolean" }, opacity = { type = "integer", minimum = 0, maximum = 255 },
  blend_mode = { type = "integer", minimum = 0, maximum = 18 }, continuous = { type = "boolean" }
}, function(args, ctx)
  local s = ctx.sprite()
  local l = Tools.resolve_layer(s, args.layer)
  if not l then error("layer not found: " .. tostring(args.layer)) end
  if args.visible ~= nil then l.isVisible = bool(args.visible, l.isVisible) end
  if args.opacity ~= nil then l.opacity = math.floor(num(args.opacity, l.opacity)) end
  if args.blend_mode ~= nil then l.blendMode = math.floor(num(args.blend_mode, l.blendMode)) end
  if args.continuous ~= nil then l.isContinuous = bool(args.continuous, l.isContinuous) end
  return ("layer '%s' updated (visible=%s opacity=%d blend=%d)")
    :format(l.name, tostring(l.isVisible), l.opacity, l.blendMode)
end)

tool("reorder_layer", "Move a layer to a new position in the stack (1 = bottom).", {
  layer = { type = "string" }, stack_index = { type = "integer", minimum = 1 }
}, function(args, ctx)
  local s = ctx.sprite()
  local l = Tools.resolve_layer(s, args.layer)
  if not l then error("layer not found: " .. tostring(args.layer)) end
  l.stackIndex = math.floor(num(args.stack_index, l.stackIndex))
  return "layer '" .. l.name .. "' now at stack index " .. l.stackIndex
end)

tool("duplicate_layer", "Duplicate a layer (with all its cels).", { layer = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  local l = Tools.resolve_layer(s, args.layer)
  if not l then error("layer not found: " .. tostring(args.layer)) end
  local nl = s:newLayer()
  nl.name = l.name .. " copy"
  nl.opacity = l.opacity
  nl.blendMode = l.blendMode
  for _, cel in ipairs(l.cels) do
    local cel2 = s:newCel(nl, cel.frameNumber)
    cel2.image = Image(cel.image)
    cel2.position = cel.position
  end
  return "duplicated '" .. l.name .. "'"
end)

tool("flatten_layers", "Flatten all visible layers into one.", {},
function(args, ctx)
  local s = ctx.sprite()
  s:flatten()
  return "flattened, now " .. #s.layers .. " layer(s)"
end)

tool("add_frame", "Add a new animation frame (copy of previous frame by default) at optional 1-based position.", {
  at = { type = "integer" }, copy_previous = { type = "boolean" }
}, function(args, ctx)
  local s = ctx.sprite()
  local f
  if args.at then
    local at = math.floor(num(args.at, #s.frames + 1))
    at = math.max(1, math.min(at, #s.frames + 1))
    f = bool(args.copy_previous, true) and s:newFrame(at) or s:newEmptyFrame(at)
  else
    f = bool(args.copy_previous, true) and s:newFrame() or s:newEmptyFrame()
  end
  return "added frame " .. f.frameNumber .. ", total " .. #s.frames
end)

tool("delete_frame", "Delete a frame by 1-based number.", { frame = { type = "integer", minimum = 1 } },
function(args, ctx)
  local s = ctx.sprite()
  local idx = resolve_frame(s, args.frame)
  s:deleteFrame(s.frames[idx])
  return "deleted frame " .. idx .. ", total " .. #s.frames
end)

tool("set_frame_duration", "Set a frame duration in seconds (animation timing).", {
  frame = { type = "integer", minimum = 1 }, seconds = { type = "number", minimum = 0.01, maximum = 100 }
}, function(args, ctx)
  local s = ctx.sprite()
  local idx = resolve_frame(s, args.frame)
  s.frames[idx].duration = num(args.seconds, 0.1)
  return ("frame %d duration = %.2fs"):format(idx, s.frames[idx].duration)
end)

tool("add_tag", "Tag a frame range (animation clip), e.g. walk/run/idle.", {
  from = { type = "integer", minimum = 1 }, to = { type = "integer", minimum = 1 },
  name = { type = "string" }
}, function(args, ctx)
  local s = ctx.sprite()
  local from = math.max(1, math.min(math.floor(num(args.from, 1)), #s.frames))
  local to = math.max(from, math.min(math.floor(num(args.to, from)), #s.frames))
  local t = s:newTag(from, to)
  t.name = str(args.name, "tag" .. (#s.tags + 1))
  return ("tag '%s' on frames %d-%d"):format(t.name, from, to)
end)

tool("delete_tag", "Delete a tag by name.", { name = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  local name = str(args.name, ""):lower()
  for _, t in ipairs(s.tags) do
    if t.name:lower() == name then
      s:deleteTag(t)
      return "deleted tag '" .. name .. "'"
    end
  end
  error("tag not found: " .. name)
end)

tool("get_palette", "Get the full palette as hex colors.", {},
function(args, ctx)
  local s = ctx.sprite()
  local pal = s.palettes[1]
  local cols = {}
  for i = 0, #pal - 1 do cols[#cols + 1] = Util.rgba_to_hex(pal:getColor(i)) end
  return { count = #pal, colors = cols }
end)

tool("set_palette", "Replace the whole palette (max 256 colors) with hex colors like '#ff0000'.", {
  colors = { type = "array" }
}, function(args, ctx)
  local s = ctx.sprite()
  local cols = args.colors
  if type(cols) ~= "table" or #cols == 0 then error("colors array required") end
  local pal = Palette(math.min(#cols, 256))
  for i = 1, math.min(#cols, 256) do
    local c = Util.color_from(cols[i])
    if c == nil then error("bad color at index " .. i .. ": " .. tostring(cols[i])) end
    pal:setColor(i - 1, c)
  end
  s:setPalette(pal)
  return "palette set with " .. math.min(#cols, 256) .. " colors"
end)

tool("load_palette", "Load a palette file (.gpl/.pal/.aseprite...).", { file = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  s:loadPalette(str(args.file, ""))
  return "palette loaded, now " .. #s.palettes[1] .. " colors"
end)

tool("save_palette", "Save the current palette to a file.", { file = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  s.palettes[1]:saveAs(str(args.file, ""))
  return "palette saved"
end)

tool("set_fg_color", "Set the foreground color (affects interactive painting, not AI drawing).", { color = { type = "string" } },
function(args, ctx)
  local c = Util.color_from(args.color)
  if not c then error("bad color") end
  app.fgColor = c
  return "fg color set"
end)

tool("set_transparent_index", "Set which palette index is transparent (indexed mode).", { index = { type = "integer", minimum = 0, maximum = 255 } },
function(args, ctx)
  local s = ctx.sprite()
  s.transparentColor = math.floor(num(args.index, 0))
  return "transparent index = " .. s.transparentColor
end)

-- ---------- drawing ---------------------------------------------------------

tool("draw_pixels", "Paint individual pixels. pixels = [[x, y, color], ...] where color is '#rrggbb', '#rrggbbaa', 'index:N' (indexed), or 'erase'. Bulk limit 20000 pixels per call.", {
  pixels = { type = "array" },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  if type(args.pixels) ~= "table" or #args.pixels == 0 then error("pixels array required") end
  local img = target_image(s, layer, fnum)
  local n, skipped = 0, 0
  for i, p in ipairs(args.pixels) do
    if i > 20000 then skipped = #args.pixels - 20000; break end
    if type(p) == "table" and #p >= 2 then
      local pv = pixel_value(s, p[3])
      if pv ~= nil then
        img:drawPixel(math.floor(num(p[1], 0)), math.floor(num(p[2], 0)), pv)
        n = n + 1
      end
    end
  end
  return ("drew %d px on '%s' f%d%s"):format(n, layer.name, fnum,
    skipped > 0 and (" (skipped " .. skipped .. " over limit)") or "")
end)

tool("draw_line", "Draw a line (Bresenham).", {
  x1 = { type = "integer" }, y1 = { type = "integer" },
  x2 = { type = "integer" }, y2 = { type = "integer" },
  color = { type = "string" }, layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img = target_image(s, layer, fnum)
  local pv = pixel_value(s, args.color)
  if pv == nil then error("color required") end
  require_args(args, { "x1", "y1", "x2", "y2" })
  draw_line_pixels(num(args.x1, 0), num(args.y1, 0), num(args.x2, 0), num(args.y2, 0),
    function(x, y) put(img, x, y, pv) end)
  return ("line on '%s' f%d"):format(layer.name, fnum)
end)

tool("draw_rect", "Draw a rectangle (stroke, or filled with fill=true).", {
  x = { type = "integer" }, y = { type = "integer" },
  width = { type = "integer", minimum = 1 }, height = { type = "integer", minimum = 1 },
  color = { type = "string" }, fill = { type = "boolean" },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img = target_image(s, layer, fnum)
  local pv = pixel_value(s, args.color)
  if pv == nil then error("color required") end
  require_args(args, { "x", "y", "width", "height" })
  local x, y = math.floor(num(args.x, 0)), math.floor(num(args.y, 0))
  local w, h = math.floor(num(args.width, 1)), math.floor(num(args.height, 1))
  if bool(args.fill, false) then
    for yy = y, y + h - 1 do
      for xx = x, x + w - 1 do put(img, xx, yy, pv) end
    end
  else
    for xx = x, x + w - 1 do put(img, xx, y, pv); put(img, xx, y + h - 1, pv) end
    for yy = y, y + h - 1 do put(img, x, yy, pv); put(img, x + w - 1, yy, pv) end
  end
  return ("rect(%s) on '%s' f%d"):format(bool(args.fill, false) and "filled" or "outline", layer.name, fnum)
end)

tool("draw_ellipse", "Draw an ellipse/circle (stroke, or filled with fill=true) inside a rect region.", {
  x = { type = "integer" }, y = { type = "integer" },
  width = { type = "integer", minimum = 1 }, height = { type = "integer", minimum = 1 },
  color = { type = "string" }, fill = { type = "boolean" },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img = target_image(s, layer, fnum)
  local pv = pixel_value(s, args.color)
  if pv == nil then error("color required") end
  require_args(args, { "x", "y", "width", "height" })
  local x, y = math.floor(num(args.x, 0)), math.floor(num(args.y, 0))
  local w, h = math.floor(num(args.width, 1)), math.floor(num(args.height, 1))
  local mask = {}
  draw_ellipse_pixels(x, y, w, h, function(xx, yy)
    if xx >= 0 and yy >= 0 and xx < img.width and yy < img.height then
      mask[yy * img.width + xx] = true
    end
  end)
  if bool(args.fill, false) then
    -- point-in-ellipse test per pixel (scanline-between-outline-pairs misses
    -- the interior between separate outline spans on concave rows)
    local a = w / 2
    local b = h / 2
    local cx, cy = x + a, y + b
    for yy = math.max(0, y), math.min(y + h - 1, img.height - 1) do
      for xx = math.max(0, x), math.min(x + w - 1, img.width - 1) do
        local nx = (xx + 0.5 - cx) / a
        local ny = (yy + 0.5 - cy) / b
        if nx * nx + ny * ny <= 1.0 then
          put(img, xx, yy, pv)
        end
      end
    end
  end
  for k, _ in pairs(mask) do
    put(img, k % img.width, math.floor(k / img.width), pv)
  end
  return ("ellipse(%s) on '%s' f%d"):format(bool(args.fill, false) and "filled" or "outline", layer.name, fnum)
end)

tool("flood_fill", "Bucket fill a connected region starting at x,y with a color.", {
  x = { type = "integer" }, y = { type = "integer" }, color = { type = "string" },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img = target_image(s, layer, fnum)
  local pv = pixel_value(s, args.color)
  if pv == nil then error("color required") end
  local n = flood_fill(img, num(args.x, 0), num(args.y, 0), pv)
  return ("flood fill painted %d px on '%s' f%d"):format(n, layer.name, fnum)
end)

tool("replace_color", "Replace all pixels of one color with another on a layer/frame (scope='all' for whole sprite).", {
  from = { type = "string" }, to = { type = "string" },
  layer = { type = "string" }, frame = { type = "integer" },
  scope = { type = "string", enum = { "frame", "all" } }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local fromPv = pixel_value(s, args.from)
  local toPv = pixel_value(s, args.to)
  if fromPv == nil or toPv == nil then error("from/to colors required") end
  local frames = {}
  if str(args.scope, "frame") == "all" then
    for _, f in ipairs(s.frames) do frames[#frames + 1] = f.frameNumber end
  else
    frames = { fnum }
  end
  local n = 0
  for _, fn2 in ipairs(frames) do
    local img = target_image(s, layer, fn2)
    for y = 0, img.height - 1 do
      for x = 0, img.width - 1 do
        if img:getPixel(x, y) == fromPv then
          img:drawPixel(x, y, toPv)
          n = n + 1
        end
      end
    end
  end
  return ("replaced %d px on '%s'"):format(n, layer.name)
end)

tool("clear_layer", "Clear (erase) the whole cel of a layer/frame, or only a region with x,y,width,height.", {
  layer = { type = "string" }, frame = { type = "integer" },
  x = { type = "integer" }, y = { type = "integer" },
  width = { type = "integer" }, height = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img = target_image(s, layer, fnum)
  local ec = erase_color(s)
  if args.x then
    img:clear(Rectangle(math.floor(num(args.x, 0)), math.floor(num(args.y, 0)),
      math.floor(num(args.width, img.width)), math.floor(num(args.height, img.height))), ec)
    return "cleared region on '" .. layer.name .. "' f" .. fnum
  end
  img:clear(ec)
  return "cleared '" .. layer.name .. "' f" .. fnum
end)

tool("paste_image", "Paste an image file (png/jpg/bmp/gif first frame...) onto a layer at x,y.", {
  file = { type = "string" }, x = { type = "integer" }, y = { type = "integer" },
  opacity = { type = "integer", minimum = 0, maximum = 255 },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local src = Image { fromFile = str(args.file, "") }
  if not src or src.width == 0 then error("cannot load image: " .. tostring(args.file)) end
  local img = target_image(s, layer, fnum)
  img:drawImage(src, math.floor(num(args.x, 0)), math.floor(num(args.y, 0)),
    math.floor(num(args.opacity, 255)))
  return ("pasted %dx%d image on '%s' f%d"):format(src.width, src.height, layer.name, fnum)
end)

local function flip_image(img, ori)
  local out = Image(img.width, img.height, img.colorMode)
  for y = 0, img.height - 1 do
    for x = 0, img.width - 1 do
      local v = img:getPixel(x, y)
      if ori == "vertical" then out:drawPixel(x, img.height - 1 - y, v)
      else out:drawPixel(img.width - 1 - x, y, v) end
    end
  end
  return out
end

tool("flip", "Flip content. what: layer|selection, orientation: horizontal|vertical.", {
  what = { type = "string", enum = { "layer", "selection" } },
  orientation = { type = "string", enum = { "horizontal", "vertical" } },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local what = str(args.what, "layer")
  local ori = str(args.orientation, "horizontal")
  app.activeSprite = s
  if what == "selection" then
    app.command.Flip { target = "mask", orientation = ori, ui = false }
    return "flipped selection " .. ori
  end
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img, cel = target_image(s, layer, fnum)
  cel.image = flip_image(img, ori)
  return "flipped '" .. layer.name .. "' " .. ori
end)

tool("rotate", "Rotate layer content by 90/180/270 degrees (clockwise). what: layer|selection. For selection, uses the built-in Rotate command.", {
  what = { type = "string", enum = { "layer", "selection" } },
  degrees = { type = "integer", enum = { 90, 180, 270 } },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local deg = math.floor(num(args.degrees, 90))
  local what = str(args.what, "layer")
  app.activeSprite = s
  if what == "selection" then
    app.command.Rotate { target = "mask", angle = deg, ui = false }
    return "rotated selection " .. deg .. "deg"
  end
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img, cel = target_image(s, layer, fnum)
  if img.width ~= img.height and (deg == 90 or deg == 270) then
    error("90/270 rotation needs a square cel; use rotate on selection or resize the canvas first")
  end
  local out = Image(img.width, img.height, img.colorMode)
  for y = 0, img.height - 1 do
    for x = 0, img.width - 1 do
      local v = img:getPixel(x, y)
      if deg == 90 then out:drawPixel(img.height - 1 - y, x, v)
      elseif deg == 180 then out:drawPixel(img.width - 1 - x, img.height - 1 - y, v)
      else out:drawPixel(y, img.width - 1 - x, v) end
    end
  end
  cel.image = out
  return "rotated '" .. layer.name .. "' " .. deg .. "deg"
end)

tool("shift", "Shift (move) the layer content by dx,dy pixels. wrap=true for tiling wrap.", {
  dx = { type = "integer" }, dy = { type = "integer" }, wrap = { type = "boolean" },
  layer = { type = "string" }, frame = { type = "integer" }
}, function(args, ctx)
  local s = ctx.sprite()
  local layer = Tools.resolve_layer(s, args.layer)
  if not layer then error("layer not found: " .. tostring(args.layer)) end
  local fnum = resolve_frame(s, args.frame)
  local img = target_image(s, layer, fnum)
  local dx, dy = math.floor(num(args.dx, 0)), math.floor(num(args.dy, 0))
  local src = Image(img)
  img:clear(erase_color(s))
  if bool(args.wrap, false) then
    for yy = 0, src.height - 1 do
      for xx = 0, src.width - 1 do
        put(img, (xx + dx) % src.width, (yy + dy) % src.height, src:getPixel(xx, yy))
      end
    end
  else
    img:drawImage(src, dx, dy)
  end
  return ("shifted '%s' by (%d,%d)"):format(layer.name, dx, dy)
end)

-- ---------- selection -------------------------------------------------------

tool("select", "Set the selection rectangle (x,y,w,h) or select all with all=true.", {
  x = { type = "integer" }, y = { type = "integer" },
  width = { type = "integer", minimum = 1 }, height = { type = "integer", minimum = 1 },
  all = { type = "boolean" }
}, function(args, ctx)
  local s = ctx.sprite()
  app.activeSprite = s
  if bool(args.all, false) then
    s.selection:selectAll()
    return "selected all"
  end
  s.selection:deselect()
  s.selection:select(math.floor(num(args.x, 0)), math.floor(num(args.y, 0)),
    math.floor(num(args.width, 1)), math.floor(num(args.height, 1)))
  return ("selected %d,%d %dx%d"):format(num(args.x, 0), num(args.y, 0), num(args.width, 1), num(args.height, 1))
end)

tool("deselect", "Clear the selection.", {},
function(args, ctx)
  local s = ctx.sprite()
  s.selection:deselect()
  return "deselected"
end)

-- ---------- history ---------------------------------------------------------

tool("undo", "Undo the last change.", {},
function(args, ctx) app.undo(); return "undo ok" end)

tool("redo", "Redo.", {},
function(args, ctx) app.redo(); return "redo ok" end)

-- ---------- files ------------------------------------------------------------

tool("open_file", "Open an image/sprite file as a new document.", { file = { type = "string" } },
function(args, ctx)
  local sp = app.open(str(args.file, ""))
  if not sp then error("cannot open " .. tostring(args.file)) end
  app.activeSprite = sp
  return ("opened %s (%dx%d %s)"):format(sp.filename, sp.width, sp.height, Tools.color_mode_name(sp.colorMode))
end)

tool("save", "Save the current sprite to its associated file (save_as first if never saved).", {},
function(args, ctx)
  local s = ctx.sprite()
  if s.filename == "" then error("sprite has no file yet - use save_as") end
  s:saveAs(s.filename)
  return "saved " .. s.filename
end)

tool("save_as", "Save the sprite to a path (.aseprite/.ase). Becomes the sprite's associated file.", { file = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  s:saveAs(str(args.file, ""))
  return "saved as " .. s.filename
end)

tool("save_copy_as", "Export a copy in any format without changing the sprite's file: .png .jpg .gif .ico .bmp .tga .pcx .webp .aseprite.", { file = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  s:saveCopyAs(str(args.file, ""))
  return "exported " .. str(args.file, "")
end)

tool("export_animation", "Export the whole animation as .gif.", { file = { type = "string" } },
function(args, ctx)
  local s = ctx.sprite()
  local p = str(args.file, "")
  if not p:match("%.gif$") then error("use a .gif path for animation export") end
  s:saveCopyAs(p)
  return "animation exported to " .. p
end)

tool("set_grid", "Set the grid size.", {
  width = { type = "integer", minimum = 1 }, height = { type = "integer", minimum = 1 }
}, function(args, ctx)
  local s = ctx.sprite()
  s.gridBounds = Rectangle(0, 0, math.floor(num(args.width, 1)), math.floor(num(args.height, 1)))
  return ("grid %dx%d"):format(s.gridBounds.width, s.gridBounds.height)
end)

tool("run_command", "Run ANY built-in Aseprite command by id with params (full-coverage escape hatch). Examples: id='HueSaturation' params={hue=30,saturation=10}; id='BrightnessContrast'; id='InvertColor'; id='Outline'; id='ConvolutionMatrix'; id='ColorCurve'; id='Despeckle'; id='ExportSpriteSheet'; id='SetLoopSection'. ui dialogs are disabled automatically.", {
  id = { type = "string" }, params = { type = "object" }
}, function(args, ctx)
  local id = str(args.id, "")
  local params = args.params or {}
  local ok, cmd = pcall(function() return app.command[id] end)
  if not ok or cmd == nil then error("command not found: " .. id) end
  params.ui = false
  app.activeSprite = ctx.sprite()
  cmd(params)
  return "command " .. id .. " executed"
end)

tool("save_version", "Save the current sprite state as a new version snapshot (png + .aseprite + metadata). Call this once per generation so the user can review/rollback.", {
  label = { type = "string" }, evaluation = { type = "string" }
}, function(args, ctx)
  local info = ctx.save_version(str(args.label, ""), str(args.evaluation, ""))
  return info
end)

tool("screenshot", "Capture the current canvas as an image for yourself to look at (returns the saved png path).", {
  max_side = { type = "integer", minimum = 32, maximum = 2048 }
}, function(args, ctx)
  local path, w, h = ctx.screenshot(math.floor(num(args.max_side, 0)))
  return ("screenshot %dx%d at %s"):format(w, h, path)
end)

tool("finish", "Finish the session. Call when the prompt is satisfied (or cannot progress further).", {
  summary = { type = "string" },
  meets_requirements = { type = "boolean" }
}, function(args, ctx)
  ctx.finish_requested = {
    summary = str(args.summary, ""),
    meets_requirements = bool(args.meets_requirements, false)
  }
  return "finish acknowledged"
end)

-- ---------- schema export ----------------------------------------------------

-- params the model must always provide (emitted as a real JSON array)
local REQUIRED_FIELDS = {
  new_sprite = { "width", "height" },
  resize_canvas = { "width", "height" },
  resize_sprite = { "width", "height" },
  crop = { "x", "y", "width", "height" },
  set_color_mode = { "mode" },
  delete_layer = { "layer" },
  rename_layer = { "layer", "name" },
  set_layer_properties = { "layer" },
  reorder_layer = { "layer", "stack_index" },
  delete_frame = { "frame" },
  set_frame_duration = { "frame", "seconds" },
  add_tag = { "from", "to", "name" },
  delete_tag = { "name" },
  set_palette = { "colors" },
  load_palette = { "file" },
  save_palette = { "file" },
  set_fg_color = { "color" },
  set_transparent_index = { "index" },
  draw_pixels = { "pixels" },
  draw_line = { "x1", "y1", "x2", "y2", "color" },
  draw_rect = { "x", "y", "width", "height", "color" },
  draw_ellipse = { "x", "y", "width", "height", "color" },
  flood_fill = { "x", "y", "color" },
  replace_color = { "from", "to" },
  paste_image = { "file" },
  open_file = { "file" },
  save_as = { "file" },
  save_copy_as = { "file" },
  export_animation = { "file" },
  set_grid = { "width", "height" },
  run_command = { "id" },
  finish = { "summary" },
}

function Tools.schema()
  local out = {}
  for _, t in ipairs(Tools.list) do
    local fn = {
      name = t.name,
      description = t.desc,
      parameters = { type = "object", properties = t.params }
    }
    local req = REQUIRED_FIELDS[t.name]
    if req then fn.parameters.required = req end
    out[#out + 1] = { type = "function", ["function"] = fn }
  end
  return out
end

function Tools.get(name)
  for _, t in ipairs(Tools.list) do
    if t.name == name then return t end
  end
  return nil
end

return Tools
