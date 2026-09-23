-- ControlFlowTraps tests: the step must plant junk nested loops without changing
-- what the obfuscated script does, and Strength=0 must switch it off.
local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check
local Helpers = require("./helpers")

local Parser = require("../src/Modules/Parser")
local Config = require("../src/Modules/Config")

local ControlFlowTraps = require("../src/Steps/ControlFlow/Traps")

local function CopyTable(Source: table): table
	local Copy = {}
	for Key, Value in next, Source do
		Copy[Key] = type(Value) == "table" and CopyTable(Value) or Value
	end
	return Copy
end

local function NativeConfig(Strength: number): table
	local UserConfig = CopyTable(Config:GetConfig("Default"))
	UserConfig.Debug.TempFiles = false
	-- Native output keeps the script readable, so the traps are easy to assert.
	UserConfig.Security.Level = "Fast"
	UserConfig.Steps.ControlFlowTraps.Strength = Strength
	return UserConfig
end

local function is_node(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function is_numeric_for(Node: any): boolean
	return is_node(Node) and (Node.type == "NumericForStatement" or Node.type == "ForNumericStatement")
end

-- A trap is a numeric for whose body holds another numeric for containing a
-- conditional break.
local function body_has_trap(Body: { any }): boolean
	for _, Statement in next, Body or {} do
		if is_numeric_for(Statement) then
			for _, InnerStatement in next, Statement.body or {} do
				if is_numeric_for(InnerStatement) then
					for _, Innermost in next, InnerStatement.body or {} do
						if is_node(Innermost) and Innermost.type == "IfStatement" then
							for _, Clause in next, Innermost.clauses or {} do
								for _, ClauseStatement in next, Clause.body or {} do
									if is_node(ClauseStatement) and ClauseStatement.type == "BreakStatement" then
										return true
									end
								end
							end
						end
					end
				end
			end
		end
	end
	return false
end

local function count_traps(Node: any): number
	if type(Node) ~= "table" then
		return 0
	end

	local Count = 0
	if type(Node.body) == "table" and body_has_trap(Node.body) then
		Count += 1
	end

	for Key, Value in next, Node do
		if type(Key) ~= "string" or (Key ~= "globals" and Key ~= "comments") then
			if type(Value) == "table" then
				Count += count_traps(Value)
			end
		end
	end

	return Count
end

local SampleSource = [=[
local Total = 0
for Index = 1, 5 do
	Total += Index
end
if Total > 0 then
	print(Total)
end
]=]

return function()
	test.suite("control flow traps", function()
		test.case("plants traps into statement blocks", function()
			local Ast = Parser:Parse(SampleSource)
			local Trapped = ControlFlowTraps:apply(Ast, { Config = NativeConfig(100) })
			check.not_nil(Trapped)
			check.is_true(count_traps(Trapped) > 0)
		end)

		test.case("strength zero plants nothing", function()
			local Ast = Parser:Parse(SampleSource)
			local Untouched = ControlFlowTraps:apply(Ast, { Config = NativeConfig(0) })
			check.equal(0, count_traps(Untouched))
		end)

		test.case("traps survive into the obfuscated output", function()
			local Output = Helpers.Obfuscate(SampleSource, NativeConfig(100))
			check.is_true(count_traps(Parser:Parse(Output)) > 0)
		end)

		test.case("traps do not change behavior", function()
			local Output = Helpers.ObfuscateAndRunNative(SampleSource)
			check.equal("15", Output[1])
		end)

		test.case("traps leave conditional structure alone", function()
			local Source = [=[
local function Pick(Value)
	if Value > 0 then
		return "positive"
	end
	return "negative"
end
print(Pick(1))
print(Pick(-1))
]=]
			local Result = Helpers.ObfuscateAndRunNative(Source)
			check.equal("positive", Result[1])
			check.equal("negative", Result[2])
		end)

		test.case("disabled step is skipped entirely", function()
			local UserConfig = NativeConfig(100)
			UserConfig.Steps.ControlFlowTraps.Enabled = false
			local Output = Helpers.Obfuscate(SampleSource, UserConfig)
			check.equal(0, count_traps(Parser:Parse(Output)))
		end)
	end)
end
