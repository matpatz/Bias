local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check
local Helpers = require("./helpers")

return function()
	test.suite("control flow scrambling", function()
		test.case("evaluates branch conditions once", function()
			local Source = [=[
local function Check(Value)
		print("called")
		return Value
end
if Check(false) then
	print("wrong")
elseif Check(true) then
	print("hit")
end
]=]
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("called", Output[1])
			check.equal("called", Output[2])
			check.equal("hit", Output[3])
		end)

		test.case("preserves multiple returns through flattening", function()
			local Source = [=[
--! @CFF
local function Pair(Flag)
		if Flag then
			return "A", "B"
		else
			return "C", "D"
		end
end
local First, Second = Pair(true)
print(First, Second)
]=]
			local Output = Helpers.ObfuscateAndRun(Source)
			check.equal("A\tB", Output[1])
		end)
	end)
end
