local ModuleHandler = require("../../ModuleHandler")

local FoxRuntime = {}

local Shared = ModuleHandler:GetModule("VmRuntimeShared")
local Handlers = ModuleHandler:GetModule("VmHandlers")
local EncryptStrings = require("../../../Steps/EncryptStrings")

local math_random = math.random
local string_find = string.find
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

-- Handler operands are hoisted into locals. Resolving InstructionBuffer[2] once
-- per handler instead of once per use is the difference between one table read
-- and up to four on the hottest instructions.
local OperandFields = {
	{ Name = "OperandA", Slot = 2 },
	{ Name = "OperandB", Slot = 3 },
	{ Name = "OperandC", Slot = 4 },
}

local function OperandPrelude(Implementation: string): string
	local Names, Values = {}, {}
	for _, Field in next, OperandFields do
		if string_find(Implementation, Field.Name, 1, true) then
			Names[#Names + 1] = Field.Name
			Values[#Values + 1] = string_format("InstructionBuffer[%d]", Field.Slot)
		end
	end
	if #Names == 0 then
		return ""
	end
	return string_format("local %s = %s\n", table_concat(Names, ", "), table_concat(Values, ", "))
end

function FoxRuntime.Emit(CompilerInstance: table, Context: table): string
	local Parts = {}
	local function Emit(Source: string)
		Parts[#Parts + 1] = Source
	end

	local function ProcessHandler(OpcodeName: string): string
		local Templates = Handlers.Fox.Opcode[OpcodeName]
		local Implementation = Templates[math_random(1, #Templates)]
		return OperandPrelude(Implementation) .. Implementation
	end

	local OpcodeEntries = {}
	for OpcodeId, OpcodeName in next, CompilerInstance.OpcodeIdToName do
		if CompilerInstance.UsedOpcodes and not CompilerInstance.UsedOpcodes[OpcodeId] and OpcodeName ~= "CALL" then
			continue
		end
		OpcodeEntries[#OpcodeEntries + 1] = { Id = OpcodeId, Name = OpcodeName }
	end
	table_sort(OpcodeEntries, function(Left, Right)
		return Left.Id < Right.Id
	end)

	local function GenerateOpcodeTable(): string
		local Entries = {}
		for _, Entry in next, OpcodeEntries do
			Entries[#Entries + 1] = string_format("        [%d] = function(Registers, InstructionBuffer, Frame)\n%s\n        end", Entry.Id, ProcessHandler(Entry.Name))
		end
		return "{\n" .. table_concat(Entries, ",\n") .. "\n    }"
	end

	local DispatchCode = GenerateOpcodeTable()

	-- No environment proxy: globals are read straight off the real environment,
	-- which is one lookup instead of a metatable hop per access.
	Emit([[
local RealEnv = getfenv()
]])
	Emit(EncryptStrings.DecoderSource)
	Emit(Shared.ReaderSource)
        Emit([[

-- The performance runtime decodes every constant table in one pass and hands the
-- handlers plain tables, so a constant read is a single index instead of a proxy
-- call and nothing is decoded twice. Its instruction stream is written in
-- instruction order with no opcode mask and no per-field key, so reading a field
-- costs one varint instead of a key derivation.
local function DecodeStrings(Encoded, StringKey)
    local Plain = MaskDecode(Encoded, StringKey)
    local Count, Cursor = ReadValue(Plain, 1)
    local Values = table.create(Count)
    for Index = 1, Count do
        local Length
        Length, Cursor = ReadValue(Plain, Cursor)
        Values[Index] = string.sub(Plain, Cursor, Cursor + Length - 1)
        Cursor = Cursor + Length
    end
    return Values
end

local function DecodeCode(Encoded, BuildKey, InstructionCount, EncodedOpcodeKey, ByteLength, UncompressedLength)
    local Packed = Encoded
    if UncompressedLength > 0 then
        Packed = DecompressString(Packed, UncompressedLength)
    end
    local CodeTable = table.create(InstructionCount)
    local Position = 1
    for InstructionIndex = 1, InstructionCount do
        local OpcodeValue, FirstOperand, SecondOperand, ThirdOperand
        OpcodeValue, Position = ReadValue(Packed, Position)
        FirstOperand, Position = ReadValue(Packed, Position)
        SecondOperand, Position = ReadValue(Packed, Position)
        ThirdOperand, Position = ReadValue(Packed, Position)
        if FirstOperand > 2147483647 then FirstOperand = FirstOperand - 4294967296 end
        if SecondOperand > 2147483647 then SecondOperand = SecondOperand - 4294967296 end
        if ThirdOperand > 2147483647 then ThirdOperand = ThirdOperand - 4294967296 end
        CodeTable[InstructionIndex] = { OpcodeValue, FirstOperand, SecondOperand, ThirdOperand }
    end
    return CodeTable
end

local function DecodeNumbers(Encoded, Count, NumberKey)
    local Plain = MaskDecode(Encoded, NumberKey)
    local Values = table.create(Count)
    local Index = 0
    for Segment in string.gmatch(Plain, "([^,]+)") do
        Index = Index + 1
        Values[Index] = tonumber(Segment)
    end
    return Values
end

]])
    Emit([[

local function DecodePayload(Encoded, EncodedLength, PayloadKey)
    local Plain = MaskDecode(Decode85(Encoded, EncodedLength), PayloadKey)
    local function ReadValue(Position)
        local Value = 0
        local Multiplier = 1
        while true do
            local ByteValue = string.byte(Plain, Position)
            Position = Position + 1
            Value = Value + (ByteValue % 128) * Multiplier
            if ByteValue < 128 then
                return Value, Position
            end
            Multiplier = Multiplier * 128
        end
    end
    local function ReadString(Position)
        local Length
        Length, Position = ReadValue(Position)
        local Value = string.sub(Plain, Position, Position + Length - 1)
        return Value, Position + Length
    end

    local ProtoCount, Position = ReadValue(1)
    local Protos = {}
    for _ = 1, ProtoCount do
        local ProtoIndex, BuildKey, InstructionCount, EncodedOpcodeKey, UncompressedLength
        ProtoIndex, Position = ReadValue(Position)
        BuildKey, Position = ReadValue(Position)
        InstructionCount, Position = ReadValue(Position)
        EncodedOpcodeKey, Position = ReadValue(Position)
        UncompressedLength, Position = ReadValue(Position)
        local CodeBlob
        CodeBlob, Position = ReadString(Position)

        local NumberCount, NumberKey, NumberSource
        NumberCount, Position = ReadValue(Position)
        NumberKey, Position = ReadValue(Position)
        NumberSource, Position = ReadString(Position)

        local StringKey, StringSource
        StringKey, Position = ReadValue(Position)
        StringSource, Position = ReadString(Position)

        local UpvalueReferences = {}
        local UpvalueCount
        UpvalueCount, Position = ReadValue(Position)
        for UpvalueIndex = 1, UpvalueCount do
            local Kind, Reference
            Kind, Position = ReadValue(Position)
            Reference, Position = ReadValue(Position)
            UpvalueReferences[UpvalueIndex] = { Kind, Reference }
        end

        local Subprotos = {}
        local SubprotoCount
        SubprotoCount, Position = ReadValue(Position)
        for SubprotoIndex = 1, SubprotoCount do
            Subprotos[SubprotoIndex], Position = ReadValue(Position)
        end

        local NumParams, IsVararg, NumLocals, OpcodeKey, RegisterProxyFlag
        NumParams, Position = ReadValue(Position)
        IsVararg, Position = ReadValue(Position)
        NumLocals, Position = ReadValue(Position)
        OpcodeKey, Position = ReadValue(Position)
        RegisterProxyFlag, Position = ReadValue(Position)

        local Proto = {}
        Proto.%FIELD_CODE% = DecodeCode(CodeBlob, BuildKey, InstructionCount, EncodedOpcodeKey, #CodeBlob, UncompressedLength)
        Proto.%FIELD_NUMBERS% = DecodeNumbers(NumberSource, NumberCount, NumberKey)
        Proto.%FIELD_STRINGS% = DecodeStrings(StringSource, StringKey)
        Proto.%FIELD_UPVALUEREFS% = UpvalueReferences
        Proto.%FIELD_SUBPROTOS% = Subprotos
        Proto.%FIELD_NUMPARAMS% = NumParams
        Proto.%FIELD_ISVARARG% = IsVararg ~= 0
        Proto.%FIELD_NUMLOCALS% = NumLocals
        Proto.%FIELD_OPCODEKEY% = OpcodeKey
        Proto.%FIELD_REGISTERPROXY% = RegisterProxyFlag ~= 0
        Protos[ProtoIndex] = Proto
    end
    return Protos
end

]])
	Emit("%PAYLOAD_SOURCE%\n\nlocal PayloadInfo = {%PAYLOAD_LENGTH%, %PAYLOAD_KEY%}\nlocal Protos = DecodePayload(Payload, PayloadInfo[1], PayloadInfo[2])\n\n")
	Emit(Shared.ValuePrelude)
	Emit([=[
local Call
local ClosureRegistry = {}

local function BuildHandlers(Proto)
    local Code = Proto.%FIELD_CODE%
    local ProtoNumbers = Proto.%FIELD_NUMBERS%
    local Strings = Proto.%FIELD_STRINGS%
    local CodeLength = #Code
    local OpcodeHandlers = ]=] .. DispatchCode .. [=[

    -- One handler per instruction slot, resolved once per proto.
    for InstructionIndex = 1, #Code do
        local Instruction = Code[InstructionIndex]
        Instruction[5] = OpcodeHandlers[Instruction[1]]
    end
    return true
end

function Call(ProtoId, Args, Upvalues, Env)
    local Proto = Protos[ProtoId]
    local Code = Proto.%FIELD_CODE%
    local CodeLength = #Code
    local UpvaluesList = Upvalues or {}
    local UpvalueBoxes = {}
    local RealRegisters = {}
]=] .. Shared.RegisterSetup .. [=[

    local Varargs = Proto.%FIELD_ISVARARG% and {} or EmptyVarargs
    local NumParams = Proto.%FIELD_NUMPARAMS%

    do
        local PassedArgs = Args or {}
        local ArgsCount = PassedArgs.n or #PassedArgs
        for Index = 1, NumParams do
            Registers[Index] = PassedArgs[Index]
        end
        if Proto.%FIELD_ISVARARG% then
            Varargs.n = ArgsCount > NumParams and ArgsCount - NumParams or 0
            for Index = NumParams + 1, ArgsCount do
                Varargs[Index - NumParams] = PassedArgs[Index]
            end
        end
    end

    if not Proto.%FIELD_BUCKETS% then
        Proto.%FIELD_BUCKETS% = BuildHandlers(Proto)
    end

    -- One table with numeric slots: a handler reads Frame[3] instead of
    -- Frame._ReturnSingle, so every frame access is an array index rather than a
    -- hash lookup, and the frame is still per call so recursion stays correct.
    local Frame = { 1, Proto.%FIELD_NUMLOCALS% + 1, nil, nil, false, Varargs, UpvaluesList, UpvalueBoxes, nil, 0, nil, Env }

    while Frame[1] <= CodeLength do
        local InstructionBuffer = Code[Frame[1]]
        Frame[1] = Frame[1] + 1
        InstructionBuffer[5](Registers, InstructionBuffer, Frame)
    end
    if Frame[5] then
        return Frame[3]
    end
    if Frame[4] ~= nil then
        return table.unpack(Frame[4], 1, Frame[4].n)
    end
    return
end

local function Run(...)
    return Call(0, { ... }, { RealEnv }, RealEnv)
end

return Run(...)
]=])

	local Substitutions = {
		PAYLOAD_SOURCE = Context.PayloadSource,
		PAYLOAD_LENGTH = tostring(Context.PayloadLength),
		PAYLOAD_KEY = tostring(Context.PayloadKey),
		TABLE_STR = "\"table\"",
	}
	return Shared.Render(table_concat(Parts), CompilerInstance, Substitutions)
end

return FoxRuntime
