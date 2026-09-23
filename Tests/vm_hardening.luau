local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check
local Helpers = require("./helpers")
local VmCompiler = require("../src/Modules/VmCompiler/Main")
local Parser = require("../src/Modules/Parser")

local CallHeavySource = [=[
local function Fib(Number)
	if Number < 2 then return Number end
	return Fib(Number - 1) + Fib(Number - 2)
end
print(Fib(12))
local Counter = { Value = 0 }
function Counter:Bump(Amount)
	self.Value = self.Value + Amount
	return self.Value
end
print(Counter:Bump(21))
local function Multi()
	return 20, 22
end
local First, Second = Multi()
print(First + Second)
local function Count(...)
	return select("#", ...)
end
print(Count(1, 2, 3))
]=]

local function CompileWithJumpRounds(Source: string, CallJumpRounds: number): string
	local Ast = Parser:Parse(Source)
	return Helpers.Silently(function()
		return VmCompiler.CompileChunk(Ast, nil, nil, {
			DispatcherBuckets = 4,
			InjectFakeInstructions = true,
			EncryptBytecode = true,
			FakeInstructionCount = 5,
			OpcodeAliasCount = 2,
			MicroOpcodeStream = true,
			ScaleTemplate = 2,
			CallJumpRounds = CallJumpRounds,
		})
	end)
end

return function()
	test.suite("vm opcode hardening", function()
		test.case("uses grouped variable-width dispatch", function()
			local Output = Helpers.Silently(function()
				return VmCompiler.Compile("print(1)")
			end)
			check.equal(nil, Output:find("OpcodeTable", 1, true))
			check.not_nil(Output:find("OpcodeBuckets", 1, true))
			check.not_nil(Output:find("local function DecodePayload", 1, true))
			check.equal(nil, Output:find("DecodeCode(CodeBlobs[0]", 1, true))
			check.not_nil(Output:find("local function DeriveOpcodeMask", 1, true))
			check.not_nil(Output:find("local function DeriveOperandOrder", 1, true))
		end)

		test.case("executes hardened bytecode", function()
			local Output = Helpers.ObfuscateAndRun("print(9 * 7)")
			check.equal("63", Output[1])
		end)

		test.case("CallJumpRounds routes calls through jump chains", function()
			local Output = Helpers.RunSource(CompileWithJumpRounds(CallHeavySource, 8))
			check.equal("144", Output[1])
			check.equal("21", Output[2])
			check.equal("42", Output[3])
			check.equal("3", Output[4])
		end)

		test.case("CallJumpRounds of zero keeps calls inline", function()
			local Output = Helpers.RunSource(CompileWithJumpRounds(CallHeavySource, 0))
			check.equal("144", Output[1])
			check.equal("21", Output[2])
			check.equal("42", Output[3])
			check.equal("3", Output[4])
		end)
	end)
end
