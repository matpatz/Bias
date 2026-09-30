-- VM mode tests: Bastion is the hardening-first default, Fox trades hardening
-- for the performance runtime. Both must run the same programs identically.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Fs = require("@lune/fs")
local Helpers = require("./helpers")
local Config = require("../src/Modules/Config")
local VmCompiler = require("../src/Modules/VmCompiler/Main")

local UserConfig = Config:GetConfig("Default")

-- Same set the obfuscation suite drives through the VM. ComplexFeatures is
-- deliberately absent: it exercises Luau-only functionality the VM does not
-- express (it is covered natively by obfuscation.luau via Security.Level = "Fast").
local Cases = {
	"HelloWorld",
	"Calculate",
	"SharedUpvalues",
	"Recursion",
	"StringReverse",
	"Tables",
	"ControlFlow",
	"ElseifChain",
	"DoBlockTest",
	"LoopsAndAssign",
	"Macros",
	"CompoundAssign",
	"ClosuresAsFunctions",
	"HookedConcat",
	"SuperCalls",
	"ArithmeticOps",
	"UnaryAndLength",
	"TableMutation",
	"VarargAndReturns",
	"NumericLoops",
	"MethodCall",
	"ClosureFactory",
}

-- Runs a thunk with Steps.Vmify.Mode set to Name, so the shared config is left
-- on the default mode no matter how the thunk exits.
local function with_vm_mode(Name: string, Thunk: () -> ...any): ...any
	local PreviousMode = UserConfig.Steps.Vmify.Mode
	UserConfig.Steps.Vmify.Mode = Name
	local Results = table.pack(pcall(Thunk))
	UserConfig.Steps.Vmify.Mode = PreviousMode
	Config:FixConfig(UserConfig)
	if not Results[1] then
		error(Results[2], 0)
	end
	return table.unpack(Results, 2, Results.n)
end

local function compile_pretty(Source: string, Options: table?): string
	return Helpers.Silently(function()
		return VmCompiler.Compile(Source, Options)
	end)
end

return function()
	test.suite("vm modes", function()
		test.case("resolves known modes and falls back to Bastion", function()
			local Bastion = Config:GetVmMode("Bastion")
			check.is_true(Bastion.PerformanceMode == false)
			check.equal(0, #Bastion.Overrides)
			local Fox = Config:GetVmMode("Fox")
			check.is_true(Fox.PerformanceMode == true)
			check.equal(0, Fox.Overrides.FakeInstructionCount)
		end)

		test.case("lists the available modes", function()
			local Names = Config:GetVmModeNames()
			check.equal(2, #Names)
			check.equal("Bastion", Names[1])
			check.equal("Fox", Names[2])
		end)

		test.case("falls back to the default mode for an unknown name", function()
			check.is_true(Config:IsVmMode("Bastion"))
			check.is_true(not Config:IsVmMode("NotAMode"))
			check.is_true(not Config:IsVmMode(nil))
			check.equal("Fox", Config:GetVmModeName("Fox"))
			check.equal("Bastion", Config:GetVmModeName("NotAMode"))
			check.is_true(Config:GetVmMode("NotAMode").PerformanceMode == false)
		end)

		test.case("normalises an unknown mode in the config", function()
			local PreviousMode = UserConfig.Steps.Vmify.Mode
			UserConfig.Steps.Vmify.Mode = "NotAMode"
			Config:FixConfig(UserConfig)
			check.equal("Bastion", UserConfig.Steps.Vmify.Mode)
			UserConfig.Steps.Vmify.Mode = PreviousMode
			Config:FixConfig(UserConfig)
			check.equal(PreviousMode, UserConfig.Steps.Vmify.Mode)
		end)

		test.case("Fox turns the hardening features it cannot pay for off", function()
			local FoxSecurity = with_vm_mode("Fox", function()
				Config:FixConfig(UserConfig)
				check.is_true(UserConfig.Compiler.PerformanceMode == true)
				return UserConfig.Security.VmSecurity
			end)
			check.is_true(FoxSecurity.EncryptBytecode == false)
			check.is_true(FoxSecurity.InjectFakeInstructions == false)
			check.equal(0, FoxSecurity.FakeInstructionCount)
			check.equal(0, FoxSecurity.OpcodeAliasCount)
			check.is_true(FoxSecurity.MicroOpcodeStream == false)
			check.equal(0, FoxSecurity.CallJumpRounds)
			check.equal(1, FoxSecurity.DispatcherBuckets)
		end)

		test.case("Bastion keeps the security level's hardening switches", function()
			Config:FixConfig(UserConfig)
			check.is_true(UserConfig.Security.VmSecurity.EncryptBytecode == true)
			check.is_true(UserConfig.Security.VmSecurity.InjectFakeInstructions == true)
			check.is_true(UserConfig.Security.VmSecurity.MicroOpcodeStream == true)
			check.is_true(UserConfig.Compiler.PerformanceMode == false)
		end)

		test.case("performance runtime drops grouped dispatch", function()
			local Default = compile_pretty("print(1)")
			check.not_nil(Default:find("OpcodeBuckets", 1, true))
			check.equal(nil, Default:find("Instruction[5] = OpcodeHandlers[Instruction[1]]", 1, true))
			local Performance = compile_pretty("print(1)", { PerformanceMode = true })
			check.equal(nil, Performance:find("OpcodeBuckets", 1, true))
			check.not_nil(Performance:find("Instruction[5] = OpcodeHandlers[Instruction[1]]", 1, true))
		end)

		test.case("each mode emits its own decoder", function()
			local Default = compile_pretty('print("Constant", 3)')
			check.not_nil(Default:find("local function DeriveOperandOrder", 1, true))
			check.not_nil(Default:find("local ProxyMeta = {}", 1, true))
			local Performance = compile_pretty('print("Constant", 3)', { PerformanceMode = true })
			check.equal(nil, Performance:find("DeriveOperandOrder", 1, true))
			check.equal(nil, Performance:find("ProxyMeta", 1, true))
			check.not_nil(Performance:find('string.gmatch(Encoded, "([^,]+)")', 1, true))
		end)

		test.case("performance runtime writes an unshuffled instruction stream", function()
			local Source = "local Value = 2 + 3\nprint(Value)"
			local Performance = Helpers.Silently(function()
				return VmCompiler.Compile(Source, { PerformanceMode = true })
			end)
			check.equal("5", Helpers.RunSource(Performance)[1])
			check.equal("5", Helpers.RunSource(compile_pretty(Source))[1])
		end)
	end)

	test.suite("Fox preserves program behavior", function()
		for _, Name in ipairs(Cases) do
			test.case(Name, function()
				local Source = Fs.readFile("Tests/cases/" .. Name .. ".luau")
				local Expected = Fs.readFile("Tests/expected/" .. Name .. ".txt"):gsub("\r\n", "\n"):gsub("\n$", "")
				local Got = with_vm_mode("Fox", function()
					return table.concat(Helpers.ObfuscateAndRun(Source), "\n")
				end)
				check.equal(Expected, Got)
			end)
		end
	end)
end
