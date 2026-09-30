-- Anti-tamper tests: the step has to actually arm. Config.json ships
-- Steps.AntiTamper.Enabled = true, so the obfuscated output must refuse to run
-- in an environment that is not Roblox - and this suite runs in Lune, which is
-- such an environment (no task, workspace, game, Random, Color3, ...). The
-- reference behaviour for these probes lives in
-- src/Steps/AntiTamper/IGNORE-Runnable.luau: it runs under Roblox and dies here.
--
-- Each case obfuscates and then runs the result, so a case where the output
-- runs is proof the checks are genuinely absent, not just quiet.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Helpers = require("./helpers")
local Config = require("../src/Modules/Config")

local Source = "print('anti-tamper ran')"

-- Runs a thunk with Steps.AntiTamper.Enabled forced to `Enabled`, so the rest
-- of the suite and the shared config are left armed as the config shipped them.
local function with_anti_tamper(Enabled: boolean, Thunk: () -> ...any): ...any
	local Defaults = Config:GetConfig("Default")
	local Previous = Defaults.Steps.AntiTamper.Enabled
	Defaults.Steps.AntiTamper.Enabled = Enabled
	local Results = table.pack(pcall(Thunk))
	Defaults.Steps.AntiTamper.Enabled = Previous
	if not Results[1] then
		error(Results[2], 0)
	end
	return table.unpack(Results, 2, Results.n)
end

return function()
	test.suite("anti tamper", function()
		test.case("a Lune compatibility run does not switch the step off", function()
			-- Regression: FixConfig used to force Enabled = false whenever
			-- Debug.LuneCompatibility was set, which Config.json always sets, so
			-- the step was configured on and never ran.
			local UserConfig = {
				Debug = { LuneCompatibility = true },
				Security = { Level = "Balanced" },
				Steps = { AntiTamper = { Enabled = true } },
			}
			Config:FixConfig(UserConfig)
			check.is_true(UserConfig.Steps.AntiTamper.Enabled == true)
		end)

		test.case("a disabled step leaves the output runnable", function()
			local Printed = with_anti_tamper(false, function()
				return Helpers.ObfuscateAndRun(Source)
			end)
			check.equal("anti-tamper ran", Printed[1])
		end)

		test.case("an armed step refuses to run outside Roblox", function()
			local Output = with_anti_tamper(true, function()
				return Helpers.Obfuscate(Source)
			end)
			-- The obfuscation itself has to succeed: the rejection happens when
			-- the probes run, not while the script is being built.
			check.is_true(#Output > 0)

			local Ok, Failure = pcall(Helpers.RunSource, Output)
			check.is_true(Ok == false)
			check.is_true(tostring(Failure):find("execution failed", 1, true) ~= nil)
		end)
	end)
end
