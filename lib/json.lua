-- json.lua - compact JSON encoder/decoder for Aseprite Lua (5.4)
-- Local copy for AIprite. Encoder: Lua tables -> JSON. Decoder: JSON -> Lua.
local json = {}

local function isarray(t)
  local n = 0
  for k, _ in pairs(t) do
    if type(k) ~= "number" then return false end
    n = n + 1
  end
  if n == 0 then return false end
  for i = 1, n do
    if t[i] == nil then return false end
  end
  return true
end

local esc = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
  ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function encode_val(v, buf)
  local tv = type(v)
  if v == nil then
    buf[#buf + 1] = "null"
  elseif tv == "boolean" then
    buf[#buf + 1] = tostring(v)
  elseif tv == "number" then
    if v ~= v or v == math.huge or v == -math.huge then
      buf[#buf + 1] = "null"
    elseif math.type(v) == "integer" then
      buf[#buf + 1] = string.format("%d", v)
    else
      buf[#buf + 1] = string.format("%.17g", v)
    end
  elseif tv == "string" then
    buf[#buf + 1] = '"'
    buf[#buf + 1] = v:gsub('[%z\1-\31\\"]', function(c)
      return esc[c] or string.format("\\u%04x", string.byte(c))
    end)
    buf[#buf + 1] = '"'
  elseif tv == "table" then
    local mt = getmetatable(v)
    if mt and mt.__isjsonnull then
      buf[#buf + 1] = "null"
    elseif isarray(v) then
      buf[#buf + 1] = "["
      for i, item in ipairs(v) do
        if i > 1 then buf[#buf + 1] = "," end
        encode_val(item, buf)
      end
      buf[#buf + 1] = "]"
    else
      buf[#buf + 1] = "{"
      local first = true
      for k, item in pairs(v) do
        if type(k) == "string" then
          if not first then buf[#buf + 1] = "," end
          first = false
          encode_val(tostring(k), buf)
          buf[#buf + 1] = ":"
          encode_val(item, buf)
        end
      end
      buf[#buf + 1] = "}"
    end
  else
    buf[#buf + 1] = "null"
  end
end

function json.encode(v)
  local buf = {}
  encode_val(v, buf)
  return table.concat(buf)
end

-- decoder ------------------------------------------------------------------
local decode_impl

local function skip_ws(s, i)
  while i <= #s do
    local c = s:byte(i)
    if c == 32 or c == 9 or c == 10 or c == 13 then i = i + 1 else break end
  end
  return i
end

local function parse_string(s, i)
  -- assumes s:byte(i) == 34
  i = i + 1
  local out = {}
  while i <= #s do
    local c = s:byte(i)
    if c == 34 then
      return table.concat(out), i + 1
    elseif c == 92 then -- backslash
      local n = s:byte(i + 1)
      i = i + 2
      if n == 117 then -- \uXXXX
        local hex = s:sub(i, i + 3)
        local code = tonumber(hex, 16) or 0
        i = i + 4
        if code >= 0xD800 and code <= 0xDBFF and s:byte(i, i + 1) == 92 and s:byte(i + 2, i + 2) == 117 then
          local lo = tonumber(s:sub(i + 3, i + 6), 16) or 0
          if lo >= 0xDC00 and lo <= 0xDFFF then
            code = 0x10000 + (code - 0xD800) * 0x400 + (lo - 0xDC00)
            i = i + 6
          end
        end
        out[#out + 1] = utf8 and utf8.char(code) or string.char(code % 256)
      else
        local map = { [34] = '"', [92] = '\\', [47] = '/', [98] = '\b', [102] = '\f', [110] = '\n', [114] = '\r', [116] = '\t' }
        out[#out + 1] = map[n] or "?"
      end
    else
      local start = i
      while i <= #s and s:byte(i) ~= 34 and s:byte(i) ~= 92 do i = i + 1 end
      out[#out + 1] = s:sub(start, i - 1)
    end
  end
  error("unterminated string")
end

local function parse_number(s, i)
  local j = i
  if s:byte(j) == 45 then j = j + 1 end
  while j <= #s do
    local c = s:byte(j)
    if (c >= 48 and c <= 57) or c == 46 or c == 101 or c == 69 or c == 43 or c == 45 then j = j + 1 else break end
  end
  local num = tonumber(s:sub(i, j - 1))
  if num == nil then error("bad number at " .. i) end
  return num, j
end

local parse_value

local function parse_object(s, i)
  local obj = {}
  i = skip_ws(s, i + 1)
  if s:byte(i) == 125 then return obj, i + 1 end
  while true do
    i = skip_ws(s, i)
    if s:byte(i) ~= 34 then error("expected string key at " .. i) end
    local key
    key, i = parse_string(s, i)
    i = skip_ws(s, i)
    if s:byte(i) ~= 58 then error("expected ':' at " .. i) end
    local val
    val, i = parse_value(s, i + 1)
    obj[key] = val
    i = skip_ws(s, i)
    local c = s:byte(i)
    if c == 44 then i = i + 1
    elseif c == 125 then return obj, i + 1
    else error("expected ',' or '}' at " .. i) end
  end
end

local function parse_array(s, i)
  local arr = {}
  i = skip_ws(s, i + 1)
  if s:byte(i) == 93 then return arr, i + 1 end
  while true do
    local val
    val, i = parse_value(s, i)
    arr[#arr + 1] = val
    i = skip_ws(s, i)
    local c = s:byte(i)
    if c == 44 then i = i + 1
    elseif c == 93 then return arr, i + 1
    else error("expected ',' or ']' at " .. i) end
  end
end

parse_value = function(s, i)
  i = skip_ws(s, i)
  if i > #s then error("unexpected end") end
  local c = s:byte(i)
  if c == 123 then return parse_object(s, i)        -- {
  elseif c == 91 then return parse_array(s, i)      -- [
  elseif c == 34 then return parse_string(s, i)
  elseif c == 116 then return true, i + 4           -- true
  elseif c == 102 then return false, i + 5          -- false
  elseif c == 110 then return nil, i + 4            -- null
  else return parse_number(s, i) end
end

function decode_impl(s)
  local v, i = parse_value(s, 1)
  i = skip_ws(s, i)
  if i <= #s then error("trailing garbage at " .. i) end
  return v
end

function json.decode(s)
  if type(s) ~= "string" or #s == 0 then return nil, "empty input" end
  local ok, res = pcall(decode_impl, s)
  if not ok then return nil, res end
  return res, nil
end

json.null = setmetatable({}, { __isjsonnull = true })

return json
