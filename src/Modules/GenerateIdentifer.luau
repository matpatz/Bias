local ModuleHandler = require("./ModuleHandler")

local GenerateIdentifier = ModuleHandler:AddModule("GenerateIdentifer")

local Char, Random, Concat = string.char, math.random, table.concat

local LuauKeywords = {
	["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
	["elseif"] = true, ["end"] = true, ["false"] = true, ["for"] = true,
	["function"] = true, ["goto"] = true, ["if"] = true, ["in"] = true,
	["local"] = true, ["nil"] = true, ["not"] = true, ["or"] = true,
	["repeat"] = true, ["return"] = true, ["then"] = true, ["true"] = true,
	["until"] = true, ["while"] = true,
}

function GenerateIdentifier.GenerateString(Length: number): string
	local Result = table.create(Length)

	for Index = 1, Length do
		Result[Index] = Char(Random(65, 90))
	end

	return Concat(Result)
end

function GenerateIdentifier.GenerateLowercase(Length: number): string
	local Result
	repeat
		Result = table.create(Length)
		for Index = 1, Length do
			Result[Index] = Char(Random(97, 122))
		end
		Result = Concat(Result)
	until not LuauKeywords[Result]
	return Result
end

function GenerateIdentifier.GenerateAlias(UsedNames: { [string]: boolean }): string
	local Alias
	repeat
		Alias = "_" .. Char(Random(97, 122)) .. Random(10000, 99999)
	until not UsedNames[Alias]
	UsedNames[Alias] = true
	return Alias
end

return GenerateIdentifier
