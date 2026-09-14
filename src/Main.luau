local Obfuscator = {}

local ModuleHandler = require("./Modules/ModuleHandler")
local PipelineModule = require("./Modules/Pipeline")
local Fs
local Serde

Obfuscator.Obfuscate = function(Source: string, UserConfig: table): string
    local Pipeline = PipelineModule:New(UserConfig)
    Pipeline:LoadDefaultSteps()

    local Timing = ModuleHandler:GetModule("Timing")
    local Config = ModuleHandler:GetModule("Config")
    Config:FixConfig(UserConfig)
    Timing:Start("Obfuscation", true)

    local Parser = ModuleHandler:GetModule("Parser")
    local Ast = Parser:Parse(Source)

    Ast = Pipeline:Apply(Ast)

    if UserConfig.Debug.TempFiles then
        Fs, Serde = require("@lune/fs"), require("@lune/serde")
        pcall(function()
            Fs.writeFile("src/Temp/TempAstFinal.json", Serde.encode("json", Ast, true))
        end)
    end
    local OutputSource, EndTime = Parser:ToSource(Ast, UserConfig.Steps.Minify.Enabled, true, not Pipeline.__performanceNative, Pipeline.__performanceNative), Timing:Stop("Obfuscation")

    return OutputSource
end

return Obfuscator
