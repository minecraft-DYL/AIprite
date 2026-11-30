-- util.lua - paths, config, logging, small helpers for AIprite
local json = require("lib.json")

local Util = {}

Util.SEP = package.config:sub(1, 1)

-- locate directories -------------------------------------------------------
-- Inside an extension, _PLUGIN.path is the extension folder. Fallback: debug.getinfo.
function Util.extension_dir()
  if type(_PLUGIN) == "table" and type(_PLUGIN.path) == "string" and #_PLUGIN.path > 0 then
    return _PLUGIN.path
  end
  -- util.lua itself lives in <ext>/lib, so its own chunk path + ".." is the
  -- extension root. (debug.getinfo(2) via pcall returns THIS file, not the
  -- caller - pcall adds a stack level - which used to resolve to lib\.)
  local ok, info = pcall(debug.getinfo, 2, "S")
  if ok and info and type(info.source) == "string" and info.source:sub(1, 1) == "@" then
    local lib_dir = info.source:sub(2):match("^(.*)[\\/][^\\/]+$")
    if lib_dir then
      local root = lib_dir:match("^(.*)[\\/][^\\/]+$")
      if root then return root end
    end
  end
  return "."
end

-- %APPDATA%\Aseprite\AIprite : shared config + bridge data (driver reads/writes too)
function Util.data_dir()
  local appdata = os.getenv("APPDATA") or (app.fs.userConfigPath or "")
  return appdata .. Util.SEP .. "Aseprite" .. Util.SEP .. "AIprite"
end

function Util.bridge_dir()
  return Util.data_dir() .. Util.SEP .. "bridge"
end

function Util.ensure_dir(path)
  local fs = app.fs
  if fs.isDirectory(path) then return true end
  return fs.makeAllDirectories(path)
end

-- config -------------------------------------------------------------------
local DEFAULT_CONFIG = {
  base_url = "https://integrate.api.nvidia.com/v1",
  model = "z-ai/glm-5.3-flash",
  vision_model = "",            -- empty = same as model
  api_key = "",                 -- inline key (optional; key_file preferred)
  key_file = "D:\\key.jsonl",   -- file containing NVIDIA_API_KEY
  key_field = "NVIDIA_API_KEY",
  temperature = 0.8,
  max_tokens = 8192,
  reasoning_effort = "low",
  max_iterations = 40,
  screenshot_max_side = 512,
  vision = true,
  ws_port = 18777,
  language = "zh"
}

function Util.config_path()
  return Util.data_dir() .. Util.SEP .. "config.json"
end

function Util.load_config()
  local cfg = {}
  for k, v in pairs(DEFAULT_CONFIG) do cfg[k] = v end
  local f = io.open(Util.config_path(), "rb")
  if f then
    local data = f:read("*a")
    f:close()
    data = data:gsub("^\239\187\191", "") -- strip UTF-8 BOM if present
    local decoded = json.decode(data)
    if type(decoded) == "table" then
      for k, v in pairs(decoded) do cfg[k] = v end
    end
  end
  return cfg
end

function Util.save_config(cfg)
  Util.ensure_dir(Util.data_dir())
  local f = io.open(Util.config_path(), "wb")
  if not f then return false, "cannot write " .. Util.config_path() end
  f:write(json.encode(cfg))
  f:close()
  return true
end

-- logging ------------------------------------------------------------------
local log_path = nil
function Util.log_file()
  if not log_path then
    log_path = Util.data_dir() .. Util.SEP .. "plugin.log"
    Util.ensure_dir(Util.data_dir())
  end
  return log_path
end

function Util.log(msg)
  local f = io.open(Util.log_file(), "a")
  if f then
    f:write(os.date("%Y-%m-%d %H:%M:%S ") .. tostring(msg) .. "\n")
    f:close()
  end
end

-- misc ---------------------------------------------------------------------
function Util.hex_to_rgba(hex)
  if type(hex) ~= "string" then return nil end
  hex = hex:gsub("[#%s]", "")
  if #hex == 3 then
    hex = hex:sub(1, 1):rep(2) .. hex:sub(2, 2):rep(2) .. hex:sub(3, 3):rep(2)
  end
  if #hex == 6 then hex = hex .. "ff" end
  if #hex ~= 8 then return nil end
  local r = tonumber(hex:sub(1, 2), 16)
  local g = tonumber(hex:sub(3, 4), 16)
  local b = tonumber(hex:sub(5, 6), 16)
  local a = tonumber(hex:sub(7, 8), 16)
  if not (r and g and b and a) then return nil end
  return r, g, b, a
end

function Util.color_from(v)
  -- accepts "#rrggbb(aa)" strings, or {r=,g=,b=,a=} tables
  if type(v) == "string" then
    local r, g, b, a = Util.hex_to_rgba(v)
    if r then return Color { r = r, g = g, b = b, a = a } end
    return nil
  elseif type(v) == "table" then
    return Color { r = v.r or v.red or 0, g = v.g or v.green or 0, b = v.b or v.blue or 0, a = v.a or v.alpha or 255 }
  elseif type(v) == "number" then
    return Color { index = v }
  end
  return nil
end

function Util.rgba_to_hex(c)
  return string.format("#%02x%02x%02x%02x", c.red, c.green, c.blue, c.alpha)
end

-- replace invalid UTF-8 bytes with '?' (byte-cut CJK used to crash the
-- widget font layout with a native error)
function Util.utf8_safe(s)
  s = tostring(s or "")
  if not utf8 then return s end
  local out = {}
  local i, n = 1, #s
  while i <= n do
    local ok, cp = pcall(utf8.codepoint, s, i)
    local len = nil
    if ok and cp then
      local okc, ch = pcall(utf8.char, cp)
      if okc and ch then
        len = #ch
        out[#out + 1] = s:sub(i, i + len - 1)
      end
    end
    if not len then
      out[#out + 1] = "?"
      i = i + 1
    else
      i = i + len
    end
  end
  return table.concat(out)
end

function Util.truncate(s, n)
  s = Util.utf8_safe(s)
  -- cut on character boundaries, never mid-CJK
  local ok, len = pcall(utf8.len, s)
  if ok and len and len > n and utf8.offset then
    local cut = utf8.offset(s, n + 1)
    if cut then return s:sub(1, cut - 1) .. "…(截断)" end
  end
  if #s > n * 4 + 16 then return s:sub(1, n * 4) .. "..." end
  return s
end

return Util
