local ModuleHandler = require("../ModuleHandler")

local Payload = ModuleHandler:AddModule("Payload")

local EncryptStrings = require("../../Steps/EncryptStrings")

local bit32_bxor = bit32.bxor
local bit32_lshift = bit32.lshift
local bit32_rshift = bit32.rshift
local math_ceil = math.ceil
local math_floor = math.floor
local math_min = math.min
local math_random = math.random
local string_byte = string.byte
local string_char = string.char
local string_sub = string.sub
local table_concat = table.concat
local table_create = table.create
local table_unpack = table.unpack

-- The payload is the one thing both VMs agree on: a single length-prefixed blob
-- holding every proto (code blob, number pool, string pool, upvalues, subprotos,
-- header fields). The format lives here so a format change is made once; the
-- cipher that protects it is supplied by the profile, because that is exactly
-- where the profiles differ.
local function AppendPayloadValue(Bytes: {string}, Value: number)
	Value = math_floor(Value) % 4294967296
	repeat
		local ByteValue = Value % 128
		Value = math_floor(Value / 128)
		if Value > 0 then
			ByteValue += 128
		end
		Bytes[#Bytes + 1] = string_char(ByteValue)
	until Value == 0
end

local function AppendPayloadString(Bytes: {string}, Value: string)
	AppendPayloadValue(Bytes, #Value)
	Bytes[#Bytes + 1] = Value
end

-- Constant pools are masked with the low four bytes of the proto key, repeated.
-- The decoder's cheapest readable lever used to be "xor every byte with the one
-- byte at index 0 of the key", which is a 256-way brute force per proto.
local function MaskBytes(Plain: string, Key: number): string
	local First = Key % 256
	local Second = math_floor(Key / 256) % 256
	local Third = math_floor(Key / 65536) % 256
	local Fourth = math_floor(Key / 16777216) % 256
	local Mask = { First, Second, Third, Fourth }
	local Output = table_create(#Plain)
	for Position = 1, #Plain do
		Output[Position] = string_char(bit32_bxor(string_byte(Plain, Position), Mask[(Position - 1) % 4 + 1]))
	end
	return table_concat(Output)
end

-- The string pool leaves the payload as one length-prefixed blob: the count sits
-- at the front, then each string's length and bytes, all under one mask. The
-- separate lengths list that used to travel beside it told a reader exactly
-- where every constant started, which is how the constants were sliced out.
local function SerializeStringData(Values: {string}, StringKey: number): string
	local Bytes = {}
	AppendPayloadValue(Bytes, #Values)
	for _, Value in next, Values do
		AppendPayloadValue(Bytes, #Value)
		Bytes[#Bytes + 1] = Value
	end
	return MaskBytes(table_concat(Bytes), StringKey)
end

local function ProtectPayload(Payload: string, PayloadKey: number, Parameters: table): string
	local ProtectedValues = table_create(#Payload)
	local State = PayloadKey
	for Position = 1, #Payload do
		State = bit32_bxor(State, bit32_lshift(Position % 65536, 16))
		State = bit32_bxor(State, bit32_rshift(State, Parameters.PayloadShiftA))
		State = bit32_bxor(State, bit32_lshift(State, Parameters.PayloadShiftB)) % 4294967296
		local Mask = bit32_bxor(PayloadKey, State) % 256
		ProtectedValues[Position] = bit32_bxor(string_byte(Payload, Position), Mask)
	end
	local Chunks = {}
	for StartIndex = 1, #Payload, 4096 do
		local EndIndex = math_min(StartIndex + 4095, #Payload)
		Chunks[#Chunks + 1] = string_char(table_unpack(ProtectedValues, StartIndex, EndIndex))
	end
	return table_concat(Chunks)
end

-- The encoded payload is written as short pieces pulled back out of a table, so
-- the output never holds it as one literal. Two things a static decoder leans on
-- are removed: the pieces are deliberately kept below the size a blob scanner
-- treats as a payload (so a table of big string literals is not something the
-- output contains), and the order travels as two constants of an affine
-- permutation read in a loop instead of as a literal slot list, so there is no
-- permutation table to copy off the page. The permutation is fresh each build.
local MinPayloadPieceLength = 900
local MaxPayloadPieceLength = 1400

local function greatest_common_divisor(Left: number, Right: number): number
	while Right ~= 0 do
		Left, Right = Right, Left % Right
	end
	return Left
end

local function BuildChunkedPayloadSource(EncodedPayload: string): string
	local PieceCount = math_ceil(#EncodedPayload / math_random(MinPayloadPieceLength, MaxPayloadPieceLength))
	local PieceLength = math_ceil(#EncodedPayload / PieceCount)
	local Pieces = {}
	for Index = 1, PieceCount do
		Pieces[Index] = string_sub(EncodedPayload, (Index - 1) * PieceLength + 1, Index * PieceLength)
	end

	if PieceCount <= 1 then
		return table_concat({
			"local PayloadPieces = {\"" .. (Pieces[1] or "") .. "\"}",
			"local PayloadCount = 1",
			"local Payload = table.concat(PayloadPieces)",
		}, "\n")
	end

	-- The piece that belongs at position Index is stored at
	-- ((Index - 1) * Multiplier + Offset) % PieceCount + 1. Multiplier is coprime
	-- with PieceCount, so the mapping is a bijection. The reassembly loop reads
	-- exactly PieceCount slots, so anything appended after the pieces (the
	-- PromptInjection step does that) is never pulled into the payload.
	local Multiplier = math_random(1, PieceCount - 1)
	while greatest_common_divisor(Multiplier, PieceCount) ~= 1 do
		Multiplier += 1
		if Multiplier >= PieceCount then
			Multiplier = 1
		end
	end
	local Offset = math_random(0, PieceCount - 1)

	local Stored = {}
	for Index = 1, PieceCount do
		local Slot = ((Index - 1) * Multiplier + Offset) % PieceCount + 1
		Stored[Slot] = '"' .. Pieces[Index] .. '"'
	end

	return table_concat({
		"local PayloadPieces = {" .. table_concat(Stored, ", ") .. "}",
		"local PayloadCount = " .. PieceCount,
		"local PayloadParts = {}",
		"for PayloadIndex = 1, PayloadCount do local PayloadSlot = ((PayloadIndex - 1) * " .. Multiplier .. " + " .. Offset .. ") % PayloadCount + 1; PayloadParts[PayloadIndex] = PayloadPieces[PayloadSlot] end",
		"local Payload = table.concat(PayloadParts)",
	}, "\n")
end

local function SerializePayload(CompilerInstance: table): (string, number, number, string)
	local Parameters = CompilerInstance.CipherParameters
	local Bytes = {}
	AppendPayloadValue(Bytes, CompilerInstance.NextProto)

	for Index = 0, CompilerInstance.NextProto - 1 do
		local ProtocolNode = CompilerInstance.Protos[Index]
		local CodeInfo = CompilerInstance.CodeMetadata[Index]
		local StringData = SerializeStringData(ProtocolNode.Strings, ProtocolNode.StringKey)
		local NumberParts = table_create(#ProtocolNode.Numbers)
		for NumberIndex, NumberValue in next, ProtocolNode.Numbers do
			NumberParts[NumberIndex] = tostring(NumberValue)
		end
		local NumberKey = bit32_bxor(ProtocolNode.StringKey, 2654435761) % 4294967296

		AppendPayloadValue(Bytes, Index)
		AppendPayloadValue(Bytes, CompilerInstance.BuildKey)
		AppendPayloadValue(Bytes, CodeInfo.InstructionCount)
		AppendPayloadValue(Bytes, CodeInfo.EncodedOpcodeKey)
		AppendPayloadValue(Bytes, CodeInfo.UncompressedLength)
		AppendPayloadString(Bytes, CompilerInstance.CodeBlobs[Index])
		AppendPayloadValue(Bytes, #ProtocolNode.Numbers)
		AppendPayloadValue(Bytes, NumberKey)
		AppendPayloadString(Bytes, MaskBytes(table_concat(NumberParts, ","), NumberKey))
		AppendPayloadValue(Bytes, ProtocolNode.StringKey)
		AppendPayloadString(Bytes, StringData)

		AppendPayloadValue(Bytes, #ProtocolNode.UpvalueReferences)
		for UpvalueIndex = 1, #ProtocolNode.UpvalueReferences do
			local Reference = ProtocolNode.UpvalueReferences[UpvalueIndex] or { 0, 0 }
			AppendPayloadValue(Bytes, Reference[1])
			AppendPayloadValue(Bytes, Reference[2])
		end
		AppendPayloadValue(Bytes, #ProtocolNode.Subprotos)
		for _, Subproto in next, ProtocolNode.Subprotos do
			AppendPayloadValue(Bytes, Subproto.Index)
		end
		AppendPayloadValue(Bytes, ProtocolNode.NumParams)
		AppendPayloadValue(Bytes, ProtocolNode.IsVararg and 1 or 0)
		AppendPayloadValue(Bytes, (ProtocolNode.MaxSlot or ProtocolNode.Scope.NextSlot) - 1)
		AppendPayloadValue(Bytes, ProtocolNode.OpcodeKey)
		local HasRegisterCaptures = false
		for _, Subproto in next, ProtocolNode.Subprotos do
			for _, Reference in next, Subproto.UpvalueReferences do
				if Reference[1] == 0 then
					HasRegisterCaptures = true
					break
				end
			end
			if HasRegisterCaptures then
				break
			end
		end
		AppendPayloadValue(Bytes, HasRegisterCaptures and 1 or 0)
	end

	local PayloadKey = math_random(1, 2147483647)
	local ProtectedPayload = CompilerInstance.PayloadCipher.Protect(table_concat(Bytes), PayloadKey, Parameters)
	local EncodedPayload, PayloadLength = EncryptStrings.Encode85(ProtectedPayload)
	local PayloadSource = BuildChunkedPayloadSource(EncodedPayload)
	return PayloadSource, PayloadLength, PayloadKey, EncodedPayload
end
local function ComputeIntegrityHash(Payload: string, Parameters: table): number
	local Hash = 0
	for Position = 1, #Payload do
		local Byte = string_byte(Payload, Position)
		Hash = bit32_bxor(Hash, Byte + Position)
		Hash = bit32_bxor(Hash, bit32_lshift(Hash, Parameters.IntegrityShiftA))
		Hash = bit32_rshift(Hash, Parameters.IntegrityShiftB)
		Hash = bit32_bxor(Hash, bit32_lshift(Hash, Parameters.IntegrityShiftC))
	end
	return Hash
end

local function GenerateIntegrityCheck(ExpectedHash: number, Parameters: table): string
	local CorruptKey = math_random(1, 2147483647)
	local HashByteBody = "local function HashByte(B)\n\tIntegrityHash = bit32.bxor(IntegrityHash, B + HashPosition)\n\tIntegrityHash = bit32.bxor(IntegrityHash, bit32.lshift(IntegrityHash, " .. Parameters.IntegrityShiftA .. "))\n\tIntegrityHash = bit32.rshift(IntegrityHash, " .. Parameters.IntegrityShiftB .. ")\n\tIntegrityHash = bit32.bxor(IntegrityHash, bit32.lshift(IntegrityHash, " .. Parameters.IntegrityShiftC .. "))\nend"
	local Lines = {
		"local IntegrityHash = 0",
		"local HashPosition = 0",
		HashByteBody,
		"for ByteIndex = 1, #Payload do\n\tHashPosition = HashPosition + 1\n\tHashByte(string.byte(Payload, ByteIndex))\nend",
		"if IntegrityHash ~= " .. ExpectedHash .. " then\n\tDecryptionKey = bit32.bxor(DecryptionKey, " .. CorruptKey .. ")\nend",
	}
	return table_concat(Lines, "\n")
end


Payload.AppendValue = AppendPayloadValue
Payload.AppendString = AppendPayloadString
Payload.MaskBytes = MaskBytes
Payload.SerializeStringData = SerializeStringData
Payload.Protect = ProtectPayload
Payload.BuildChunkedSource = BuildChunkedPayloadSource
Payload.ComputeIntegrityHash = ComputeIntegrityHash
Payload.GenerateIntegrityCheck = GenerateIntegrityCheck
Payload.Build = SerializePayload

return Payload