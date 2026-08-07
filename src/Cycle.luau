local Fs, Luau, ModuleHandler = require("@lune/fs"), require("@lune/luau"), require("./Modules/ModuleHandler")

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

local Timing, FileHandler = ModuleHandler:GetModule("Timing"), ModuleHandler:GetModule("FileHandler")

local Cli = require("./cli")

local Output, ObfuscationTime = Cli[1], Cli[2]
Timing:Start("runtime", true)

local Ok, Error = pcall(FileHandler:RunFile(Output))
if not Ok then
	warn(Error)
end

local RunTime = Timing:Stop("runtime")
