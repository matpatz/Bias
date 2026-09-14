local AntiTamperChecks = {}
local FailureCount = 0

local function ReportFailure(CheckName: string)
	FailureCount = FailureCount + 1
	print("TAMPER DETECTED: " .. CheckName)
end

-- Bitwise XOR Check
local function RunBitwiseXorCheck()
	local FirstValue = math.random(1, 10000)
	local SecondValue = math.random(1, 10000)
	if bit32.bxor(bit32.bxor(FirstValue, SecondValue), SecondValue) ~= FirstValue then
		ReportFailure("Bitwise XOR")
	end
end

-- Bitwise Shift Check
local function RunBitwiseShiftCheck()
	local ShiftValue = math.random(0, 127)
	if bit32.rshift(bit32.lshift(ShiftValue, 1), 1) ~= ShiftValue then
		ReportFailure("Bitwise Shift")
	end
end

-- Bitwise Band Check
local function RunBitwiseBandCheck()
	local BandValue = math.random(0, 255)
	if bit32.band(BandValue, bit32.bnot(0)) ~= BandValue then
		ReportFailure("Bitwise Band")
	end
end

-- String Byte Check
local function RunStringByteCheck()
	if string.byte("A") ~= 65 then
		ReportFailure("String Byte")
	end
end

-- Nested Spawn Check
local function RunNestedSpawnCheck()
	local Thread = task.spawn(function()
	end)
	local spawn_success, _ = pcall(task.spawn, Thread)
	if spawn_success ~= true then
		ReportFailure("Nested Spawn")
	end
end

-- HTTP Get Check (should fail if accessible)
local function RunHttpGetCheck()
	local httpget = function()
		game:HttpGet("")
	end
	local http_success, HttpCallResult = pcall(httpget)
	if http_success == true then
		ReportFailure("HTTP Get")
	end
end

-- Function Hash Check
local function RunFunctionHashCheck()
	if pcall(function() return getfunctionhash end) then
		local ExpectedHash = " " .. tostring(math.random(1000, 9999)) .. " "
		local FunctionHash = getfunctionhash(function() end)
		if FunctionHash == ExpectedHash then
			ReportFailure("Function Hash")
		end
	end
end


-- Random Range Check
local function RunRandomRangeCheck()
	local RandomMinimum = math.random(1, 50)
	local RandomMaximum = math.random(100, 200)
	local RandomConstructor = Random.new
	local Rng = RandomConstructor()
	local NextInteger = Rng.NextInteger
	local RandomResult = NextInteger(Rng, RandomMinimum, RandomMaximum)
	if RandomResult < RandomMinimum or RandomResult > RandomMaximum then
		ReportFailure("Random Range")
	end
end

-- Clock Check
local function RunClockCheck()
	task.spawn(function()
		local Count1 = os.date("*t").sec
		task.wait(1)
		local Count2 = os.date("*t").sec
		local ExpectedCount = Count1 == 59 and 0 or Count1 + 1
		if Count2 ~= ExpectedCount then
			ReportFailure("Clock")
		end
	end)
end

-- Vector Check
local function RunVectorCheck()
	local VectorX = math.random(2, 100) * 2
	local VectorY = math.random(2, 100) * 2
	local VectorZ = math.random(2, 100) * 2
	local VectorSuccess, VectorResult = pcall(function()
		local VectorA = vector.create(0, 0, 0)
		local VectorB = vector.create(VectorX, VectorY, VectorZ)
		return vector.lerp(VectorA, VectorB, 0.5)
	end)
	if VectorSuccess and typeof(VectorResult) == "vector" then
		if VectorResult.x ~= VectorX / 2 or VectorResult.y ~= VectorY / 2 or VectorResult.z ~= VectorZ / 2 then
			ReportFailure("Vector")
		end
	end
end

-- Region Center Check
local function RunRegionCenterCheck()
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
		ReportFailure("Region Center")
	end
end

-- Path Control Point Check
local function RunPathControlPointCheck()
	local ControlPointSuccess, ControlPointPosition = pcall(function()
		local ControlPoint = Path2DControlPoint.new(UDim2.fromScale(0.5, 0.5))
		return ControlPoint.Position
	end)
	if ControlPointSuccess and ControlPointPosition ~= UDim2.fromScale(0.5, 0.5) then
		ReportFailure("Path Control Point")
	end
end

-- Distributed Time Check
local function RunDistributedTimeCheck()
	local DistributedTimeSuccess, DistributedTimeValue = pcall(function() 
		return workspace.DistributedGameTime 
	end)
	if DistributedTimeSuccess and typeof(DistributedTimeValue) == "number" then
		if math.abs(DistributedTimeValue - time()) > 2 then
			ReportFailure("Distributed Time")
		end
	end
end

-- Color Check
local function RunColorCheck()
	local ColorSuccess, ColorResult = pcall(function() 
		return Color3.fromRGB(255, 128, 0):ToHex() 
	end)
	if ColorSuccess and ColorResult ~= "ff8000" then
		ReportFailure("Color")
	end
end

-- Main execution
function AntiTamperChecks.Run()
	print("=== Starting Anti-Tamper Checks ===")
	
	RunBitwiseXorCheck()
	RunBitwiseShiftCheck()
	RunBitwiseBandCheck()
	RunStringByteCheck()
	RunNestedSpawnCheck()
	RunHttpGetCheck()
	RunFunctionHashCheck()
	RunRandomRangeCheck()
	RunClockCheck()
	RunVectorCheck()
	RunRegionCenterCheck()
	RunPathControlPointCheck()
	RunDistributedTimeCheck()
	RunColorCheck()
	
	print("=== Anti-Tamper Checks Complete ===")
	print("Failures Detected: " .. FailureCount)
	
	return FailureCount == 0
end

-- Run on load
AntiTamperChecks.Run()