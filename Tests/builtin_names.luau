-- Builtin name tests: the generated builtin array must not spell the names it
-- resolves, the resolver must rebuild them exactly, and a run that cannot name
-- every entry has to fall back to the readable form instead of emitting a table
-- it cannot decode.
local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check
local Helpers = require("./helpers")

local Config = require("../src/Modules/Config")

local function CopyTable(Source: table): table
	local Copy = {}
	for Key, Value in next, Source do
		Copy[Key] = type(Value) == "table" and CopyTable(Value) or Value
	end
	return Copy
end

local function TestConfig(): table
	local UserConfig = CopyTable(Config:GetConfig("Default"))
	UserConfig.Debug.TempFiles = false
	return UserConfig
end

-- User code only reaches ConstantArray as native statements when it is not
-- compiled into VM bytecode, so the shapes below need the native level.
local function NativeConfig(): table
	local UserConfig = TestConfig()
	UserConfig.Security.Level = "Fast"
	return UserConfig
end

local BuiltinSample = [=[
local Pieces = {}
for Index = 1, 3 do
	Pieces[Index] = string.char(64 + Index)
end
local Joined = table.concat(Pieces, "-")
local Total = 0
for _, Character in next, { string.byte(Joined, 1, #Joined) } do
	Total += Character
end
print(Joined, Total, math.floor(Total / 2), type(Pieces), tostring(#Pieces), select("#", 1, 2, 3))
]=]

local FieldSample = [=[
local Object = { type = "kept", tostring = 41 }
print(Object.type, Object.tostring, Object.error)
]=]

return function()
	test.suite("builtin names", function()
		test.case("obfuscated output does not spell builtin names", function()
			local Output = Helpers.Obfuscate(BuiltinSample, TestConfig())
			-- The resolver runs before the globals table exists, so it must not read
			-- anything by name either: none of the names the builtin array covers,
			-- and none of the decoder's own dependency names, may appear.
			local Absent = {
				"string.char",
				"table.concat",
				"select",
				"buffer.",
				"table.create",
				"math.floor",
				"string.byte",
				"string.sub",
			}
			for _, Name in next, Absent do
				check.equal(nil, Output:find(Name, 1, true))
			end
		end)

		test.case("encodes names with the string library's decoder", function()
			local Output = Helpers.Obfuscate(BuiltinSample, TestConfig())
			-- 52200625 is the shared base85 decoder's first place value.
			check.not_nil(Output:find("52200625", 1, true))
		end)

		test.case("disabling the proxy step keeps the readable form", function()
			local UserConfig = TestConfig()
			UserConfig.Steps.AddProto.Enabled = false
			local Output = Helpers.Obfuscate(BuiltinSample, UserConfig)
			check.not_nil(Output:find("string.char", 1, true))
		end)

		test.case("resolves every builtin it replaced", function()
			check.equal(Helpers.RunSource(BuiltinSample)[1], Helpers.ObfuscateAndRunNative(BuiltinSample)[1])
		end)

		test.case("field names that match a proxy name are left alone", function()
			local Expected = Helpers.RunSource(FieldSample)[1]
			check.equal(Expected, Helpers.RunSource(Helpers.Obfuscate(FieldSample, NativeConfig()))[1])
		end)
	end)
end
