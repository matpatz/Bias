local Obfuscator = {}

local ModuleHandler = require("./Modules/ModuleHandler")
local Fs, Serde

Obfuscator.Obfuscate = function(Source: string, UserConfig: table): string
    local Pipeline = {
        RawSource = Source,
        Obfucated = "",
        Config = UserConfig,
        Tables = {},
        Macros = {}
    }

    local Timing = ModuleHandler:GetModule("Timing")
    local Config = ModuleHandler:GetModule("Config")
    Config:FixConfig(UserConfig)
    Timing:Start("Obfuscation", true)

    local Parser = ModuleHandler:GetModule("Parser")
    local Ast = Parser:Parse(Source)

    local StepHandler = ModuleHandler:GetModule("StepHandler")
    Ast = StepHandler:ApplySteps(Ast, Pipeline)

    if UserConfig.Debug.TempFiles then
        Fs, Serde = require("@lune/fs"), require("@lune/serde")
        pcall(function()
            Fs.writeFile("src/Temp/TempAstFinal.json", Serde.encode("json", Ast, true))
        end)
    end
    local OutputSource, EndTime = Parser:ToSource(Ast, UserConfig.Steps.Minify.Enabled), Timing:Stop("Obfuscation")

    return OutputSource
end

return Obfuscator
