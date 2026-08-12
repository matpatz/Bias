local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local VmCompiler = ModuleHandler:GetModule("VmCompiler")
local EncryptStrings = require("./EncryptStrings")
local AntiTamperChecks = require("./AntiTamperChecks")

local AntiTamper = StepHandler:AddStep("AntiTamper")

local function EncodeString(StringValue: string): string
	local Encoded, Length = EncryptStrings.Encode85(StringValue)
	return 'Decode85("' .. Encoded .. '",' .. Length .. ')'
end

function AntiTamper:apply(ast: table, Pipeline: table): table
	local Config = Pipeline.Config
	local AntiTamperConfig = Config.Steps.AntiTamper
	local CompatibleFunctions = AntiTamperConfig.CompatibleFunctions
	local InjectionMethod = AntiTamperConfig.InjectionMethod or "Plaintext"
	local UseVm = InjectionMethod == "Vm"
	local Checks = {}

	local function WrapString(StringValue: string): string
		if UseVm then
			return "[=[" .. StringValue .. "]=]"
		end
		return EncodeString(StringValue)
	end

	local function AddCheck(BuildSource: () -> string): ()
		local CorruptKey = math.random(1, 2147483647)
		local Source = BuildSource()
		local FailureCode = "DecryptionKey = bit32.bxor(DecryptionKey," .. CorruptKey .. ")"
		Checks[#Checks + 1] = Source:gsub("%%%%FAILURE%%%%", FailureCode)
	end

	AntiTamperChecks.Build({
		WrapString = WrapString,
		AddCheck = AddCheck,
	}, CompatibleFunctions, Config.DeveloperSettings.ExpectedFunctionHashes.Empty, Config.Debug.LuneCompatibility)

	local AllChecks = table.concat(Checks, "\n")
	if UseVm then
		local Vmify = require("./Vmify")
		Vmify:inject(AllChecks)
	else
		VmCompiler.ExtraEnvChecks[#VmCompiler.ExtraEnvChecks + 1] = AllChecks
	end

	return ast
end

return AntiTamper
