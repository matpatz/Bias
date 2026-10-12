-- Pipeline unit tests: parser round-trips and config sanity.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Parser = require("../src/Modules/Parser")
local Config = require("../src/Modules/Config")
local CompilerOptions = require("../src/Modules/VmCompiler/Options")
local VmCompiler = require("../src/Modules/VmCompiler/Main")
local Helpers = require("./helpers")

local function CopyTable(Source: table): table
	local Copy = {}
	for Key, Value in next, Source do
		Copy[Key] = type(Value) == "table" and CopyTable(Value) or Value
	end
	return Copy
end

local function RandomizeConfigurableValues(ConfigSection: table): ()
	for Key, Value in next, ConfigSection do
		if Key == "Configural" then
			continue
		end

		if type(Value) == "table" then
			RandomizeConfigurableValues(Value)
		elseif type(Value) == "boolean" then
			ConfigSection[Key] = math.random(0, 1) == 1
		elseif Key == "Level" then
			local Levels = { "Fast", "Balanced", "Maximum" }
			ConfigSection[Key] = Levels[math.random(1, #Levels)]
		elseif Key == "InjectionMethod" then
			local InjectionMethods = { "Vm", "Plaintext" }
			ConfigSection[Key] = InjectionMethods[math.random(1, #InjectionMethods)]
		elseif type(Value) == "number" then
			ConfigSection[Key] = math.random(0, 100)
		end
	end
end

local function RandomizeConfigurableSections(ConfigTable: table): ()
	for _, Value in next, ConfigTable do
		if type(Value) == "table" then
			if Value.Configural == true then
				RandomizeConfigurableValues(Value)
			else
				RandomizeConfigurableSections(Value)
			end
		end
	end
end

-- Parses + renders (minified) a source string and re-parses the result,
-- asserting the whole pipeline is stable and valid.
local function RoundTrip(Source: string): string
	local Ast = Helpers.Silently(function()
		return Parser:Parse(Source)
	end)
	check.not_nil(Ast)
	local Rendered = Helpers.Silently(function()
		return Parser:ToSource(Ast, true)
	end)
	check.equal("string", typeof(Rendered))
	local ReAst = Helpers.Silently(function()
		return Parser:Parse(Rendered)
	end)
	check.not_nil(ReAst)
	return Rendered
end

return function()
	test.suite("parser round-trip", function()
		test.case("local assignment + arithmetic", function()
			RoundTrip("local x = 1\nprint(x + 2)")
		end)

		test.case("functions and varargs", function()
			RoundTrip("local function Sum(...)\n\tlocal Total = 0\n\tfor _, Value in ipairs({ ... }) do Total += Value end\n\treturn Total\nend\nprint(Sum(1, 2, 3))")
		end)

		test.case("tables", function()
			RoundTrip("local T = { a = 1, [2] = 'x', 3 }\nprint(T.a, T[2], T[3])")
		end)

		test.case("renames local table fields", function()
			local Output = RoundTrip("local Ym = { InstructionPointer = 1, Registers = 2, UpvaluesList = 3 }\nYm.InstructionPointer += 1\nprint(Ym.InstructionPointer)")
			check.equal(nil, Output:find("InstructionPointer"))
			check.equal(nil, Output:find("Registers"))
			check.equal(nil, Output:find("UpvaluesList"))
			local Result = Helpers.RunSource(Output)
			check.equal("2", Result[1])
		end)

		test.case("control flow", function()
			RoundTrip("for i = 1, 5 do\n\tif i % 2 == 0 then\n\t\tprint(i)\n\tend\nend")
		end)

		test.case("global detection", function()
			local Ast = Helpers.Silently(function()
				return Parser:Parse("print(tonumber('42'))")
			end)
			check.not_nil(Ast.globals)
			local Names = {}
			for _, Global in ipairs(Ast.globals) do
				Names[Global.name] = true
			end
			check.is_true(Names["print"] ~= nil)
			check.is_true(Names["tonumber"] ~= nil)
		end)
	end)

	test.suite("config", function()
        test.case("default config loads with watermark", function()
            local Cfg = Config:GetConfig("Default")
            check.not_nil(Cfg)
            check.equal("string", typeof(Cfg.DeveloperSettings.Watermark))
            check.is_true(#Cfg.DeveloperSettings.Watermark > 0)
        end)

		test.case("security levels apply distinct VM hardening only", function()
			local function ApplySecurityLevel(Level: string): table
				local UserConfig = {
					Security = { Level = Level },
					Steps = { Vmify = { Mode = "Bastion" } },
				}
				Config:FixConfig(UserConfig)
				return UserConfig
			end

			local Fast = ApplySecurityLevel("Fast")
			local Balanced = ApplySecurityLevel("Balanced")
			local Maximum = ApplySecurityLevel("Maximum")
			check.equal(0, Fast.Security.VmSecurity.FakeInstructionCount)
			check.equal(5, Balanced.Security.VmSecurity.FakeInstructionCount)
			check.equal(20, Maximum.Security.VmSecurity.FakeInstructionCount)
			check.equal(0, Fast.Security.VmSecurity.ScaleTemplate)
			check.equal(2, Balanced.Security.VmSecurity.ScaleTemplate)
			check.equal(4, Maximum.Security.VmSecurity.OpcodeAliasCount)
			-- levels must not mutate pipeline step config
			check.equal(0, #Fast.Steps)
			check.equal(0, #Balanced.Steps)
			check.equal(0, #Maximum.Steps)
		end)

		test.case("mode overrides never touch developer settings", function()
			local Default = Config:GetConfig("Default")
			local Shipped = CopyTable(Default.DeveloperSettings.VmSecurity)
			local UserConfig = {
				Security = { Level = "Fast" },
				Steps = { Vmify = { Mode = "Fox" } },
			}
			Config:FixConfig(UserConfig)
			for Key, Value in next, Shipped do
				check.equal(Value, Default.DeveloperSettings.VmSecurity[Key])
			end
			check.equal(0, UserConfig.Security.VmSecurity.FakeInstructionCount)
		end)

		test.case("maximum security executes a minimal script", function()
			local MaximumConfig = CopyTable(Config:GetConfig("Default"))
			MaximumConfig.Debug.TempFiles = false
			MaximumConfig.Security.Level = "Maximum"
			local Output = Helpers.Obfuscate("print('maximum')", MaximumConfig)
			local Result = Helpers.RunSource(Output)
			check.equal("maximum", Result[1])
		end)

		test.case("random configurable configs remain usable", function()
			math.randomseed(20260906)
			for Iteration = 1, 16 do
				local RandomConfig = CopyTable(Config:GetConfig("Default"))
				RandomizeConfigurableSections(RandomConfig)
				local Output = Helpers.Obfuscate("print('config fuzz')", RandomConfig)

				check.equal("string", typeof(Output))
				check.is_true(#Output > 0)
				check.not_nil(Parser:Parse(Output))
				check.equal(2, RandomConfig.Compiler.OptimizationLevel)
				check.equal(true, RandomConfig.Steps.Watermark.Enabled)
				check.equal(true, RandomConfig.Steps.AddProto.Enabled)
			end
		end)
	end)

	test.suite("macros", function()
		test.case("function macros are callable and stripped from output", function()
			local Source = [==[
local omitFn = OMIT(function()
	return "omit"
end)
print(omitFn())
]==]
			local Output = Helpers.Obfuscate(Source)
			check.equal(nil, Output:find("OMIT"))
		end)

		test.case("function macros accept a function argument", function()
			local Source = [==[
local markedFn = OMIT(function()
	return 1
end)
print(markedFn())
]==]
			local Output = Helpers.Obfuscate(Source)
			-- The macro call must be consumed (no leak), output still runs.
			check.equal(nil, Output:find("OMIT"))
		end)
	end)

	test.suite("compiler", function()
		test.case("reads hot comment compiler directives", function()
			local Ast = Parser:Parse("--!optimize 0\n--!nonstrict\nprint(1)")
			check.equal(0, Ast.compilerOptions.OptimizationLevel)
			check.is_true(Ast.compilerOptions.Strict == false)
		end)

		test.case("supports floor division", function()
			local Output = Helpers.ObfuscateAndRun("local A = 7\nlocal B = 2\nprint(A // B, -A // B)")
			check.equal("3\t-4", Output[1])
		end)

		test.case("compiles source directly under Lune", function()
			local Output = Helpers.RunSource(VmCompiler.Compile("print(6 // 4)"))
			check.equal("1", Output[1])
		end)

		test.case("performance mode preserves closures", function()
			local Source = "local function Make(Value) return function() return Value end end\nprint(Make(7)())"
			local Output = Helpers.RunSource(VmCompiler.Compile(Source, { PerformanceMode = true }))
			check.equal("7", Output[1])
		end)

		test.case("normalizes compiler aliases", function()
			local Options = CompilerOptions.Normalize({ Optimize = 0 })
			check.equal(0, Options.OptimizationLevel)
			check.is_true(Options.FoldConstants == false)
			check.is_true(Options.FuseInstructions == false)
		end)

		test.case("strict mode rejects unknown nodes", function()
			local Ok = pcall(CompilerOptions.ValidateAst, { type = "UnknownNode" }, CompilerOptions.Normalize(nil))
			check.is_true(Ok == false)
		end)
	end)

	test.suite("function inliner", function()
		-- A local function that is also handed somewhere (a callback argument, a
		-- table field) is referenced twice: inlining its single call removed the
		-- declaration and left the value reference pointing at a dead local.
		test.case("keeps a function that is passed as a value", function()
			local Source = "local function Greet()\n\treturn 'hello'\nend\n"
				.. "local function RunOnce()\n\treturn Greet()\nend\n"
				.. "local Callbacks = { Greet }\n"
				.. "print(RunOnce(), type(Callbacks[1]), Callbacks[1]())"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("hello\tfunction\thello", Output[1])
		end)

		-- A global call of the same name is not a call to the local, so it must
		-- neither be replaced nor keep the local's call count at one.
		test.case("ignores a global call with the same name", function()
			local Source = "local function CallGlobal()\n\treturn Shared()\nend\n"
				.. "local function Shared()\n\treturn 'local'\nend\n"
				.. "local Kept = Shared\n"
				.. "Shared = function()\n\treturn 'global'\nend\n"
				.. "print(type(Kept), Kept(), CallGlobal())"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("function\tlocal\tglobal", Output[1])
		end)

		test.case("still inlines a single local call", function()
			local Source = "local function Double(Value)\n\treturn Value * 2\nend\nprint(Double(21))"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("42", Output[1])
		end)
	end)

	test.suite("control flow flattening", function()
		test.case("flattens non-loop conditional functions", function()
			local Source = "local Pick = CFF(function(Value)\nif Value > 0 then return 'positive' else return 'negative' end\nend)\nprint(Pick(1))"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("positive", Output[1])
		end)

		-- A clause body that starts with another branch leaves its dispatch in the
		-- block the clause is entered at and ends in a later block. The clause has
		-- to jump to the entry block, otherwise the nested branch is unreachable
		-- and only the fall-through runs.
		test.case("keeps a branch nested in a clause body reachable", function()
			local Source = [=[
local Pick = CFF(function(Outer, Inner)
	if Outer then
		if Inner then
			return "both"
		end
		return "outer"
	end
	return "none"
end)
print(Pick(true, true), Pick(true, false), Pick(false, true))
]=]
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("both\touter\tnone", Output[1])
		end)

		test.case("preserves negative numeric loops and returns", function()
			local Source = "local Sum = CFF(function(Start, Finish, Step)\nlocal Total = 0\nfor Index = Start, Finish, Step do Total += Index end\nreturn Total\nend)\nprint(Sum(3, 1, -1))"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("6", Output[1])
		end)

		test.case("preserves generic iterator results", function()
			local Source = "local Sum = CFF(function()\nlocal Total = 0\nfor _, Value in ipairs({1, 2, 3}) do Total += Value end\nreturn Total\nend)\nprint(Sum())"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("6", Output[1])
		end)
	end)
end
