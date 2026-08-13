local ModuleHandler = require("./ModuleHandler")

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

    local Timing = ModuleHandler:GetModule("Timing")
    Timing:Start(Name, true)
    local Applied, EndTime = Step:apply(ast, pipeline), Timing:Stop(Name)

    return Applied or ast
end

function StepHandler:CreateDefaultSteps(): {any}
	local Steps = {}
    Timing:Start("Register", true)
    Insert(Steps, require("../Steps/Macros"))
    Insert(Steps, require("../Steps/AddVararg"))
    Insert(Steps, require("../Steps/FunctionInliner"))
    Insert(Steps, require("../Steps/ControlFlowScrambling"))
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
    return Steps
end

return StepHandler
