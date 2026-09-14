local Fs = require("@lune/fs")
local Luau = require("@lune/luau")
local ModuleHandler = require("./Modules/ModuleHandler")

require("./Modules/Timing")
require("./Modules/Logger")
require("./Modules/Config")
require("./Modules/FileHandler")
require("./Modules/Parser")
require("./Modules/StepHandler")
require("./Modules/VmCompiler/Scope")
require("./Modules/VmCompiler/Proto")
require("./Modules/VmCompiler/Opcodes")
require("./Modules/VmCompiler/Compiler")
require("./Modules/VmCompiler/Main")

local Timing = ModuleHandler:GetModule("Timing")
local FileHandler = ModuleHandler:GetModule("FileHandler")

local Cli = require("./cli")

local Output = Cli[1]
local ObfuscationTime = Cli[2]
Timing:Start("runtime", true)

local Ok, Error = pcall(FileHandler:RunFile(Output))
if not Ok then
	warn(Error)
end

local RunTime = Timing:Stop("runtime")
