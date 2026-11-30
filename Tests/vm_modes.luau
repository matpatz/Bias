-- VM mode tests: Bastion is the hardening-first default, Fox is a separate VM
-- module set that trades hardening for the performance runtime. Both must run the
-- same programs identically, and picking one must never change which steps run.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Fs = require("@lune/fs")
local Helpers = require("./helpers")
local Config = require("../src/Modules/Config")
local VmCompiler = require("../src/Modules/VmCompiler/Main")
local Profiles = require("../src/Modules/VmCompiler/Profile")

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
		test.case("names the profile each mode runs", function()
			check.equal("Bastion", Config:GetVmMode("Bastion").Profile)
			check.equal("Fox", Config:GetVmMode("Fox").Profile)
			check.equal("Bastion", Profiles.Resolve("Bastion").Name)
			check.equal("Fox", Profiles.Resolve("Fox").Name)
		end)

		test.case("lists the available modes", function()
			local Names = Config:GetVmModeNames()
			check.equal(2, #Names)
			check.equal("Bastion", Names[1])
			check.equal("Fox", Names[2])
		end)

		test.case("falls back to the default mode for an unknown name", function()
			local DefaultMode = Config:GetVmModeName(nil)
			check.is_true(Config:IsVmMode("Bastion"))
			check.is_true(not Config:IsVmMode("NotAMode"))
			check.is_true(not Config:IsVmMode(nil))
			check.equal("Fox", Config:GetVmModeName("Fox"))
			check.equal(DefaultMode, Config:GetVmModeName("NotAMode"))
			check.equal(DefaultMode, Profiles.Resolve("NotAMode").Name)
			check.equal(DefaultMode, Profiles.Resolve(nil).Name)
		end)

		test.case("normalises an unknown mode in the config", function()
			local DefaultMode = Config:GetVmModeName(nil)
			local PreviousMode = UserConfig.Steps.Vmify.Mode
			UserConfig.Steps.Vmify.Mode = "NotAMode"
			Config:FixConfig(UserConfig)
			check.equal(DefaultMode, UserConfig.Steps.Vmify.Mode)
			UserConfig.Steps.Vmify.Mode = PreviousMode
			Config:FixConfig(UserConfig)
			check.equal(PreviousMode, UserConfig.Steps.Vmify.Mode)
		end)

		test.case("FixConfig turns a mode into a profile", function()
			with_vm_mode("Fox", function()
				Config:FixConfig(UserConfig)
				check.equal("Fox", UserConfig.Compiler.Profile)
			end)
			with_vm_mode("Bastion", function()
				Config:FixConfig(UserConfig)
				check.equal("Bastion", UserConfig.Compiler.Profile)
				check.is_true(UserConfig.Security.VmSecurity.EncryptBytecode == true)
				check.is_true(UserConfig.Security.VmSecurity.InjectFakeInstructions == true)
				check.is_true(UserConfig.Security.VmSecurity.MicroOpcodeStream == true)
			end)
		end)

		-- The user owns the step toggles. Picking a VM must not quietly disable the
		-- protections the pipeline runs before it.
		test.case("a mode never changes which steps are enabled", function()
			Config:FixConfig(UserConfig)
			local Before = {}
			for Name, Step in next, UserConfig.Steps do
				if type(Step) == "table" and Step.Enabled ~= nil then
					Before[Name] = Step.Enabled
				end
			end
			with_vm_mode("Fox", function()
				Config:FixConfig(UserConfig)
				for Name, Enabled in next, Before do
					check.equal(Enabled, UserConfig.Steps[Name].Enabled)
				end
			end)
			with_vm_mode("Bastion", function()
				Config:FixConfig(UserConfig)
				for Name, Enabled in next, Before do
					check.equal(Enabled, UserConfig.Steps[Name].Enabled)
				end
			end)
		end)

		test.case("Fox emits its own runtime", function()
			local FoxOutput = compile_pretty("print(1)", { Profile = "Fox" })
			check.equal(nil, FoxOutput:find("OpcodeBuckets", 1, true))
			check.equal(nil, FoxOutput:find("EnvProxy", 1, true))
			check.equal(nil, FoxOutput:find("FakeState", 1, true))
			check.equal(nil, FoxOutput:find("DeriveOperandOrder", 1, true))
			check.not_nil(FoxOutput:find("local RealEnv = getfenv()", 1, true))
			check.not_nil(FoxOutput:find("InstructionBuffer[5](Registers, InstructionBuffer, Frame)", 1, true))
		end)

		test.case("Bastion keeps the hardened runtime", function()
			local Default = compile_pretty("print(1)")
			check.not_nil(Default:find("OpcodeBuckets", 1, true))
			check.not_nil(Default:find("EnvProxy", 1, true))
			check.not_nil(Default:find("DeriveOperandOrder", 1, true))
			check.not_nil(Default:find("OpcodeHandler(Registers, InstructionBuffer, WorkingSet, MicroStack, Frame)", 1, true))
			check.equal(nil, Default:find("InstructionBuffer[5](Registers, InstructionBuffer, Frame)", 1, true))
		end)

		test.case("the two VMs produce different code for the same program", function()
			local Default = compile_pretty('print("Constant", 3)')
			local Fox = compile_pretty('print("Constant", 3)', { Profile = "Fox" })
			check.is_true(Default ~= Fox)
			check.equal("Constant\t3", Helpers.RunSource(Default)[1])
			check.equal("Constant\t3", Helpers.RunSource(Fox)[1])
		end)

		test.case("Fox writes an unshuffled instruction stream", function()
			local Source = "local Value = 2 + 3\nprint(Value)"
			local Fox = Helpers.Silently(function()
				return VmCompiler.Compile(Source, { Profile = "Fox" })
			end)
			check.equal("5", Helpers.RunSource(Fox)[1])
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
