local ModuleHandler = require("../../ModuleHandler")

local Serializer = ModuleHandler:AddModule("FoxSerializer")

local math_floor = math.floor
local math_min = math.min
local string_char = string.char
local table_concat = table.concat
local table_create = table.create
local table_unpack = table.unpack

-- Fox writes the instruction stream in instruction order: one varint per field,
-- no opcode mask, no operand shuffle, no per-field key. Reading a field is one
-- varint read, which is the cheapest a packed stream can be while its values are
-- still not the literals the program was written with.
function Serializer.SerializeCode(CompilerInstance: table, ProtocolNode: table): ()
	local InstructionCount = #ProtocolNode.Code
	local ByteValues = table_create(InstructionCount * 14)
	local ByteCount = 0
	local function AppendValue(Value: number)
		Value = Value % 4294967296
		repeat
			local ByteValue = Value % 128
			Value = math_floor(Value / 128)
			if Value > 0 then
				ByteValue += 128
			end
			ByteCount += 1
			ByteValues[ByteCount] = ByteValue
		until Value == 0
	end

	for InstructionIndex = 1, InstructionCount do
		local Instruction = ProtocolNode.Code[InstructionIndex]
		AppendValue(Instruction[1])
		AppendValue(Instruction[2])
		AppendValue(Instruction[3])
		AppendValue(Instruction[4])
	end

	local Chunks = {}
	for StartIndex = 1, ByteCount, 4096 do
		local EndIndex = math_min(StartIndex + 4095, ByteCount)
		Chunks[#Chunks + 1] = string_char(table_unpack(ByteValues, StartIndex, EndIndex))
	end

	CompilerInstance.CodeBlobs[ProtocolNode.Index] = table_concat(Chunks)
	CompilerInstance.CodeMetadata[ProtocolNode.Index] = {
		InstructionCount = InstructionCount,
		EncodedOpcodeKey = ProtocolNode.OpcodeKey,
		UncompressedLength = 0,
	}
end

return Serializer
