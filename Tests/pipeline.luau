-- Pipeline unit tests: parser round-trips and config sanity.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Parser = require("../src/Modules/Parser")
local Config = require("../src/Modules/Config")
local CompilerOptions = require("../src/Modules/VmCompiler/Options")
local VmCompiler = require("../src/Modules/VmCompiler/Main")
local Helpers = require("./helpers")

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
    end)

	test.suite("macros", function()
		test.case("comment markers do not leak into output", function()
			local Source = [==[
--! @OMIT
local function omitFn()
	return "omit"
end
print(omitFn())
]==]
			local Output = Helpers.Obfuscate(Source)
			check.equal(nil, Output:find("--! @"))
		end)

		test.case("comment markers attach to the following function", function()
			local Source = [==[
--! @OMIT
--! @CFF
local function markedFn()
	return 1
end
print(markedFn())
]==]
			local Output = Helpers.Obfuscate(Source)
			-- Markers must be consumed by the obfuscator (no leak), output still runs.
			check.equal(nil, Output:find("--! @"))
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

	test.suite("control flow flattening", function()
		test.case("flattens non-loop conditional functions", function()
			local Source = "--! @CFF\nlocal function Pick(Value)\nif Value > 0 then return 'positive' else return 'negative' end\nend\nprint(Pick(1))"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("positive", Output[1])
		end)

		test.case("preserves negative numeric loops and returns", function()
			local Source = "--! @CFF\nlocal function Sum(Start, Finish, Step)\nlocal Total = 0\nfor Index = Start, Finish, Step do Total += Index end\nreturn Total\nend\nprint(Sum(3, 1, -1))"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("6", Output[1])
		end)

		test.case("preserves generic iterator results", function()
			local Source = "--! @CFF\nlocal function Sum()\nlocal Total = 0\nfor _, Value in ipairs({1, 2, 3}) do Total += Value end\nreturn Total\nend\nprint(Sum())"
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("6", Output[1])
		end)
	end)
end
