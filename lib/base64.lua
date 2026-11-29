-- base64.lua - standard base64 encode/decode (RFC 4648, with padding)
local b64 = {}

local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

function b64.encode(data)
  local out = {}
  local len = #data
  local i = 1
  while i + 2 <= len do
    local a, b, c = data:byte(i, i + 2)
    local n = a * 65536 + b * 256 + c
    out[#out + 1] = chars:sub(math.floor(n / 262144) % 64 + 1, math.floor(n / 262144) % 64 + 1)
    out[#out + 1] = chars:sub(math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
    out[#out + 1] = chars:sub(math.floor(n / 64) % 64 + 1, math.floor(n / 64) % 64 + 1)
    out[#out + 1] = chars:sub(n % 64 + 1, n % 64 + 1)
    i = i + 3
  end
  local rem = len - i + 1
  if rem == 1 then
    local a = data:byte(i)
    local n = a * 65536
    out[#out + 1] = chars:sub(math.floor(n / 262144) % 64 + 1, math.floor(n / 262144) % 64 + 1)
    out[#out + 1] = chars:sub(math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
    out[#out + 1] = "=="
  elseif rem == 2 then
    local a, b = data:byte(i, i + 1)
    local n = a * 65536 + b * 256
    out[#out + 1] = chars:sub(math.floor(n / 262144) % 64 + 1, math.floor(n / 262144) % 64 + 1)
    out[#out + 1] = chars:sub(math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
    out[#out + 1] = chars:sub(math.floor(n / 64) % 64 + 1, math.floor(n / 64) % 64 + 1)
    out[#out + 1] = "="
  end
  return table.concat(out)
end

local rev = {}
for i = 1, #chars do rev[chars:sub(i, i)] = i - 1 end
rev["-"] = 62
rev["_"] = 63

function b64.decode(text)
  text = text:gsub("[^%w%+/%-%_=]", "")
  local out = {}
  local len = #text
  local i = 1
  while i + 3 <= len do
    local a = rev[text:sub(i, i)] or 0
    local b = rev[text:sub(i + 1, i + 1)] or 0
    local c = rev[text:sub(i + 2, i + 2)] or 0
    local d = rev[text:sub(i + 3, i + 3)] or 0
    local n = a * 262144 + b * 4096 + c * 64 + d
    out[#out + 1] = string.char(math.floor(n / 65536) % 256)
    if text:sub(i + 2, i + 2) ~= "=" then
      out[#out + 1] = string.char(math.floor(n / 256) % 256)
    end
    if text:sub(i + 3, i + 3) ~= "=" then
      out[#out + 1] = string.char(n % 256)
    end
    i = i + 4
  end
  return table.concat(out)
end

return b64
