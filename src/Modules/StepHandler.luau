local ModuleHandler = require("./ModuleHandler")

local StepHandler = ModuleHandler:AddModule("StepHandler")

local Timing = require("./Timing")

local Insert = table.insert

local Steps = {}

function StepHandler:AddStep(Name: string): {Name: string}
    local Step = { Name = Name }
    return Step
end

function StepHandler:GetSteps(): {any}
    return Steps
end

function StepHandler:ApplyStep(Step: table, ast: table, pipeline: table): table
    local Name = Step.Name
    local StepsConfig = pipeline.Config and pipeline.Config.Steps and pipeline.Config.Steps[Name]
    if StepsConfig and StepsConfig.Enabled == false then
        return ast
    end

    local Timing = ModuleHandler:GetModule("Timing")
    Timing:Start(Name, true)
    local Applied, EndTime = Step:apply(ast, pipeline), Timing:Stop(Name)

    return Applied or ast
end

function StepHandler:ApplySteps(ast: table, pipeline: table): table
    StepHandler:RegisterSteps()
    for _, Step in next, Steps do
        ast = StepHandler:ApplyStep(Step, ast, pipeline)
    end
    return ast
end

local Registered = false

function StepHandler:RegisterSteps()
    Timing:Start("Register", true)
    if Registered then
        local Logger = ModuleHandler:GetModule("Logger")
        Logger:Error("Called ApplySteps twice, dont do that.")
        return
    end; Registered = true
    Insert(Steps, require("../Steps/Macros"))
    Insert(Steps, require("../Steps/AddVararg"))
    Insert(Steps, require("../Steps/FunctionInliner"))
    Insert(Steps, require("../Steps/ControlFlowFlattening"))
    Insert(Steps, require("../Steps/ArithmeticToExpression"))
    Insert(Steps, require("../Steps/AntiTamper"))
    Insert(Steps, require("../Steps/NumbersToExpressions"))
    Insert(Steps, require("../Steps/BoolToExpression"))
    Insert(Steps, require("../Steps/PadPayload"))

    Insert(Steps, require("../Steps/Vmify"))
    Insert(Steps, require("../Steps/EncryptStrings"))
    Insert(Steps, require("../Steps/ConstantArray"))
    Insert(Steps, require("../Steps/SplitStrings"))
    Insert(Steps, require("../Steps/AddProto"))
    Insert(Steps, require("../Steps/ProxifyLocals"))

    Insert(Steps, require("../Steps/Weird/Compression"))
    Insert(Steps, require("../Steps/Watermark"))
    Timing:Stop("Register")
end

return StepHandler
