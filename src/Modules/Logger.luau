local ModuleHandler = require("./ModuleHandler")

local Logger = ModuleHandler:AddModule("Logger")
local Config -- = ModuleHandler:GetModule("Config")

local Original = print; print = function(...)
    Config = ModuleHandler:GetModule("Config")
    if Config and Config:Get("Debug/ConsoleOutput") then
        Original(...)
    end
end

function Logger:Info(...: any)
    print("[INFO]:", ...)
end

function Logger:Timer(...: any)
    print("[TIMER]:", ...)
end

function Logger:Error(...: any)
    print("[ERROR]:", ...)
end

function Logger:Ignore(ShouldIgnore: boolean)
    if ShouldIgnore then
        print = Original
    end
end

return Logger
