local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local VmCompiler = ModuleHandler:GetModule("VmCompiler")
local EncryptStrings = require("./EncryptStrings")

local AntiTamper = StepHandler:AddStep("AntiTamper")

local function EncodeString(Str: string): string
	local Encoded, Len = EncryptStrings.Encode85(Str)
	return 'Decode85("' .. Encoded .. '",' .. Len .. ')'
end

function AntiTamper:apply(ast: table, pipeline: table): table
	local Config = pipeline.Config

	local CompatibleFunctions = Config.Steps.AntiTamper.CompatibleFunctions
	local InjectionMethod = Config.Steps.AntiTamper.InjectionMethod or "Plaintext"
	local UseVm = InjectionMethod == "Vm"

	local function WrapString(S: string): string
		if UseVm then
			return "[=[" .. S .. "]=]"
		else
			return EncodeString(S)
		end
	end

	local Checks = {}

	local function AddCheck(Code)
		Checks[#Checks + 1] = Code
	end

	local function RandomCorruptKey()
		return math.random(1, 2147483647)
	end

	local CorruptKey = RandomCorruptKey()
	local FirstValue = math.random(1, 10000)
	local SecondValue = math.random(1, 10000)
	AddCheck([=[local XorFirst =]=] .. FirstValue .. [=[

local XorSecond =]=] .. SecondValue .. [=[

if bit32.bxor(bit32.bxor(XorFirst, XorSecond), XorSecond) ~= XorFirst then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	local ShiftValue = math.random(0, 127)
	AddCheck([=[if bit32.rshift(bit32.lshift(]=] .. ShiftValue .. [=[, 1), 1) ~=]=] .. ShiftValue .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	local BandValue = math.random(0, 255)
	AddCheck([=[if bit32.band(]=] .. BandValue .. [=[, bit32.bnot(0)) ~=]=] .. BandValue .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[local TestTable = {}
local TableString = tostring(TestTable)
if typeof(TableString) ~= typeof([[]]) then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[local CallSuccess, CallValue = pcall(function() return 42 end)
if CallSuccess ~= true or CallValue ~= 42 then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[if string.byte(]=] .. WrapString("A") .. [=[) ~= 65 then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[if typeof(type(42)) ~= typeof([[]]) then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	local TestValue = math.random(1000, 9999)
	AddCheck([=[local CallSuccess, CallResult = pcall(function() return ]=] .. TestValue .. [=[ end)
if CallSuccess ~= true or CallResult ~=]=] .. TestValue .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	local ErrorMessage = "ErrorMessage_" .. tostring(math.random(100, 999))
local EncodedErrExpr = WrapString(" " .. ErrorMessage .. " ")
AddCheck([=[local EncodedErrValue =]=] .. EncodedErrExpr .. [=[
local CallSuccess, CallResult = pcall(error, EncodedErrValue)
if CallSuccess ~= false or CallResult ~= EncodedErrValue then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	local EncodedCheckMsg = WrapString("CheckMessage")
	local EncodedLinePattern = WrapString(":(%d+):")
	AddCheck([=[local CheckMessage =]=] .. EncodedCheckMsg .. [=[
local LinePattern =]=] .. EncodedLinePattern .. [=[
local LineNumberOne
local LineNumberTwo
local function ErrorFunctionOne()
	error(CheckMessage, 0)
end
local function ErrorFunctionTwo()
	error(CheckMessage, 0)
end
local SuccessOne, MessageOne = pcall(ErrorFunctionOne)
if not SuccessOne then
	LineNumberOne = tonumber(string.match(MessageOne, LinePattern))
end
local SuccessTwo, MessageTwo = pcall(ErrorFunctionTwo)
if not SuccessTwo then
	LineNumberTwo = tonumber(string.match(MessageTwo, LinePattern))
end
if LineNumberOne and LineNumberTwo and LineNumberOne == LineNumberTwo then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	local SourceString = tostring(math.random(10000, 99999))
	local Expected = string.match(SourceString, "(%d+)")
	local EncodedGmatchPattern = WrapString("(%d+)")
	AddCheck([=[local MatchTable = {}
for MatchWord in string.gmatch([[ ]=] .. SourceString .. [=[ ]],]=] .. EncodedGmatchPattern .. [=[) do
	MatchTable[#MatchTable + 1] = MatchWord
end
if MatchTable[1] ~= [[ ]=] .. Expected .. [=[ ]] then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[if _VERSION ~=]=] .. WrapString("Luau") .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[
	local CompiledFunction = loadstring(]=] .. WrapString("return 123") .. [=[)
	if not CompiledFunction or CompiledFunction() ~= 123 then
		DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
	end]=])

	CorruptKey = RandomCorruptKey()
	local IterationCount = math.random(3, 8)
	local ExpectedSum = 0
	local CodeParts = {}
	CodeParts[#CodeParts + 1] = "local Accumulator = 0"
	for Index = 1, IterationCount do
		local RandomValue = math.random(1, 255)
		local ShouldFail = math.random(1, 2) == 1
		if ShouldFail then
			CodeParts[#CodeParts + 1] = "local CallSuccess, DiscardedError = pcall(function() error(" .. WrapString(tostring(Index)) .. ", 0) end)\nif CallSuccess ~= false then\n\tAccumulator = Accumulator + 1\nend"
		else
			ExpectedSum = (ExpectedSum + RandomValue) % 256
			CodeParts[#CodeParts + 1] = "local CallSuccess, CallValue = pcall(function() return " .. RandomValue .. " end)\nif CallSuccess and CallValue == " .. RandomValue .. " then\n\tAccumulator = (Accumulator + " .. RandomValue .. ") % 256\nend"
		end
	end
	CodeParts[#CodeParts + 1] = "if Accumulator ~= " .. ExpectedSum .. " then\n\tDecryptionKey = bit32.bxor(DecryptionKey, " .. CorruptKey .. ")\nend"
	AddCheck(table.concat(CodeParts, "\n"))

	CorruptKey = RandomCorruptKey()
	local TestString = "x" .. tostring(math.random(100, 999))
	local ExpectedLength = #TestString
	AddCheck([=[if #]=] .. WrapString(TestString) .. [=[ ~=]=] .. ExpectedLength .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[local FirstTable = {}
local SecondTable = {}
if not rawequal(FirstTable, FirstTable) then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end
if rawequal(FirstTable, SecondTable) then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end
local MetaTable = { __index = function() return 99 end }
setmetatable(FirstTable, MetaTable)
if getmetatable(FirstTable) ~= MetaTable then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	local EncodedTypeNil = WrapString("nil")
	local EncodedTypeBool = WrapString("boolean")
	local EncodedTypeNum = WrapString("number")
	local EncodedTypeStr = WrapString("string")
	local EncodedTypeFunc = WrapString("function")
	local EncodedTestVal = WrapString("s")
	AddCheck([=[local TypeChecks = { { nil,]=] .. EncodedTypeNil .. [=[ }, { true,]=] .. EncodedTypeBool .. [=[ }, { 42,]=] .. EncodedTypeNum .. [=[ }, {]=] .. EncodedTestVal .. [=[,]=] .. EncodedTypeStr .. [=[ }, { function() end,]=] .. EncodedTypeFunc .. [=[ }, {}, {} }
local AllPassed = true
for DiscardedIndex, CurrentEntry in next, TypeChecks do
	if typeof(CurrentEntry[1]) ~= CurrentEntry[2] then
		AllPassed = false
		break
	end
end
if not AllPassed then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[local NestedSpawnSuccess, NestedSpawnResult = pcall(task.spawn, task.spawn(function() end))
if NestedSpawnSuccess ~= true then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[local HttpGet = function()
	game:HttpGet("")
end
local HttpCallSuccess, HttpCallResult = pcall(HttpGet)
if HttpCallSuccess == true then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	if CompatibleFunctions.getfunctionhash then
		local Empty = Config.DeveloperSettings.ExpectedFunctionHashes.Empty
		local ExpectedHash = " " .. tostring(Empty) .. " "
		CorruptKey = RandomCorruptKey()
		AddCheck([=[local FunctionHash = getfunctionhash(function() end)
if FunctionHash ==]=] .. WrapString(ExpectedHash) .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])
	end

	if CompatibleFunctions.newlclosure and CompatibleFunctions.getfunctionhash then
		local RandomString = "Hey" .. tostring(math.random(100, 999))
		local FullRandomStr = " " .. RandomString .. " "
		CorruptKey = RandomCorruptKey()
		AddCheck([=[local NewClosure = newlclosure(print,]=] .. WrapString(FullRandomStr) .. [=[)
local FirstHash = getfunctionhash(NewClosure)
local SecondHash = getfunctionhash(NewClosure)
if FirstHash == SecondHash then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])
	end

	CorruptKey = RandomCorruptKey()
	local TestGlobalName = "_G" .. tostring(math.random(10000, 99999))
	local TestGlobalValue = math.random(1, 2147483647)
	AddCheck([=[do
	local Env = getfenv()
	if type(Env) ~= typeof({}) then
		DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
	else
		rawset(Env,]=] .. WrapString(TestGlobalName) .. [=[,]=] .. TestGlobalValue .. [=[)
		if Env[]=] .. WrapString(TestGlobalName) .. [=[] ~=]=] .. TestGlobalValue .. [=[ then
			DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
		end
		rawset(Env,]=] .. WrapString(TestGlobalName) .. [=[, nil)
	end
	end]=])

	CorruptKey = RandomCorruptKey()
	local RandomMinimum = math.random(1, 50)
	local RandomMaximum = math.random(100, 200)
	AddCheck([=[local Rng = Random.new()
local RandomResult = Rng:NextInteger(]=] .. RandomMinimum .. [=[,]=] .. RandomMaximum .. [=[)
if RandomResult <]=] .. RandomMinimum .. [=[ or RandomResult >]=] .. RandomMaximum .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	CorruptKey = RandomCorruptKey()
	AddCheck([=[task.spawn(function()
	local Count1 = os.date("*t").sec
	task.wait(1)
	local Count2 = os.date("*t").sec
	local ExpectedCount = Count1 == 59 and 0 or Count1 + 1
	if Count2 ~= ExpectedCount then
		DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
	end
end)]=])

	CorruptKey = RandomCorruptKey()
	local VectorX = math.random(2, 100) * 2
	local VectorY = math.random(2, 100) * 2
	local VectorZ = math.random(2, 100) * 2
	AddCheck([=[local VectorSuccess, VectorResult = pcall(function()
	local VectorA = vector.create(0, 0, 0)
	local VectorB = vector.create(]=] .. VectorX .. [=[,]=] .. VectorY .. [=[,]=] .. VectorZ .. [=[)
	return vector.lerp(VectorA, VectorB, 0.5)
end)
if VectorSuccess and typeof(VectorResult) == "vector" and (VectorResult.x ~=]=] .. (VectorX / 2) .. [=[ or VectorResult.y ~=]=] .. (VectorY / 2) .. [=[ or VectorResult.z ~=]=] .. (VectorZ / 2) .. [=[) then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

	if not Config.Debug.LuneCompatibility then
		CorruptKey = RandomCorruptKey()
		AddCheck([=[local DistributedTimeSuccess, DistributedTimeValue = pcall(function() return workspace.DistributedGameTime end)
if DistributedTimeSuccess and typeof(DistributedTimeValue) == "number" and math.abs(DistributedTimeValue - time()) > 2 then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])

		CorruptKey = RandomCorruptKey()
		AddCheck([=[local ColorSuccess, ColorResult = pcall(function() return Color3.fromRGB(255, 128, 0):ToHex() end)
if ColorSuccess and ColorResult ~=]=] .. WrapString("ff8000") .. [=[ then
	DecryptionKey = bit32.bxor(DecryptionKey,]=] .. CorruptKey .. [=[)
end]=])
	end

	local AllChecks = table.concat(Checks, "\n")

	if UseVm then
		local Vmify = require("./Vmify")
		Vmify:inject(AllChecks)
	else
		VmCompiler.ExtraEnvChecks[#VmCompiler.ExtraEnvChecks + 1] = AllChecks
	end

	return ast
end

return AntiTamper
