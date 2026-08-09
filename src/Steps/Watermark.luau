local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local Watermark = StepHandler:AddStep("Watermark")
local table_insert = table.insert

function Watermark:apply(ast: table, pipeline: table): table
    local DeveloperSettings = pipeline.Config.DeveloperSettings
    local WatermarkText = DeveloperSettings and DeveloperSettings.Watermark
    if not WatermarkText then
        error("Watermark: no watermark configured in DeveloperSettings.Watermark")
    end

    table_insert(ast.comments, {
        type = "Comment",
        raw = WatermarkText,
        isWatermark = true,
    })
    return ast
end

return Watermark
