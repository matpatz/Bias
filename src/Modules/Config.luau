local ModuleHandler = require("./ModuleHandler")

local Config = ModuleHandler:AddModule("Config")
local string_gmatch = string.gmatch

local Fs, Serde = require("@lune/fs"), require("@lune/serde")

local function DecodeJson(Content: string): any
	if Content:sub(1, 3) == "\239\187\191" then
		Content = Content:sub(4)
	end
	return Serde.decode("json", Content)
end

-- The config is embedded into bundled / standalone builds so the obfuscator is
-- self-contained at runtime. When run from the repo (dev), prefer the live
-- Config.json so edits are picked up without regenerating the embedded copy.
local ConfigJsonPath = "./src/Data/Config.json"
local Configs = DecodeJson(require("../Data/EmbeddedConfig"))
if Fs.isFile(ConfigJsonPath) then
	Configs = DecodeJson(Fs.readFile(ConfigJsonPath))
end

-- Per-user configs are bot-only (UserConfigs.json is gitignored and not shipped).
local UserConfigs = {}

function Config:Get(Key: string): any
    local Current = Configs
    for Part in string_gmatch(Key, "[^/]+") do
        if type(Current) ~= "table" then
            return nil
        end
        Current = Current[Part]
    end
    return Current
end

function Config:GetConfig(Id: string | number): {[string]: any}
	Id = tostring(Id)
	if Id == "Default" then
		return Configs
	end
	local UserConfig = UserConfigs[Id]
	if UserConfig == nil then
		return Configs
	end
	local Merged = {}
	for Key, Value in next, Configs do
		Merged[Key] = Value
	end
	for Key, Value in next, UserConfig do
		Merged[Key] = Value
	end
    return Merged
end

function Config:FixConfig(UserConfig: table)
    if UserConfig.Debug and UserConfig.Debug.LuneCompatibility then
        if UserConfig.Steps and UserConfig.Steps.AntiTamper then
            UserConfig.Steps.AntiTamper.Enabled = false
        end
    end
end

return Config
