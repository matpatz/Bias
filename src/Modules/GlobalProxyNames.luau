local ModuleHandler = require("./ModuleHandler")
local GlobalProxyNames = ModuleHandler:AddModule("GlobalProxyNames")

GlobalProxyNames.Names = {
    "typeof",
    "rawequal",
    "tostring",
    "error",
    "pcall",
    "setmetatable",
    "tonumber",
    "unpack",
    "type",
    "pairs",
    "next",
    "getmetatable",
    "rawget",
    "loadstring",
    "_VERSION",
    "newproxy",
    "setfenv",
    "rawset",
}

for NameIndex = 1, #GlobalProxyNames.Names do
    local Name = GlobalProxyNames.Names[NameIndex]
    GlobalProxyNames[Name] = true
end

return GlobalProxyNames
