local ModuleHandler = require("./ModuleHandler")

local GenerateIdentifier = ModuleHandler:AddModule("GenerateIdentifer")

local string_char = string.char
local math_random = math.random
local table_concat, table_create = table.concat, table.create

local LuauKeywords = {
	["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
	["elseif"] = true, ["end"] = true, ["false"] = true, ["for"] = true,
	["function"] = true, ["goto"] = true, ["if"] = true, ["in"] = true,
	["local"] = true, ["nil"] = true, ["not"] = true, ["or"] = true,
	["repeat"] = true, ["return"] = true, ["then"] = true, ["true"] = true,
	["until"] = true, ["while"] = true, ["type"] = true,
}

function GenerateIdentifier.GenerateString(Length: number): string
	local Result = table_create(Length)

	for Index = 1, Length do
		Result[Index] = string_char(math_random(65, 90))
	end

	return table_concat(Result)
end

function GenerateIdentifier.GenerateLowercase(Length: number): string
	local Result
	repeat
		Result = table_create(Length)
		for Index = 1, Length do
			Result[Index] = string_char(math_random(97, 122))
		end
		Result = table_concat(Result)
	until not LuauKeywords[Result]
	return Result
end

function GenerateIdentifier.GenerateAlias(UsedNames: { [string]: boolean }): string
	local Alias
	repeat
		Alias = "_" .. string_char(math_random(97, 122)) .. math_random(10000, 99999)
	until not UsedNames[Alias]
	UsedNames[Alias] = true
	return Alias
end

return GenerateIdentifier
