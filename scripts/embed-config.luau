-- Regenerates src/Data/EmbeddedConfig.luau from src/Data/Config.json so that
-- bundled / standalone builds are fully self-contained (no Config.json needed
-- at runtime). Run via: lune run scripts/embed-config.luau
local Fs = require("@lune/fs")

local ConfigPath = "src/Data/Config.json"
local OutputPath = "src/Data/EmbeddedConfig.luau"

local ConfigJson = Fs.readFile(ConfigPath)
if not ConfigJson then
	error("Could not read " .. ConfigPath)
end

-- Strip any UTF-8 BOM so the embedded source is clean.
if ConfigJson:sub(1, 3) == "\239\187\191" then
	ConfigJson = ConfigJson:sub(4)
end

-- Pick a long-bracket delimiter that does not appear inside the JSON content,
-- so the embedded string is never truncated by its own terminator.
local Delimiter = "="
local Open = "[" .. Delimiter .. "["
local Close = "]" .. Delimiter .. "]"
while string.find(ConfigJson, Close, 1, true) do
	Delimiter = Delimiter .. "="
	Open = "[" .. Delimiter .. "["
	Close = "]" .. Delimiter .. "]"
end

local Header =
	"-- Generated from Config.json for standalone / bundled builds. Do not edit by hand; regenerate via scripts/embed-config.luau or keep in sync."

local Content = Header .. "\nreturn " .. Open .. "\n" .. ConfigJson .. "\n" .. Close

Fs.writeFile(OutputPath, Content)
print("Wrote " .. OutputPath .. " (" .. #ConfigJson .. " bytes of config)")
