local ModuleHandler = require("./ModuleHandler")
require("./GlobalProxyNames")

local StepHandler = ModuleHandler:AddModule("StepHandler")

local Timing = require("./Timing")

local Insert = table.insert

function StepHandler:AddStep(Name: string): {Name: string}
    local Step = { Name = Name }
    return Step
end

function StepHandler:ApplyStep(Step: table, ast: table, pipeline: table): table
    local Name = Step.Name
    local StepsConfig = pipeline.Config and pipeline.Config.Steps and pipeline.Config.Steps[Name]
    if StepsConfig and StepsConfig.Enabled == false then
        return ast
    end

    Timing:Start(Name, true)
    local Applied = Step:apply(ast, pipeline)
    Timing:Stop(Name)

    return Applied or ast
end

function StepHandler:CreateDefaultSteps(): {any}
	local Steps = {}
    Timing:Start("Register", true)
    Insert(Steps, require("../Steps/Macros"))
    Insert(Steps, require("../Steps/AddVararg"))
    Insert(Steps, require("../Steps/FunctionInliner"))
    Insert(Steps, require("../Steps/ControlFlow/Scrambling"))
    Insert(Steps, require("../Steps/ControlFlow/Flattening"))
    Insert(Steps, require("../Steps/ToExpression/Arithmetic"))
    Insert(Steps, require("../Steps/AntiTamper/main"))
    Insert(Steps, require("../Steps/ToExpression/Numbers"))
    Insert(Steps, require("../Steps/ToExpression/Bool"))

    Insert(Steps, require("../Steps/Vmify/main"))
    Insert(Steps, require("../Steps/EncryptStrings"))
    Insert(Steps, require("../Steps/ConstantArray"))
    Insert(Steps, require("../Steps/SplitStrings"))
    Insert(Steps, require("../Steps/AddProto"))
    Insert(Steps, require("../Steps/ProxifyLocals"))

    Insert(Steps, require("../Steps/ControlFlow/Traps"))
    Insert(Steps, require("../Steps/PadPayload"))
    Insert(Steps, require("../Steps/PromptInjection"))
    Insert(Steps, require("../Steps/Weird/Compression"))
    Insert(Steps, require("../Steps/Watermark"))
    Timing:Stop("Register")
    return Steps
end

return StepHandler
