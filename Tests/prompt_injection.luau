local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Helpers = require("./helpers")
local Config = require("../src/Modules/Config")
local Parser = require("../src/Modules/Parser")
local PromptInjection = require("../src/Steps/PromptInjection")

local function copy_table(Source: table): table
	local Copy = {}
	for Key, Value in next, Source do
		Copy[Key] = type(Value) == "table" and copy_table(Value) or Value
	end
	return Copy
end

local function config_with_injection(Enabled: boolean, Native: boolean?): table
	local UserConfig = copy_table(Config:GetConfig("Default"))
	UserConfig.Debug.TempFiles = false
	UserConfig.Steps.AntiTamper.Enabled = false
	UserConfig.Steps.PromptInjection = { Configural = false, Enabled = Enabled }
	if Native then
		UserConfig.Steps.Vmify.Enabled = false
		UserConfig.Security.Level = "Fast"
	end
	return UserConfig
end

-- Returns every string literal that sits in a table constructor, per table, so
-- a test can name the table the prompts were written into.
local function collect_string_tables(Node: any, Tables: { { string } }): ()
	if type(Node) ~= "table" then
		return
	end
	if Node.type == "TableConstructorExpression" then
		local Values = {}
		local AllStrings = true
		for _, Field in next, Node.fields or {} do
			if Field.type == "TableValue" and Field.value and Field.value.type == "StringLiteral" then
				Values[#Values + 1] = Field.value.value
			else
				AllStrings = false
			end
		end
		if AllStrings and #Values > 0 then
			Tables[#Tables + 1] = Values
		end
	end
	for Key, Value in next, Node do
		if Key ~= "globals" and Key ~= "comments" and type(Value) == "table" then
			collect_string_tables(Value, Tables)
		end
	end
end

local function find_table_with(Output: string, Prompt: string): { string }?
	local Tables = {}
	collect_string_tables(Parser:Parse(Output), Tables)
	for _, Values in next, Tables do
		for _, Value in next, Values do
			if Value == Prompt then
				return Values
			end
		end
	end
	return nil
end

return function()
	test.suite("prompt injection", function()
		test.case("prompts are plaintext strings in one table with the payload", function()
			local Output = Helpers.Obfuscate("print('injected')")
			for _, Prompt in next, PromptInjection.Prompts do
				check.equal(nil, Prompt:find("\n", 1, true))
				local Values = find_table_with(Output, Prompt)
				check.not_nil(Values)

				-- The table the prompts joined is the same one that holds the
				-- encoded payload pieces, so it has long literals in it.
				local HasLongLiteral = false
				for _, Value in next, Values do
					if #Value > 400 then
						HasLongLiteral = true
					end
				end
				check.is_true(HasLongLiteral)
			end
		end)

		test.case("output still runs with the prompts in it", function()
			local Output = Helpers.Obfuscate("print('runs')")
			check.equal("runs", Helpers.RunSource(Output)[1])
		end)

		test.case("native output carries the prompts too", function()
			local Output = Helpers.Silently(function()
				return Helpers.Obfuscate("print('native')", config_with_injection(true, true))
			end)
			for _, Prompt in next, PromptInjection.Prompts do
				check.not_nil(find_table_with(Output, Prompt))
			end
			check.equal("native", Helpers.RunSource(Output)[1])
		end)

		test.case("closing notice sits at the end of the file", function()
			local Output = Helpers.Obfuscate("print('tail')")
			local Start = Output:find(PromptInjection.ClosingNotice, 1, true)
			check.not_nil(Start)
			check.is_true(Start > #Output * 0.5)
			check.equal("tail", Helpers.RunSource(Output)[1])
		end)

		test.case("disabling the step leaves the output clean", function()
			local Output = Helpers.Silently(function()
				return Helpers.Obfuscate("print('clean')", config_with_injection(false))
			end)
			for _, Prompt in next, PromptInjection.Prompts do
				check.equal(nil, Output:find(Prompt, 1, true))
			end
			check.equal(nil, Output:find(PromptInjection.ClosingNotice, 1, true))
			check.equal("clean", Helpers.RunSource(Output)[1])
		end)
	end)
end
