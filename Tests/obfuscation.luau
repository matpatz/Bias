-- End-to-end obfuscation tests: every case program is obfuscated, executed,
-- and its printed output is compared against the known-good expected output.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Fs = require("@lune/fs")
local Helpers = require("./helpers")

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

return function()
	test.suite("obfuscation preserves program behavior", function()
		for _, Name in ipairs(Cases) do
			test.case(Name, function()
				local Source = Fs.readFile("Tests/cases/" .. Name .. ".luau")
				local Expected = Fs.readFile("Tests/expected/" .. Name .. ".txt"):gsub("\r\n", "\n"):gsub("\n$", "")
				local Got = table.concat(Helpers.ObfuscateAndRun(Source), "\n")
				check.equal(Expected, Got)
			end)
		end
	end)
end
