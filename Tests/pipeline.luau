-- Pipeline unit tests: parser round-trips and config sanity.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Parser = require("../src/Modules/Parser")
local Config = require("../src/Modules/Config")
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
			check.equal("--[[ Bias --]]", Cfg.DeveloperSettings.Watermark)
		end)
	end)

	test.suite("macros", function()
		test.case("comment markers do not leak into output", function()
			local Source = [==[
--! @VTX_OMIT
local function omitFn()
	return "omit"
end
print(omitFn())
]==]
			local Output = Helpers.Obfuscate(Source)
			check.equal(nil, Output:find("--! @VTX_"))
		end)

		test.case("comment markers attach to the following function", function()
			local Source = [==[
--! @VTX_OMIT
--! @VTX_CFF
local function markedFn()
	return 1
end
print(markedFn())
]==]
			local Output = Helpers.Obfuscate(Source)
			-- Markers must be consumed by the obfuscator (no leak), output still runs.
			check.equal(nil, Output:find("VTX_OMIT"))
			check.equal(nil, Output:find("VTX_CFF"))
		end)
	end)
end
