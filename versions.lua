-- versions.lua - AIprite version snapshots: vNN.aseprite + vNN.png + vNN.meta.json
local json = require("lib.json")
local Util = require("lib.util")

local Versions = {}

function Versions.dir_for(sprite)
  local fn = sprite and sprite.filename or ""
  if fn ~= "" and app.fs.isFile(fn) then
    local dir = app.fs.filePath(sprite.filename)
    local title = app.fs.fileTitle(sprite.filename)
    if dir and dir ~= "" and title and title ~= "" then
      return dir .. Util.SEP .. title .. ".ai-versions"
    end
  end
  local title = "unsaved"
  if fn ~= "" and app.fs.fileTitle(fn) ~= "" then title = app.fs.fileTitle(fn) end
  return Util.data_dir() .. Util.SEP .. "versions" .. Util.SEP .. title .. "-" .. os.date("%Y%m%d")
end

function Versions.ensure_dir(sprite)
  local dir = Versions.dir_for(sprite)
  Util.ensure_dir(dir)
  return dir
end

function Versions.next_number(dir)
  local max = 0
  local files = app.fs.listFiles(dir)
  for _, f in ipairs(files) do
    local n = tonumber(f:match("^v(%d+)%.aseprite$"))
    if n and n > max then max = n end
  end
  return max + 1
end

-- save a snapshot; returns human-readable summary
function Versions.save(sprite, label, evaluation, screenshot_path)
  local dir = Versions.ensure_dir(sprite)
  local n = Versions.next_number(dir)
  local base = dir .. Util.SEP .. string.format("v%02d", n)
  -- refresh so pending render updates don't turn the export into a no-op
  app.refresh()
  sprite:saveCopyAs(base .. ".aseprite")
  if not app.fs.isFile(base .. ".aseprite") then
    app.refresh()
    sprite:saveCopyAs(base .. ".aseprite")
  end
  local png = base .. ".png"
  sprite:saveCopyAs(png)
  if not app.fs.isFile(png) then
    app.refresh()
    sprite:saveCopyAs(png)
  end
  local meta = {
    n = n,
    label = label or "",
    evaluation = evaluation or "",
    time = os.date("%Y-%m-%d %H:%M:%S"),
    size = sprite.width .. "x" .. sprite.height,
    color_mode = (function()
      if sprite.colorMode == ColorMode.RGB then return "rgb" end
      if sprite.colorMode == ColorMode.GRAYSCALE then return "grayscale" end
      return "indexed"
    end)(),
    frames = #sprite.frames,
    layers = #sprite.layers,
    prompt_size = (screenshot_path and "with-screenshot" or "none")
  }
  local f = io.open(base .. ".meta.json", "wb")
  if f then
    f:write(json.encode(meta))
    f:close()
  end
  return string.format("saved version v%02d -> %s", n, base), n, base
end

function Versions.list(sprite)
  local dir = Versions.dir_for(sprite)
  local out = {}
  local files = app.fs.listFiles(dir)
  for _, f in ipairs(files) do
    local n = tonumber(f:match("^v(%d+)%.meta%.json$"))
    if n then
      local fp = io.open(dir .. Util.SEP .. f, "rb")
      if fp then
        local data = fp:read("*a")
        fp:close()
        local meta = json.decode(data)
        if type(meta) == "table" then
          meta.dir = dir
          out[#out + 1] = meta
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.n < b.n end)
  return out, dir
end

function Versions.open(sprite, n)
  local dir = Versions.dir_for(sprite)
  local path = dir .. Util.SEP .. string.format("v%02d", n) .. ".aseprite"
  if not app.fs.isFile(path) then return nil, "version file not found: " .. path end
  local sp = app.open(path)
  if sp then app.activeSprite = sp end
  return sp
end

function Versions.delete(sprite, n)
  local dir = Versions.dir_for(sprite)
  local base = dir .. Util.SEP .. string.format("v%02d", n)
  local removed = 0
  for _, ext in ipairs({ ".aseprite", ".png", ".meta.json" }) do
    local p = base .. ext
    if app.fs.isFile(p) then
      os.remove(p)
      removed = removed + 1
    end
  end
  return removed
end

function Versions.latest_png(sprite)
  local list = Versions.list(sprite)
  local last = list[#list]
  if not last then return nil end
  return last.dir .. Util.SEP .. string.format("v%02d", last.n) .. ".png", last.n
end

return Versions
