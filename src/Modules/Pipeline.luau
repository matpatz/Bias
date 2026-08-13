local ModuleHandler = require("./ModuleHandler")

local Pipeline = ModuleHandler:AddModule("Pipeline")
local StepHandler = require("./StepHandler")
local table_insert = table.insert
Pipeline.__index = Pipeline

function Pipeline:New(UserConfig: table): table
    return setmetatable({
        Config = UserConfig,
        Steps = {},
        Tables = {},
        Macros = {},
    }, self)
end

function Pipeline:AddStep(Step: table): ()
    table_insert(self.Steps, Step)
end

function Pipeline:LoadDefaultSteps(): ()
    for _, Step in ipairs(StepHandler:CreateDefaultSteps()) do
        self:AddStep(Step)
    end
end

function Pipeline:ResetSteps(): ()
    self.Steps = {}
end

function Pipeline:GetSteps(): {any}
    return self.Steps
end

function Pipeline:Apply(Ast: table): table
    for _, Step in ipairs(self.Steps) do
        Ast = StepHandler:ApplyStep(Step, Ast, self)
    end
    return Ast
end

return Pipeline
