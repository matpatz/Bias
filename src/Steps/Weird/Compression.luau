local ModuleHandler = require("../../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local Parser = ModuleHandler:GetModule("Parser")

local Compression = StepHandler:AddStep("Compression")
local math_ceil = math.ceil
local math_max = math.max
local table_concat = table.concat
local table_sort = table.sort

local WindowSize = 4095
local MinMatch = 3
local MaxMatch = 18

local buffer_create = buffer.create
local buffer_fromstring = buffer.fromstring
local buffer_tostring = buffer.tostring
local buffer_readu8 = buffer.readu8
local buffer_readu32 = buffer.readu32
local buffer_writeu8 = buffer.writeu8
local buffer_writeu32 = buffer.writeu32

local bit32_band = bit32.band
local bit32_bor = bit32.bor
local bit32_lshift = bit32.lshift
local bit32_rshift = bit32.rshift
local bit32_btest = bit32.btest

function Compression:apply(Ast: table, Pipeline: table): table
	local Source = Parser:ToSource(Ast, true)
	local SourceLength = #Source
	local SourceBuffer = buffer_fromstring(Source)

	local Capacity = 4 + SourceLength + math_ceil(SourceLength / 8) + SourceLength
	local OutputBuffer = buffer_create(Capacity)

	buffer_writeu32(OutputBuffer, 0, SourceLength)
	local OutPos = 4

	local Index = 0
	while Index < SourceLength do
		local FlagPos = OutPos
		OutPos += 1
		local FlagByte = 0

		for Bit = 0, 7 do
			if Index >= SourceLength then
				break
			end

			local BestMatchLength = 0
			local BestOffset = 0
			local SearchStart = math_max(0, Index - WindowSize)

			for WindowPosition = SearchStart, Index - 1 do
				local MatchLength = 0
				while Index + MatchLength < SourceLength
					and MatchLength < MaxMatch
					and buffer_readu8(SourceBuffer, WindowPosition + MatchLength) == buffer_readu8(SourceBuffer, Index + MatchLength)
				do
					MatchLength += 1
				end
				if MatchLength > BestMatchLength and MatchLength >= MinMatch then
					BestMatchLength = MatchLength
					BestOffset = Index - WindowPosition
				end
			end

			if BestMatchLength >= MinMatch then
				FlagByte = bit32_bor(FlagByte, bit32_lshift(1, Bit))
				buffer_writeu8(OutputBuffer, OutPos, bit32_band(BestOffset, 0xFF))
				buffer_writeu8(OutputBuffer, OutPos + 1, bit32_bor(
					bit32_lshift(bit32_band(BestOffset, 0xF00) / 0x100, 4),
					BestMatchLength - MinMatch
				))
				OutPos += 2
				Index += BestMatchLength
			else
				buffer_writeu8(OutputBuffer, OutPos, buffer_readu8(SourceBuffer, Index))
				OutPos += 1
				Index += 1
			end
		end

		buffer_writeu8(OutputBuffer, FlagPos, FlagByte)
	end

	local ByteFrequency = {}
	for BytePos = 0, OutPos - 1 do
		local ByteValue = buffer_readu8(OutputBuffer, BytePos)
		ByteFrequency[ByteValue] = (ByteFrequency[ByteValue] or 0) + 1
	end

	local UniqueByteValues = {}
	for ByteValue, _ in ByteFrequency do
		UniqueByteValues[#UniqueByteValues + 1] = ByteValue
	end
	table_sort(UniqueByteValues)

	local NumUnique = #UniqueByteValues
	local UseString = NumUnique <= 92

	local Loader: string

	if UseString then
		local CharacterMap = {}
		local Code = 33
		for _, ByteValue in UniqueByteValues do
			if Code == 34 then
				Code = 35
			end
			if Code == 92 then
				Code = 93
			end
			CharacterMap[ByteValue] = Code
			Code += 1
		end

		local Encoded = buffer_create(OutPos)
		for BytePos = 0, OutPos - 1 do
			buffer_writeu8(Encoded, BytePos, CharacterMap[buffer_readu8(OutputBuffer, BytePos)])
		end
		local EncodedString = buffer_tostring(Encoded)

		local ValueEntries = {}
		for ByteValue, Character in CharacterMap do
			ValueEntries[#ValueEntries + 1] = "[" .. Character .. "]=" .. ByteValue
		end

		Loader = "local ValueMap={" .. table_concat(ValueEntries, ",") .. "}"
			.. "local EncodedSource=\"" .. EncodedString .. "\""
			.. [==[
local create=buffer.create
local readu8=buffer.readu8
local writeu8=buffer.writeu8
local readu32=buffer.readu32
local tostring=buffer.tostring
local btest=bit32.btest
local lshift=bit32.lshift
local bor=bit32.bor
local band=bit32.band
local SourceBuffer=create(#EncodedSource)
for Index=0,#EncodedSource-1 do writeu8(SourceBuffer,Index,ValueMap[string.byte(EncodedSource,Index+1)]) end
local Length=#EncodedSource
local OriginalLength=readu32(SourceBuffer,0)
]==]
	else
		local Packed = {}
		local PackedIndex = 0
		local BytePos = 0
		while BytePos < OutPos do
			local Word1 = buffer_readu8(OutputBuffer, BytePos)
			local Word2 = BytePos + 1 < OutPos and buffer_readu8(OutputBuffer, BytePos + 1) or 0
			local Word3 = BytePos + 2 < OutPos and buffer_readu8(OutputBuffer, BytePos + 2) or 0
			local Word4 = BytePos + 3 < OutPos and buffer_readu8(OutputBuffer, BytePos + 3) or 0
			PackedIndex += 1
			Packed[PackedIndex] = Word1 * 16777216 + Word2 * 65536 + Word3 * 256 + Word4
			BytePos += 4
		end

		Loader = "local Words={" .. table_concat(Packed, ",") .. "}"
			.. [==[
local create=buffer.create
local readu8=buffer.readu8
local writeu8=buffer.writeu8
local readu32=buffer.readu32
local tostring=buffer.tostring
local btest=bit32.btest
local lshift=bit32.lshift
local bor=bit32.bor
local band=bit32.band
local rshift=bit32.rshift
local Length=#Words*4
local SourceBuffer=create(Length)
for Index=0,#Words-1 do
local Word=Words[Index+1]
writeu8(SourceBuffer,Index*4,rshift(Word,24))
writeu8(SourceBuffer,Index*4+1,band(rshift(Word,16),255))
writeu8(SourceBuffer,Index*4+2,band(rshift(Word,8),255))
writeu8(SourceBuffer,Index*4+3,band(Word,255))
end
local OriginalLength=readu32(SourceBuffer,0)
]==]
	end

	Loader ..= [==[
local Out=create(OriginalLength)
local SourcePointer=4
local DestinationPointer=0
while SourcePointer<Length do
local FlagByte=readu8(SourceBuffer,SourcePointer)
SourcePointer=SourcePointer+1
for Bit=0,7 do
if DestinationPointer>=OriginalLength then
	break
end
if btest(FlagByte,lshift(1,Bit)) then
local LowerByte=readu8(SourceBuffer,SourcePointer)
local UpperByte=readu8(SourceBuffer,SourcePointer+1)
SourcePointer=SourcePointer+2
local Offset=bor(LowerByte,lshift(band(UpperByte,0xF0),4))
local MatchLen=band(UpperByte,0x0F)+3
for CopyIdx=0,MatchLen-1 do writeu8(Out,DestinationPointer+CopyIdx,readu8(Out,DestinationPointer-Offset+CopyIdx)) end
DestinationPointer=DestinationPointer+MatchLen
else
writeu8(Out,DestinationPointer,readu8(SourceBuffer,SourcePointer))
SourcePointer=SourcePointer+1
DestinationPointer=DestinationPointer+1
end
end
end
local Code=tostring(Out)
local Function,Error=loadstring(Code)
return Function()
]==]

	return Parser:Parse(Loader)
end

return Compression
