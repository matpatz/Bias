-- Test helpers: register the obfuscator's modules and expose in-process
-- obfuscation + execution so tests can verify behavior end-to-end.

-- Save the real print BEFORE requiring the obfuscator's Logger, which replaces
-- the global print. We restore it below so the test reporter can write output.
local OriginalPrint = print

require("../src/Modules/Timing")
require("../src/Modules/Logger")
require("../src/Modules/Config")
require("../src/Modules/FileHandler")
require("../src/Modules/Parser")
require("../src/Modules/StepHandler")
require("../src/Modules/VmCompiler/Scope")
require("../src/Modules/VmCompiler/Proto")
require("../src/Modules/VmCompiler/Opcodes")
require("../src/Modules/VmCompiler/Compiler")
require("../src/Modules/VmCompiler/Main")

local Luau = require("@lune/luau")
local Obfuscator = require("../src/Main")
local Config = require("../src/Modules/Config")

-- Restore real console output for the test runner.
print = OriginalPrint

-- Default config with temp-file dumps disabled.
local UserConfig = Config:GetConfig("Default")
if UserConfig.Debug then
	UserConfig.Debug.TempFiles = false
	-- The suite runs under Lune, which has no `workspace`, so a build made here
	-- has to read its clock from os.clock. This is a property of the harness, not
	-- of the build the config ships; the local Config.json can say either.
	UserConfig.Debug.LuneCompatibility = true
end
UserConfig.Security.Level = "Balanced"
-- A correctly armed AntiTamper refuses to run anywhere that is not Roblox, and
-- this whole suite is Lune (no task/workspace/game/Random). The pipeline tests
-- are about the obfuscation being correct, not about the probes firing, so the
-- checks are only armed in Tests/anti_tamper.luau, where refusing to run here
-- is the behaviour under test.
UserConfig.Steps.AntiTamper.Enabled = false
local Helpers = {}

-- Obfuscates while silencing the obfuscator's console chatter.
function Helpers.Obfuscate(Source: string, ConfigOverride: table?): string
	local Silent = print
	print = function() end
	local Ok, Result = pcall(Obfuscator.Obfuscate, Source, ConfigOverride or UserConfig)
	print = Silent
	if not Ok then
		error(tostring(Result), 0)
	end
	return Result
end

-- Loads a Luau source string in-process and returns the lines it printed.
function Helpers.RunSource(Source: string): { string }
	local Captured: { string } = {}
	local OriginalPrint = print
	print = function(...)
		local Parts: { string } = {}
		for Index = 1, select("#", ...) do
			Parts[Index] = tostring(select(Index, ...))
		end
		table.insert(Captured, table.concat(Parts, "\t"))
	end
	local Ok, Error = pcall(Luau.load(Source, "@obfuscated-test"))
	print = OriginalPrint
	if not Ok then
		error("execution failed: " .. tostring(Error), 0)
	end
	return Captured
end

-- Convenience: obfuscate then run, returning the printed lines.
function Helpers.ObfuscateAndRun(Source: string): { string }
	return Helpers.RunSource(Helpers.Obfuscate(Source))
end

function Helpers.ObfuscateAndRunNative(Source: string): { string }
	local PreviousSecurityLevel = UserConfig.Security.Level
	UserConfig.Security.Level = "Fast"
	local Result = Helpers.ObfuscateAndRun(Source)
	UserConfig.Security.Level = PreviousSecurityLevel
	return Result
end

-- Runs a thunk with console output silenced, returning its results.
function Helpers.Silently(Thunk: () -> ...any): ...any
	local Silent = print
	print = function() end
	local Results = table.pack(Thunk())
	print = Silent
	return table.unpack(Results, 1, Results.n)
end

return Helpers
