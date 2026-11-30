local ModuleHandler = require("./ModuleHandler")

local Config = ModuleHandler:AddModule("Config")
local string_gmatch = string.gmatch
local table_insert = table.insert
local table_sort = table.sort

local Fs = require("@lune/fs")
local Serde = require("@lune/serde")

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

local SecurityPresets = {
	Fast = {
		VmSecurity = { DispatcherBuckets = 1, TimingCanaries = false, InjectFakeInstructions = false, EncryptBytecode = false, FakeInstructionCount = 0, OpcodeAliasCount = 0, MicroOpcodeStream = false, StringCompression = false, ScaleTemplate = 0, CallJumpRounds = 0 },
	},
	Balanced = {
		VmSecurity = { DispatcherBuckets = 4, TimingCanaries = true, InjectFakeInstructions = true, EncryptBytecode = true, FakeInstructionCount = 5, OpcodeAliasCount = 2, MicroOpcodeStream = true, StringCompression = false, ScaleTemplate = 2, CallJumpRounds = 2 },
	},
	Maximum = {
		VmSecurity = { DispatcherBuckets = 8, TimingCanaries = true, InjectFakeInstructions = true, EncryptBytecode = true, FakeInstructionCount = 20, OpcodeAliasCount = 4, MicroOpcodeStream = true, StringCompression = true, ScaleTemplate = 2, CallJumpRounds = 4 },
	},
}

-- VM modes pick the VM implementation and the hardening features it is willing to
-- pay for. They are user facing data: `VmModes.Available` defines them,
-- `Steps.Vmify.Mode` names the one to use, and `VmModes.Default` catches an
-- unknown or missing name so a bad value can never fail the run. Callers that
-- need to reject a bad name (the API) ask `IsVmMode` first.
--
-- A mode names a `Profile`, which is the module set under
-- `Modules/VmCompiler/Profiles`, and may carry `Overrides` for the hardening
-- numbers that profile reads. A mode never decides which steps run: the user's
-- `Steps` toggles are theirs, whatever VM is picked.

local function CopyTable(Source: table): table
	local Copy = {}
	for Key, Value in next, Source do
		Copy[Key] = type(Value) == "table" and CopyTable(Value) or Value
	end
	return Copy
end

function Config:GetVmModes(): {[string]: any}
	return Configs.VmModes.Available
end

function Config:GetVmModeNames(): {string}
	local Names = {}
	for Name in next, Config:GetVmModes() do
		table_insert(Names, Name)
	end
	table_sort(Names)
	return Names
end

function Config:IsVmMode(Name: string?): boolean
	return Name ~= nil and Config:GetVmModes()[Name] ~= nil
end

function Config:GetVmModeName(Name: string?): string
	if Config:IsVmMode(Name) then
		return Name
	end
	return Configs.VmModes.Default
end

function Config:GetVmMode(Name: string?): {[string]: any}
	return Config:GetVmModes()[Config:GetVmModeName(Name)]
end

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
	UserConfig.Security = UserConfig.Security or {}
	local SecurityLevel = UserConfig.Security.Level
	local SecurityPreset = SecurityPresets[SecurityLevel] or SecurityPresets.Balanced
	UserConfig.Security.Level = SecurityPresets[SecurityLevel] and SecurityLevel or "Balanced"

	UserConfig.Steps = UserConfig.Steps or {}
	UserConfig.Steps.Vmify = UserConfig.Steps.Vmify or {}
	UserConfig.Compiler = UserConfig.Compiler or {}
	-- A mode that trades security for speed cannot honour the hardening the
	-- security level selected, so its overrides win over the preset. The name is
	-- normalised first, so the config that reports back is the config that ran.
	UserConfig.Steps.Vmify.Mode = Config:GetVmModeName(UserConfig.Steps.Vmify.Mode)
	local VmMode = Config:GetVmMode(UserConfig.Steps.Vmify.Mode)
	UserConfig.Compiler.Profile = VmMode.Profile

	-- The preset plus the mode's overrides, resolved once per run so every
	-- consumer reads the same table. It lives under Security because it is the
	-- security level's value plus this run's mode: DeveloperSettings holds the
	-- values the build ships with and is never written to.
	local VmSecurity = CopyTable(SecurityPreset.VmSecurity)
	for Key, Value in next, VmMode.Overrides or {} do
		VmSecurity[Key] = Value
	end
	UserConfig.Security.VmSecurity = VmSecurity
end

return Config
