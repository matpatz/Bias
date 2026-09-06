local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check
local Helpers = require("./helpers")
local VmCompiler = require("../src/Modules/VmCompiler/Main")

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
	end)
end
