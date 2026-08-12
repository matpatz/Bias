type SourceBuilder = () -> string
type CheckContext = {
	WrapString: (StringValue: string) -> string,
	AddCheck: (BuildSource: SourceBuilder) -> (),
}
type CheckBuilder = (Context: CheckContext, CompatibleFunctions: table, ExpectedFunctionHash: string, LuneCompatibility: boolean) -> ()
type RegisteredCheck = {
	Name: string,
	Build: CheckBuilder,
}

local AntiTamperChecks = {}

local function RegisterCheck(Name: string, Build: CheckBuilder): RegisteredCheck
	return {
		Name = Name,
		Build = Build,
	}
end

local function BuildBitwiseXorCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local FirstValue = math.random(1, 10000)
		local SecondValue = math.random(1, 10000)
		return [=[local XorFirst = ]=] .. FirstValue .. "\n" .. [=[local XorSecond = ]=] .. SecondValue .. "\n" .. [=[if bit32.bxor(bit32.bxor(XorFirst, XorSecond), XorSecond) ~= XorFirst then
	%%FAILURE%%
end]=]
	end)
end

local function BuildBitwiseShiftCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local ShiftValue = math.random(0, 127)
		return [=[if bit32.rshift(bit32.lshift(]=] .. ShiftValue .. [=[, 1), 1) ~= ]=] .. ShiftValue .. [=[ then
	%%FAILURE%%
end]=]
	end)
end

local function BuildBitwiseBandCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local BandValue = math.random(0, 255)
		return [=[if bit32.band(]=] .. BandValue .. [=[, bit32.bnot(0)) ~= ]=] .. BandValue .. [=[ then
	%%FAILURE%%
end]=]
	end)
end

local function BuildTableStringCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[local TestTable = {}
local TableString = tostring(TestTable)
if typeof(TableString) ~= typeof([[]]) then
	%%FAILURE%%
end]=]
	end)
end

local function BuildPcallReturnCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[local CallSuccess, CallValue = pcall(function() return 42 end)
if CallSuccess ~= true or CallValue ~= 42 then
	%%FAILURE%%
end]=]
	end)
end

local function BuildStringByteCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[if string.byte(]=] .. Context.WrapString("A") .. [=[) ~= 65 then
	%%FAILURE%%
end]=]
	end)
end

local function BuildTypeFunctionCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[if typeof(type(42)) ~= typeof([[]]) then
	%%FAILURE%%
end]=]
	end)
end

local function BuildRandomPcallCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local TestValue = math.random(1000, 9999)
		return [=[local CallSuccess, CallResult = pcall(function() return ]=] .. TestValue .. [=[ end)
if CallSuccess ~= true or CallResult ~= ]=] .. TestValue .. [=[ then
	%%FAILURE%%
end]=]
	end)
end

local function BuildErrorMessageCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local ErrorMessage = "ErrorMessage_" .. tostring(math.random(100, 999))
		local EncodedError = Context.WrapString(" " .. ErrorMessage .. " ")
		return [=[local EncodedErrorValue = ]=] .. EncodedError .. "\n" .. [=[local CallSuccess, CallResult = pcall(error, EncodedErrorValue)
if CallSuccess ~= false or CallResult ~= EncodedErrorValue then
	%%FAILURE%%
end]=]
	end)
end

local function BuildErrorLineCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local EncodedCheckMessage = Context.WrapString("CheckMessage")
		local EncodedLinePattern = Context.WrapString(":(%d+):")
		return [=[local CheckMessage = ]=] .. EncodedCheckMessage .. "\n" .. [=[local LinePattern = ]=] .. EncodedLinePattern .. "\n" .. [=[local LineNumberOne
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
	%%FAILURE%%
end]=]
	end)
end

local function BuildGmatchCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local SourceString = tostring(math.random(10000, 99999))
		local Expected = string.match(SourceString, "(%d+)")
		local EncodedPattern = Context.WrapString("(%d+)")
		return [=[local MatchTable = {}
for MatchWord in string.gmatch([[ ]=] .. SourceString .. [=[ ]], ]=] .. EncodedPattern .. [=[) do
	MatchTable[#MatchTable + 1] = MatchWord
end
if MatchTable[1] ~= [[]=] .. Expected .. [=[]] then
	%%FAILURE%%
end]=]
	end)
end

local function BuildPcallSequenceCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local IterationCount = math.random(3, 8)
		local ExpectedSum = 0
		local CodeParts = { "local Accumulator = 0" }
		for Index = 1, IterationCount do
			local RandomValue = math.random(1, 255)
			local ShouldFail = math.random(1, 2) == 1
			if ShouldFail then
				CodeParts[#CodeParts + 1] = "local CallSuccess, DiscardedError = pcall(function() error(" .. Context.WrapString(tostring(Index)) .. ", 0) end)\nif CallSuccess ~= false then\n\tAccumulator = Accumulator + 1\nend"
			else
				ExpectedSum = (ExpectedSum + RandomValue) % 256
				CodeParts[#CodeParts + 1] = "local CallSuccess, CallValue = pcall(function() return " .. RandomValue .. " end)\nif CallSuccess and CallValue == " .. RandomValue .. " then\n\tAccumulator = (Accumulator + " .. RandomValue .. ") % 256\nend"
			end
		end
		CodeParts[#CodeParts + 1] = "if Accumulator ~= " .. ExpectedSum .. " then\n\t%%FAILURE%%\nend"
		return table.concat(CodeParts, "\n")
	end)
end

local function BuildStringLengthCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local TestString = "x" .. tostring(math.random(100, 999))
		return [=[if #]=] .. Context.WrapString(TestString) .. [=[ ~= ]=] .. #TestString .. [=[ then
	%%FAILURE%%
end]=]
	end)
end

local function BuildRawEqualityCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[local FirstTable = {}
local SecondTable = {}
if not rawequal(FirstTable, FirstTable) then
	%%FAILURE%%
end
if rawequal(FirstTable, SecondTable) then
	%%FAILURE%%
end
local MetaTable = { __index = function() return 99 end }
setmetatable(FirstTable, MetaTable)
if getmetatable(FirstTable) ~= MetaTable then
	%%FAILURE%%
end]=]
	end)
end

local function BuildTypeTableCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local TypeNil = Context.WrapString("nil")
		local TypeBoolean = Context.WrapString("boolean")
		local TypeNumber = Context.WrapString("number")
		local TypeString = Context.WrapString("string")
		local TypeFunction = Context.WrapString("function")
		local TypeTable = Context.WrapString("table")
		local TestString = Context.WrapString("s")
		return [=[local TypeChecks = { { nil,]=] .. TypeNil .. [=[ }, { true,]=] .. TypeBoolean .. [=[ }, { 42,]=] .. TypeNumber .. [=[ }, {]=] .. TestString .. [=[,]=] .. TypeString .. [=[ }, { function() end,]=] .. TypeFunction .. [=[ }, { {},]=] .. TypeTable .. [=[ } }
local AllPassed = true
for DiscardedIndex, CurrentEntry in next, TypeChecks do
	if typeof(CurrentEntry[1]) ~= CurrentEntry[2] then
		AllPassed = false
		break
	end
end
if not AllPassed then
	%%FAILURE%%
end]=]
	end)
end

local function BuildNestedSpawnCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[local Spawn = task.spawn
local SpawnedThread = Spawn(function() end)
local NestedSpawnSuccess, NestedSpawnResult = pcall(Spawn, SpawnedThread)
if NestedSpawnSuccess ~= true then
	%%FAILURE%%
end]=]
	end)
end

local function BuildHttpGetCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[local HttpGet = function()
	game:HttpGet("")
end
local HttpCallSuccess, HttpCallResult = pcall(HttpGet)
if HttpCallSuccess == true then
	%%FAILURE%%
end]=]
	end)
end

local function BuildFunctionHashCheck(Context: CheckContext, CompatibleFunctions: table, ExpectedFunctionHash: string): ()
	if CompatibleFunctions.getfunctionhash then
		local ExpectedHash = " " .. ExpectedFunctionHash .. " "
		Context.AddCheck(function(): string
			return [=[local FunctionHash = getfunctionhash(function() end)
if FunctionHash == ]=] .. Context.WrapString(ExpectedHash) .. [=[ then
	%%FAILURE%%
end]=]
		end)
	end
end

local function BuildNewClosureHashCheck(Context: CheckContext, CompatibleFunctions: table): ()
	if CompatibleFunctions.newlclosure and CompatibleFunctions.getfunctionhash then
		local RandomString = "Hey" .. tostring(math.random(100, 999))
		local FullRandomString = " " .. RandomString .. " "
		Context.AddCheck(function(): string
			return [=[local NewClosure = newlclosure(print, ]=] .. Context.WrapString(FullRandomString) .. [=[)
local FirstHash = getfunctionhash(NewClosure)
local SecondHash = getfunctionhash(NewClosure)
if FirstHash == SecondHash then
	%%FAILURE%%
end]=]
		end)
	end
end

local function BuildEnvironmentCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local TestGlobalName = "_G" .. tostring(math.random(10000, 99999))
		local TestGlobalValue = math.random(1, 2147483647)
		return "do\n"
			.. "local Env = getfenv()\n"
			.. "local GlobalKey = " .. Context.WrapString(TestGlobalName) .. "\n"
			.. "if type(Env) ~= typeof({}) then\n"
			.. "\t%%FAILURE%%\n"
			.. "else\n"
			.. "\tEnv[GlobalKey] = " .. TestGlobalValue .. "\n"
			.. "\tif Env[GlobalKey] ~= " .. TestGlobalValue .. " then\n"
			.. "\t\t%%FAILURE%%\n"
			.. "\tend\n"
			.. "\tEnv[GlobalKey] = nil\n"
			.. "end\n"
			.. "end"
	end)
end

local function BuildRandomRangeCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local RandomMinimum = math.random(1, 50)
		local RandomMaximum = math.random(100, 200)
		return [=[local RandomConstructor = Random.new
local Rng = RandomConstructor()
local NextInteger = Rng.NextInteger
local RandomResult = NextInteger(Rng,]=] .. RandomMinimum .. [=[,]=] .. RandomMaximum .. [=[)
if RandomResult <]=] .. RandomMinimum .. [=[ or RandomResult >]=] .. RandomMaximum .. [=[ then
	%%FAILURE%%
end]=]
	end)
end

local function BuildClockCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[task.spawn(function()
	local Count1 = os.date("*t").sec
	task.wait(1)
	local Count2 = os.date("*t").sec
	local ExpectedCount = Count1 == 59 and 0 or Count1 + 1
	if Count2 ~= ExpectedCount then
		%%FAILURE%%
	end
end)]=]
	end)
end

local function BuildVectorCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local VectorX = math.random(2, 100) * 2
		local VectorY = math.random(2, 100) * 2
		local VectorZ = math.random(2, 100) * 2
		return [=[local VectorSuccess, VectorResult = pcall(function()
	local VectorA = vector.create(0, 0, 0)
	local VectorB = vector.create(]=] .. VectorX .. [=[,]=] .. VectorY .. [=[,]=] .. VectorZ .. [=[)
	return vector.lerp(VectorA, VectorB, 0.5)
end)
if VectorSuccess and typeof(VectorResult) == "vector" and (VectorResult.x ~=]=] .. (VectorX / 2) .. [=[ or VectorResult.y ~=]=] .. (VectorY / 2) .. [=[ or VectorResult.z ~=]=] .. (VectorZ / 2) .. [=[) then
	%%FAILURE%%
end]=]
	end)
end

local function BuildDistributedTimeCheck(Context: CheckContext, CompatibleFunctions: table, ExpectedFunctionHash: string, LuneCompatibility: boolean): ()
	if not LuneCompatibility then
		Context.AddCheck(function(): string
			return [=[local DistributedTimeSuccess, DistributedTimeValue = pcall(function() return workspace.DistributedGameTime end)
if DistributedTimeSuccess and typeof(DistributedTimeValue) == "number" and math.abs(DistributedTimeValue - time()) > 2 then
	%%FAILURE%%
end]=]
		end)
	end
end

local function BuildColorCheck(Context: CheckContext, CompatibleFunctions: table, ExpectedFunctionHash: string, LuneCompatibility: boolean): ()
	if not LuneCompatibility then
		Context.AddCheck(function(): string
			return [=[local ColorSuccess, ColorResult = pcall(function() return Color3.fromRGB(255, 128, 0):ToHex() end)
if ColorSuccess and ColorResult ~= ]=] .. Context.WrapString("ff8000") .. [=[ then
	%%FAILURE%%
end]=]
		end)
	end
end

-- Add a builder above and register it here to introduce another probe.
local RegisteredChecks: {RegisteredCheck} = {
	RegisterCheck("Bitwise XOR", BuildBitwiseXorCheck),
	RegisterCheck("Bitwise shift", BuildBitwiseShiftCheck),
	RegisterCheck("Bitwise band", BuildBitwiseBandCheck),
	RegisterCheck("Table stringification", BuildTableStringCheck),
	RegisterCheck("Protected call return", BuildPcallReturnCheck),
	RegisterCheck("String byte", BuildStringByteCheck),
	RegisterCheck("Type function", BuildTypeFunctionCheck),
	RegisterCheck("Random protected call", BuildRandomPcallCheck),
	RegisterCheck("Error message", BuildErrorMessageCheck),
	RegisterCheck("Error line", BuildErrorLineCheck),
	RegisterCheck("Gmatch", BuildGmatchCheck),
	RegisterCheck("Protected call sequence", BuildPcallSequenceCheck),
	RegisterCheck("String length", BuildStringLengthCheck),
	RegisterCheck("Raw equality", BuildRawEqualityCheck),
	RegisterCheck("Type table", BuildTypeTableCheck),
	RegisterCheck("Nested spawn", BuildNestedSpawnCheck),
	RegisterCheck("HTTP get", BuildHttpGetCheck),
	RegisterCheck("Function hash", BuildFunctionHashCheck),
	RegisterCheck("New closure hash", BuildNewClosureHashCheck),
	RegisterCheck("Environment", BuildEnvironmentCheck),
	RegisterCheck("Random range", BuildRandomRangeCheck),
	RegisterCheck("Clock", BuildClockCheck),
	RegisterCheck("Vector", BuildVectorCheck),
	RegisterCheck("Distributed time", BuildDistributedTimeCheck),
	RegisterCheck("Color", BuildColorCheck),
}

function AntiTamperChecks.Build(Context: CheckContext, CompatibleFunctions: table, ExpectedFunctionHash: string, LuneCompatibility: boolean): ()
	for CheckIndex = 1, #RegisteredChecks do
		local Registered = RegisteredChecks[CheckIndex]
		Registered.Build(Context, CompatibleFunctions, ExpectedFunctionHash, LuneCompatibility)
	end
end

return AntiTamperChecks
