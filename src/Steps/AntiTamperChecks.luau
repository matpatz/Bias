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
		return [=[
local XorFirst = ]=] .. FirstValue .. "\n" .. [=[local XorSecond = ]=] .. SecondValue .. "\n" .. [=[if bit32.bxor(bit32.bxor(XorFirst, XorSecond), XorSecond) ~= XorFirst then
	%%FAILURE%%
end]=]
	end)
end

local function BuildBitwiseShiftCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local ShiftValue = math.random(0, 127)
		return [=[
if bit32.rshift(bit32.lshift(]=] .. ShiftValue .. [=[, 1), 1) ~= ]=] .. ShiftValue .. [=[ then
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

local function BuildStringByteCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[
if string.byte(]=] .. Context.WrapString("A") .. [=[) ~= 65 then
	%%FAILURE%%
end]=]
	end)
end

local function BuildNestedSpawnCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[
local Thread = task.spawn(function()
end)
local spawn_success, _ = pcall(task.spawn, Thread)
if spawn_success ~= true then
	%%FAILURE%%
end]=]
	end)
end

local function BuildHttpGetCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[
local httpget = function()
	game:HttpGet("")
end
local http_success, HttpCallResult = pcall(httpget)
if http_success == true then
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
			return [=[
local NewClosure = newlclosure(print, ]=] .. Context.WrapString(FullRandomString) .. [=[)
local FirstHash = getfunctionhash(NewClosure)
local SecondHash = getfunctionhash(NewClosure)
if FirstHash == SecondHash then
	%%FAILURE%%
end]=]
		end)
	end
end

local function BuildRandomRangeCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local RandomMinimum = math.random(1, 50)
		local RandomMaximum = math.random(100, 200)
		return [=[
local RandomConstructor = Random.new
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
		return [=[
task.spawn(function()
	local Count1 = os.date("*t").sec
	task.wait(1)
	local Count2 = os.date("*t").sec
	local ExpectedCount = Count1 == 59 and 0 or Count1 + 1
	if Count2 ~= ExpectedCount then
		%%FAILURE%%
	end
end)
]=]
	end)
end

local function BuildVectorCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		local VectorX = math.random(2, 100) * 2
		local VectorY = math.random(2, 100) * 2
		local VectorZ = math.random(2, 100) * 2
		return [=[
local VectorSuccess, VectorResult = pcall(function()
	local VectorA = vector.create(0, 0, 0)
	local VectorB = vector.create(]=] .. VectorX .. [=[,]=] .. VectorY .. [=[,]=] .. VectorZ .. [=[)
	return vector.lerp(VectorA, VectorB, 0.5)
end)
if VectorSuccess and typeof(VectorResult) == "vector" and (VectorResult.x ~=]=] .. (VectorX / 2) .. [=[ or VectorResult.y ~=]=] .. (VectorY / 2) .. [=[ or VectorResult.z ~=]=] .. (VectorZ / 2) .. [=[) then
	%%FAILURE%%
end
]=]
	end)
end

local function BuildRegionCenterCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[
local RegionSuccess, RegionCenter = pcall(function()
	local Region = Region3int16.new(Vector3int16.new(0, 0, -3), Vector3int16.new(4, 4, 4))
	local Center = Vector3.new(
		(Region.Max.X + Region.Min.X) / 2,
		(Region.Max.Y + Region.Min.Y) / 2,
		(Region.Max.Z + Region.Min.Z) / 2
	)
	return Center
end)
if RegionSuccess and RegionCenter ~= Vector3.new(2, 2, 0.5) then
	%%FAILURE%%
end
]=]
	end)
end

local function BuildPathControlPointCheck(Context: CheckContext): ()
	Context.AddCheck(function(): string
		return [=[
local ControlPointSuccess, ControlPointPosition = pcall(function()
	local ControlPoint = Path2DControlPoint.new(UDim2.fromScale(0.5, 0.5))
	return ControlPoint.Position
end)
if ControlPointSuccess and ControlPointPosition ~= UDim2.fromScale(0.5, 0.5) then
	%%FAILURE%%
end
]=]
	end)
end

local function BuildDistributedTimeCheck(Context: CheckContext, CompatibleFunctions: table, ExpectedFunctionHash: string, LuneCompatibility: boolean): ()
	if not LuneCompatibility then
		Context.AddCheck(function(): string
			return [=[
local DistributedTimeSuccess, DistributedTimeValue = pcall(function() return workspace.DistributedGameTime end)
if DistributedTimeSuccess and typeof(DistributedTimeValue) == "number" and math.abs(DistributedTimeValue - time()) > 2 then
	%%FAILURE%%
end]=]
		end)
	end
end

local function BuildColorCheck(Context: CheckContext, CompatibleFunctions: table, ExpectedFunctionHash: string, LuneCompatibility: boolean): ()
	if not LuneCompatibility then
		Context.AddCheck(function(): string
			return [=[
local ColorSuccess, ColorResult = pcall(function() return Color3.fromRGB(255, 128, 0):ToHex() end)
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
	RegisterCheck("String byte", BuildStringByteCheck),
	RegisterCheck("Nested spawn", BuildNestedSpawnCheck),
	RegisterCheck("HTTP get", BuildHttpGetCheck),
	RegisterCheck("Function hash", BuildFunctionHashCheck),
	RegisterCheck("New closure hash", BuildNewClosureHashCheck),
	RegisterCheck("Random range", BuildRandomRangeCheck),
	RegisterCheck("Clock", BuildClockCheck),
	RegisterCheck("Vector", BuildVectorCheck),
	RegisterCheck("Region center", BuildRegionCenterCheck),
	RegisterCheck("Path control point", BuildPathControlPointCheck),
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
