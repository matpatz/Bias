local ModuleHandler = require("../../ModuleHandler")

local Serializer = ModuleHandler:AddModule("BastionSerializer")

local EncryptStrings = require("../../../Steps/EncryptStrings")

local bit32_bxor = bit32.bxor
local bit32_lshift = bit32.lshift
local bit32_rshift = bit32.rshift
local math_floor = math.floor
local math_min = math.min
local string_char = string.char
local table_concat = table.concat
local table_create = table.create
local table_unpack = table.unpack

-- Bastion's code stream is written to be expensive to read: the operand order
-- travels in the proto key, every field is xor-keyed per position through the
-- build's own shift amounts, and the opcode is masked per instruction. The
-- runtime pays one key derivation per field to undo exactly that.
local function DeriveOperandOrder(OpcodeKey: number): (number, number, number)
    local Selection = bit32_bxor(OpcodeKey, bit32_rshift(OpcodeKey, 11)) % 6
    if Selection == 0 then return 1, 2, 3 end
    if Selection == 1 then return 1, 3, 2 end
    if Selection == 2 then return 2, 1, 3 end
    if Selection == 3 then return 2, 3, 1 end
    if Selection == 4 then return 3, 1, 2 end
    return 3, 2, 1
end

-- The key derivations are fed the build's own shift amounts, so the arithmetic
-- that decodes one build is not the arithmetic that decodes the next one. The
-- same numbers are written into the runtime, which is what keeps both sides in
-- step without either one spelling its algorithm out in a fixed form.
local function DeriveKey(Seed: number, Position: number, Parameters: table): number
	if Seed == 0 then
		return 0
	end
	local DerivedKey = bit32_bxor(Seed, bit32_lshift(Position % 65536, 16))
	DerivedKey = bit32_bxor(DerivedKey, bit32_rshift(DerivedKey, Parameters.KeyShiftA))
	DerivedKey = bit32_bxor(DerivedKey, bit32_lshift(DerivedKey, Parameters.KeyShiftB))
	return DerivedKey % 4294967296
end

local function GenerateKeyDerivation(BuildKey: number): string
	if BuildKey == 0 then
		return "local DecryptionKey = 0"
	end
	local ByteZero, ByteOne, ByteTwo, ByteThree = BuildKey % 256, math_floor(BuildKey / 256) % 256, math_floor(BuildKey / 65536) % 256, math_floor(BuildKey / 16777216) % 256
	local Entries = { { 0, ByteZero }, { 8, ByteOne }, { 16, ByteTwo }, { 24, ByteThree } }
	for SwapIndex = 4, 2, -1 do
		local SwapTarget = math_random(1, SwapIndex)
		Entries[SwapIndex], Entries[SwapTarget] = Entries[SwapTarget], Entries[SwapIndex]
	end
	local Lines = { "local DecryptionKey = 0" }
	for _, Entry in next, Entries do
		if Entry[2] ~= 0 then
			Lines[#Lines + 1] = "DecryptionKey = bit32.bxor(DecryptionKey, bit32.lshift(" .. Entry[2] .. ", " .. Entry[1] .. "))"
		end
	end
	Lines[#Lines + 1] = "if type(DecryptionKey) ~= type(0) then DecryptionKey = 0 end"
	return table_concat(Lines, "\n")
end

local function SerializeCode(CompilerInstance: table, ProtocolNode: table): ()
	local Parameters = CompilerInstance.CipherParameters
	local InstructionCount = #ProtocolNode.Code
	local ByteValues = table_create(InstructionCount * 14)
	local ByteCount = 0
	local function AppendByte(ByteValue: number)
		ByteCount += 1
		ByteValues[ByteCount] = ByteValue
	end
	local function AppendValue(Value: number)
		Value = Value % 4294967296
		repeat
			local ByteValue = Value % 128
			Value = math_floor(Value / 128)
			if Value > 0 then
				ByteValue += 128
			end
			AppendByte(ByteValue)
		until Value == 0
	end
	local function DeriveOpcodeMask(OpcodeKey: number, InstructionIndex: number): number
		local Mask = bit32_bxor(OpcodeKey, bit32.lshift(InstructionIndex % 65536, 16))
		Mask = bit32_bxor(Mask, bit32.rshift(Mask, Parameters.MaskShiftA))
		Mask = bit32_bxor(Mask, bit32.lshift(Mask, Parameters.MaskShiftB))
		return Mask
	end
	local OperandOrderA, OperandOrderB, OperandOrderC = DeriveOperandOrder(ProtocolNode.OpcodeKey)
	local EncryptCode = CompilerInstance.VmSecurity.EncryptBytecode == true
	local FlatIndex = 0
	for InstrIndex = 1, InstructionCount do
		local Instr = ProtocolNode.Code[InstrIndex]
		for FieldIndex = 1, 4 do
			FlatIndex = FlatIndex + 1
			local SourceField = FieldIndex
			if FieldIndex == 2 then
				SourceField = OperandOrderA + 1
			elseif FieldIndex == 3 then
				SourceField = OperandOrderB + 1
			elseif FieldIndex == 4 then
				SourceField = OperandOrderC + 1
			end
			local RawValue = Instr[SourceField]
			if FieldIndex == 1 then
				RawValue = bit32.bxor(RawValue, DeriveOpcodeMask(ProtocolNode.OpcodeKey, InstrIndex))
			end
			if EncryptCode then
				RawValue = bit32_bxor(RawValue, DeriveKey(CompilerInstance.BuildKey, FlatIndex, Parameters))
			end
			AppendValue(RawValue)
		end
	end
	local Chunks = {}
	for StartIndex = 1, ByteCount, 4096 do
		local EndIndex = math_min(StartIndex + 4095, ByteCount)
		Chunks[#Chunks + 1] = string_char(table_unpack(ByteValues, StartIndex, EndIndex))
	end
	local RawCode = table_concat(Chunks)
	local EncodedCode = RawCode
	local UncompressedLength = 0
	if CompilerInstance.StringCompression then
		local CompressedCode = EncryptStrings.CompressString(RawCode)
		if #CompressedCode < #RawCode then
			EncodedCode = CompressedCode
			UncompressedLength = #RawCode
		end
	end
	CompilerInstance.CodeBlobs[ProtocolNode.Index] = EncodedCode
	local EncodedOpcodeKey = bit32.bxor(ProtocolNode.OpcodeKey, CompilerInstance.BuildKey)
	CompilerInstance.CodeMetadata[ProtocolNode.Index] = {
		InstructionCount = InstructionCount,
		EncodedOpcodeKey = EncodedOpcodeKey,
		UncompressedLength = UncompressedLength,
	}
end


Serializer.SerializeCode = SerializeCode

return Serializer