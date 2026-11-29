-- export_schema.lua - run with: aseprite -b --script export_schema.lua
-- Generates tools_schema.json (shared by the Python driver) from src/tools.lua
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[\\/]") or "."
package.path = here .. "/?.lua;" .. here .. "/lib/?.lua;" .. package.path
local json = require("lib.json")
local Tools = require("tools")

local schema = Tools.schema()
local out = io.open(here .. "/tools_schema.json", "wb")
if not out then error("cannot write tools_schema.json") end
out:write(json.encode(schema))
out:close()
print("tools_schema.json written: " .. #schema .. " tools")
