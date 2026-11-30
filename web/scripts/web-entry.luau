-- Web entry for the Bias bundle: registers the modules that Main.luau expects to
-- exist (mirroring cli.luau's setup) but only pulls in the obfuscation path.
require("../../src/Modules/Timing")
require("../../src/Modules/Logger")
require("../../src/Modules/Config")
require("../../src/Modules/Parser")
require("../../src/Modules/StepHandler")
require("../../src/Modules/VmCompiler/Scope")
require("../../src/Modules/VmCompiler/Proto")
require("../../src/Modules/VmCompiler/Opcodes")
require("../../src/Modules/VmCompiler/Compiler")
require("../../src/Modules/VmCompiler/Main")
-- Preload all steps so any load-time initialization (e.g. EncryptStrings seeding
-- math.randomseed(os.clock())) happens before the caller applies a user seed.
require("../../src/Steps/Macros")
require("../../src/Steps/AddVararg")
require("../../src/Steps/FunctionInliner")
require("../../src/Steps/ControlFlow/Scrambling")
require("../../src/Steps/ControlFlow/Flattening")
require("../../src/Steps/ToExpression/Arithmetic")
require("../../src/Steps/AntiTamper/main")
require("../../src/Steps/ToExpression/Numbers")
require("../../src/Steps/ToExpression/Bool")
require("../../src/Steps/PadPayload")
require("../../src/Steps/PromptInjection")
require("../../src/Steps/Vmify/main")
require("../../src/Steps/EncryptStrings")
require("../../src/Steps/ConstantArray")
require("../../src/Steps/SplitStrings")
require("../../src/Steps/AddProto")
require("../../src/Steps/ProxifyLocals")
require("../../src/Steps/Weird/Compression")
require("../../src/Steps/Watermark")
local ModuleHandler = require("../../src/Modules/ModuleHandler")
local Config = ModuleHandler:GetModule("Config")
local Obfuscator = require("../../src/Main")

-- The bundle only ever builds output for Roblox, so the repo's Lune
-- compatibility mode is wrong here: it hands the VM os.clock instead of the
-- Roblox clock and drops the probes that need game/workspace/Color3, which
-- leaves web output less armed than a local run of the same source. Config.json
-- still ships it as true for `lune run src/Cycle` and the test suite, which run
-- the generated script in Lune.
Config:GetConfig("Default").Debug.LuneCompatibility = false

Obfuscator.Config = Config
return Obfuscator
