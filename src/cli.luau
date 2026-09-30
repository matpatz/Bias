local Fs = require("@lune/fs")
local Process = require("@lune/process")
local ModuleHandler = require("./Modules/ModuleHandler")
local string_find = string.find
local string_gmatch = string.gmatch
local string_sub = string.sub
local table_insert = table.insert

require("./Modules/Timing")
require("./Modules/Logger")
require("./Modules/Config")
require("./Modules/FileHandler")
require("./Modules/Parser")
require("./Modules/StepHandler")
require("./Modules/VmCompiler/Scope")
require("./Modules/VmCompiler/Proto")
require("./Modules/VmCompiler/Opcodes")
require("./Modules/VmCompiler/Compiler")
require("./Modules/VmCompiler/Main")

local Timing = ModuleHandler:GetModule("Timing")
Timing:ResetAll()

local Logger = ModuleHandler:GetModule("Logger")
local Config = ModuleHandler:GetModule("Config")

local Obfuscator = require("./Main")

local Arguments = Process.args or {}

local Help, Debug = false, false
local Positional = {}
local Macros = {}
for _, Argument in next, Arguments do
	if Argument == "--help" then
		Help = true
	elseif Argument == "--debug" then
		Debug = true
	else
		local EqualsPosition = string_find(Argument, "=", 1, true)
		if EqualsPosition then
			local Key = string_sub(Argument, 1, EqualsPosition - 1)
			local Value = string_sub(Argument, EqualsPosition + 1)
			if Value == "true" then
				Macros[Key] = true
			elseif Value == "false" then
				Macros[Key] = false
			elseif tonumber(Value) then
				Macros[Key] = tonumber(Value)
			else
				Macros[Key] = Value
			end
		else
			table_insert(Positional, Argument)
		end
	end
end

if Help then
    Logger:Info("Usage: obfuscator <input> <output> [userId] [--help] [--debug]")
    Logger:Info("Example: obfuscator Input.luau Output.luau 123456789 --debug")
    Process.exit(0)
end

local Input, Output, Id = Positional[1] or "./src/Input.luau", Positional[2] or "./src/Temp/Output.luau", Positional[3] or "Default"

if not Fs.isFile(Input) then
    Logger:Error("Input file not found:", Input)
    Process.exit(1)
end

if Debug and Config:Get("Debug/ConsoleOutput") == false then
    Logger:Ignore(true)
end

local Source = Fs.readFile(Input)
if string_sub(Source, 1, 3) == "\xEF\xBB\xBF" then
	Source = string_sub(Source, 4)
end
local UserConfig = Config:GetConfig(Id)

for MacroKey, MacroValue in next, Macros do
	local DotPosition = string_find(MacroKey, "%.")
	if DotPosition then
		local Parts = {}
		for Part in string_gmatch(MacroKey, "[^%.]+") do
			table_insert(Parts, Part)
		end
		-- `Steps.X.Y` is relative to the step table, `Compiler.X` / `Security.X`
		-- are relative to the config root, so the walk starts after whichever
		-- prefix was already resolved.
		local Current = UserConfig
		local StartIndex = 1
		if Parts[1] == "Steps" then
			Current = UserConfig.Steps
			StartIndex = 2
		end
		for Index = StartIndex, #Parts - 1 do
			if type(Current) ~= "table" then
				break
			end
			if Current[Parts[Index]] == nil then
				Current[Parts[Index]] = {}
			end
			Current = Current[Parts[Index]]
		end
		if type(Current) == "table" then
			Current[Parts[#Parts]] = MacroValue
		end
	else
		UserConfig[MacroKey] = MacroValue
	end
end

local Result = Obfuscator.Obfuscate(Source, UserConfig)

Fs.writeFile(Output, Result)

Input = ModuleHandler:GetModule("FileHandler"):GetFileName(Input)
local EndTime = Timing:Stop("cli")

return { Output, EndTime }
