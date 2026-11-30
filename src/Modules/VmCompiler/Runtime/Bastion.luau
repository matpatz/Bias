local ModuleHandler = require("../../ModuleHandler")

local BastionRuntime = {}

local Shared = ModuleHandler:GetModule("VmRuntimeShared")
local Handlers = ModuleHandler:GetModule("VmHandlers")
local EncryptStrings = require("../../../Steps/EncryptStrings")

local bit32_bxor = bit32.bxor
local bit32_lshift = bit32.lshift
local bit32_rshift = bit32.rshift
local math_floor = math.floor
local math_random = math.random
local string_byte = string.byte
local string_format = string.format
local string_sub = string.sub
local table_concat = table.concat
local table_sort = table.sort

-- The dispatch key is derived from the packed payload itself: the runtime hashes
-- the same bytes it just decoded, so the key never travels as a literal and the
-- handler table cannot be addressed without the payload.
local function DeriveDispatchParams(Seed: number): (number, number, number, number)
	local DispatchKey = bit32_bxor(Seed, bit32_lshift(Seed, 11))
	local DispatchSeed = bit32_bxor(Seed, bit32_rshift(Seed, 17))
	local ShiftA = bit32_bxor(Seed % 256, bit32_rshift(Seed, 8) % 256)
	ShiftA = bit32_bxor(ShiftA, bit32_lshift(ShiftA, 5))
	ShiftA = ShiftA % 13 + 3
	local ShiftB = bit32_bxor(bit32_rshift(Seed, 12) % 256, bit32_rshift(Seed, 20) % 256)
	ShiftB = bit32_bxor(ShiftB, bit32_lshift(ShiftB, 7))
	ShiftB = ShiftB % 13 + 3
	if ShiftB == ShiftA then
		ShiftB = ShiftA % 13 + 4
		if ShiftB > 15 then
			ShiftB = 3
		end
	end
	return DispatchKey, DispatchSeed, ShiftA, ShiftB
end

local function HashBlobForDispatch(Blob: string): number
	local Hash = 0
	for CharacterIndex = 1, #Blob do
		Hash = bit32_bxor(Hash, string_byte(Blob, CharacterIndex) + CharacterIndex)
		Hash = bit32_bxor(Hash, bit32_lshift(Hash, 7))
	end
	if Hash == 0 then
		Hash = 2654435761
	end
	return Hash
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


function BastionRuntime.Emit(CompilerInstance: table, Context: table): string
	local Parts = {}
	local function Emit(Source: string)
		Parts[#Parts + 1] = Source
	end

	local Config = ModuleHandler:GetModule("Config")
	local LuneCompatibility = Config:Get("Debug/LuneCompatibility")
	local ClockExpression = LuneCompatibility and "os.clock" or "function() return workspace.DistributedGameTime end"

	-- The dispatch key is packed out of the payload hash, so it is only known once
	-- the payload exists.
	local PayloadHash = HashBlobForDispatch(Context.PayloadEncoded)
	CompilerInstance.DispatchKey, CompilerInstance.HashSeed, CompilerInstance.HashShiftA, CompilerInstance.HashShiftB = DeriveDispatchParams(PayloadHash)

	-- The call template escapes this through string.format, so it has to be a
	-- local the template can double the percent signs on.
	local RegisterSetup = Shared.RegisterSetup

	Emit("local Clock = " .. ClockExpression .. "\nlocal DecryptionKeyRef\n")
    Emit([[
local RealEnv = getfenv()
local EnvProxy = {}
-- __index is the environment table itself, not a function returning from it: a
-- table __index costs one hash lookup where a function __index costs a call on
-- every global read, and the proxy is never written to directly so the lookup
-- always lands.
setmetatable(EnvProxy, {
    __index = RealEnv,
    __newindex = function(_, Key, Value)
        rawset(RealEnv, Key, Value)
    end,
})
setfenv(1, EnvProxy)
rawset(RealEnv, debug.info(setfenv, "n"), nil)






]])
	Emit(EncryptStrings.DecoderSource)
	Emit(Shared.ReaderSource)
    Emit([[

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

local function DeriveKey(KeySeed, KeyPosition)
    if KeySeed == 0 then
    	return 0
    end
    local DerivedKey = bit32.bxor(KeySeed, bit32.lshift(KeyPosition % 65536, 16))
    DerivedKey = bit32.bxor(DerivedKey, bit32.rshift(DerivedKey, %KEY_SHIFT_A%))
    DerivedKey = bit32.bxor(DerivedKey, bit32.lshift(DerivedKey, %KEY_SHIFT_B%))
    return DerivedKey % 4294967296
end

local function DeriveOpcodeMask(OpcodeKey, InstructionIndex)
    local Mask = bit32.bxor(OpcodeKey, bit32.lshift(InstructionIndex % 65536, 16))
    Mask = bit32.bxor(Mask, bit32.rshift(Mask, %MASK_SHIFT_A%))
    Mask = bit32.bxor(Mask, bit32.lshift(Mask, %MASK_SHIFT_B%))
    return Mask
end

local function DeriveOperandOrder(OpcodeKey)
    local Selection = bit32.bxor(OpcodeKey, bit32.rshift(OpcodeKey, 11)) % 6
    if Selection == 0 then return 1, 2, 3 end
    if Selection == 1 then return 1, 3, 2 end
    if Selection == 2 then return 2, 1, 3 end
    if Selection == 3 then return 2, 3, 1 end
    if Selection == 4 then return 3, 1, 2 end
    return 3, 2, 1
end

local function DecodeCode(Encoded, BuildKey, InstructionCount, EncodedOpcodeKey, ByteLength, UncompressedLength)
    local Packed = Encoded
    if UncompressedLength > 0 then
        Packed = DecompressString(Packed, UncompressedLength)
    end
    local OpcodeKey = bit32.bxor(EncodedOpcodeKey, BuildKey)
    local OperandOrderA, OperandOrderB, OperandOrderC = DeriveOperandOrder(OpcodeKey)

    local CodeTable = table.create(InstructionCount)
    local Position = 1
    local FlatPosition = 0
    for InstructionIndex = 1, InstructionCount do
        local Instr = {}
        for FieldIndex = 1, 4 do
            FlatPosition = FlatPosition + 1
            local DecodedValue
            DecodedValue, Position = ReadValue(Packed, Position)
            DecodedValue = bit32.bxor(DecodedValue, DeriveKey(BuildKey, FlatPosition))
            if FieldIndex == 1 then
                DecodedValue = bit32.bxor(DecodedValue, DeriveOpcodeMask(OpcodeKey, InstructionIndex))
            elseif DecodedValue > 2147483647 then
                DecodedValue = DecodedValue - 4294967296
            end
            local TargetField = FieldIndex
            if FieldIndex == 2 then
                TargetField = OperandOrderA + 1
            elseif FieldIndex == 3 then
                TargetField = OperandOrderB + 1
            elseif FieldIndex == 4 then
                TargetField = OperandOrderC + 1
            end
            Instr[TargetField] = DecodedValue
        end
        CodeTable[InstructionIndex] = Instr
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
    local Protected = Decode85(Encoded, EncodedLength)
    local ProtectedBuffer = buffer.fromstring(Protected)
    local PlainBuffer = buffer.create(#Protected)
    local State = PayloadKey
    for Position = 0, #Protected - 1 do
        State = bit32.bxor(State, bit32.lshift((Position + 1) % 65536, 16))
        State = bit32.bxor(State, bit32.rshift(State, %PAYLOAD_SHIFT_A%))
        State = bit32.bxor(State, bit32.lshift(State, %PAYLOAD_SHIFT_B%)) % 4294967296
        local Mask = bit32.bxor(PayloadKey, State) % 256
        buffer.writeu8(PlainBuffer, Position, bit32.bxor(buffer.readu8(ProtectedBuffer, Position), Mask))
    end
    local Plain = buffer.tostring(PlainBuffer)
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
    local DkKey = math_random(1, 255)
    local DkEncoded = EncryptStrings.XorEncode("DecryptionKey", DkKey)
    local DkEscaped = {}
    for Index = 1, #DkEncoded do
        DkEscaped[Index] = string_format("\\%03d", string_byte(DkEncoded, Index))
    end
    Emit("%KEY_DERIV%\n\n%PAYLOAD_SOURCE%\n\n%INTEGRITY_CHECK%\n\n%ENVIRONMENT_CHECKS%\n\nDecryptionKeyRef = {DecryptionKey}\n\nlocal PayloadInfo = {%PAYLOAD_LENGTH%, %PAYLOAD_KEY%}\nlocal Protos = DecodePayload(Payload, PayloadInfo[1], PayloadInfo[2])\n\nDecryptionKey = DecryptionKeyRef[1]\nrawset(RealEnv, XorDecode(\"" .. table_concat(DkEscaped) .. "\", " .. DkKey .. "), DecryptionKey)\n\n")

    local TableKey = math_random(1, 255)
    local TableEncoded = EncryptStrings.XorEncode("table", TableKey)
    local TableEscaped = {}
    for Index = 1, #TableEncoded do
        TableEscaped[Index] = string_format("\\%03d", string_byte(TableEncoded, Index))
    end
    local TableXorCall = "XorDecode(\"" .. table_concat(TableEscaped) .. "\", " .. TableKey .. ")"
    Emit([[local _UWrap = setmetatable({_v = 0}, {__unm = function(self) return -self._v end})
local _BWrap = setmetatable({_v = 0}, {__bnot = function(self) return bit32.bnot(self._v) end})
local _LWrap = setmetatable({_v = 0}, {__len = function(self) return #self._v end})
local _CWrap = setmetatable({_v = ""}, {__concat = function(self, Other) return self._v .. Other end})
local _FWrap = setmetatable({_v = 0}, {__unm = function(self) return -self._v end})

]])
	Emit(Shared.ValuePrelude)
    local StackModeActive = CompilerInstance.StackMode

    -- Stack mode rewrites register operands to StackRegisterA/B/C. Those are
    -- plain handler locals fed from the instruction buffer: resolving them into
    -- Frame fields cost three reads and three writes on every VM instruction.
    local StackRegisterFields = {
        { Name = "StackRegisterA", Slot = 2 },
        { Name = "StackRegisterB", Slot = 3 },
        { Name = "StackRegisterC", Slot = 4 },
    }

    local function StackRegisterPrelude(Implementation: string): string
        if not StackModeActive then
            return ""
        end
        local Names = {}
        local Values = {}
        for _, Field in next, StackRegisterFields do
            if string.find(Implementation, Field.Name, 1, true) then
                Names[#Names + 1] = Field.Name
                Values[#Values + 1] = string.format("InstructionBuffer[%d]", Field.Slot)
            end
        end
        if #Names == 0 then
            return ""
        end
        return string.format("local %s = %s\n", table_concat(Names, ", "), table_concat(Values, ", "))
    end

    local function ProcessHandler(OpcodeName: string): string
        local Templates = StackModeActive and Handlers.Bastion.StackMode[OpcodeName] or Handlers.Bastion.Obscured[OpcodeName]
        local Implementation = Templates[math_random(1, #Templates)]
        local NoiseSuffix = math_random(1, 100) <= 40 and ("\n" .. Handlers.GenerateNeutralNoise()) or ""
        return StackRegisterPrelude(Implementation) .. Implementation .. NoiseSuffix
    end
    local DispatchKey = CompilerInstance.DispatchKey or 0
    local HashShiftA = CompilerInstance.HashShiftA
    local HashShiftB = CompilerInstance.HashShiftB
    local HashSeed = CompilerInstance.HashSeed
    local DispatcherBuckets = math_floor(CompilerInstance.DispatcherBuckets or 4)
    if DispatcherBuckets < 2 then DispatcherBuckets = 2 end
    if DispatcherBuckets > 32 then DispatcherBuckets = 32 end

    local function HashDispatchValue(Value: number): number
        local Hashed = bit32_bxor(Value, HashSeed)
        Hashed = bit32_bxor(Hashed, bit32_lshift(Hashed, HashShiftA))
        Hashed = bit32_bxor(Hashed, bit32_rshift(Hashed, HashShiftB))
        return Hashed
    end

    local AllOpcodeEntries = {}
    for OpcodeId, OpcodeName in next, CompilerInstance.OpcodeIdToName do
        if CompilerInstance.UsedOpcodes and not CompilerInstance.UsedOpcodes[OpcodeId] and OpcodeName ~= "CALL" then
            continue
        end
        local RawId = bit32_bxor(OpcodeId, DispatchKey)
        local DispatchId = HashDispatchValue(RawId)
        AllOpcodeEntries[#AllOpcodeEntries + 1] = {
            Id = DispatchId,
            OpcodeId = OpcodeId,
            Name = OpcodeName,
        }
    end
    table_sort(AllOpcodeEntries, function(A, B) return A.Id < B.Id end)

    local function GenerateOpcodeTable(): string
        local Entries = {}
        for _, Entry in next, AllOpcodeEntries do
            local IsFake = string_sub(Entry.Name, 1, 5) == "FAKE_"
            local HandlerCode
            if IsFake then
                local Implementation = Handlers.Bastion.Fake[math_random(1, #Handlers.Bastion.Fake)]
                local NoiseSuffix = math_random(1, 100) <= 40 and ("\n" .. Handlers.GenerateNeutralNoise()) or ""
                HandlerCode = Implementation .. NoiseSuffix
            else
                HandlerCode = ProcessHandler(Entry.Name)
            end
            Entries[#Entries + 1] = string_format("        [%d] = function(Registers, InstructionBuffer, WorkingSet, MicroStack, Frame)\n%s\n        end", Entry.OpcodeId, HandlerCode)
        end
        return "{\n" .. table_concat(Entries, ",\n") .. "\n    }"
    end

    local DispatchCode = GenerateOpcodeTable()
    Emit(string.format([[
local DispatchHashSeed = 0
for BlobIdx = 1, #Payload do
    DispatchHashSeed = bit32.bxor(DispatchHashSeed, string.byte(Payload, BlobIdx) + BlobIdx)
    DispatchHashSeed = bit32.bxor(DispatchHashSeed, bit32.lshift(DispatchHashSeed, 7))
end
if DispatchHashSeed == 0 then DispatchHashSeed = 2654435761 end
local DispatchKey = bit32.bxor(DispatchHashSeed, bit32.lshift(DispatchHashSeed, 11))
local DispatchSeed = bit32.bxor(DispatchHashSeed, bit32.rshift(DispatchHashSeed, 17))
local TmpSA = bit32.bxor(DispatchHashSeed %% 256, bit32.rshift(DispatchHashSeed, 8) %% 256)
TmpSA = bit32.bxor(TmpSA, bit32.lshift(TmpSA, 5))
local DispatchShiftA = TmpSA %% 13 + 3
local TmpSB = bit32.bxor(bit32.rshift(DispatchHashSeed, 12) %% 256, bit32.rshift(DispatchHashSeed, 20) %% 256)
TmpSB = bit32.bxor(TmpSB, bit32.lshift(TmpSB, 7))
local DispatchShiftB = TmpSB %% 13 + 3
if DispatchShiftB == DispatchShiftA then DispatchShiftB = DispatchShiftA %% 13 + 4; if DispatchShiftB > 15 then DispatchShiftB = 3; end end

local Call
local ClosureRegistry = {}

local function BuildBuckets(Proto)
    local OpcodeKey = Proto.%%FIELD_OPCODEKEY%%
    local Code = Proto.%%FIELD_CODE%%
    local ProtoNumbers = Proto.%%FIELD_NUMBERS%%
    local Strings = Proto.%%FIELD_STRINGS%%
    local UpvalueRefs = Proto.%%FIELD_UPVALUEREFS%%
    local CodeLength = #Code
    local OpcodeHandlers = %s
    local OpcodeBuckets = {}
    for BucketIndex = 1, %d do
        OpcodeBuckets[BucketIndex] = {}
    end
    for OpcodeId, OpcodeHandler in next, OpcodeHandlers do
        local HandlerDispatch = bit32.bxor(OpcodeId, OpcodeKey, DispatchKey)
        HandlerDispatch = bit32.bxor(HandlerDispatch, DispatchSeed)
        HandlerDispatch = bit32.bxor(HandlerDispatch, bit32.lshift(HandlerDispatch, DispatchShiftA))
        HandlerDispatch = bit32.bxor(HandlerDispatch, bit32.rshift(HandlerDispatch, DispatchShiftB))
        if HandlerDispatch < 0 then HandlerDispatch = HandlerDispatch + 4294967296 end
        local HandlerBucket = HandlerDispatch %% %d + 1
        local HandlerSlot = math.floor(HandlerDispatch / %d)
        OpcodeBuckets[HandlerBucket][HandlerSlot] = OpcodeHandler
    end
    for InstructionIndex = 1, #Code do
        local Instruction = Code[InstructionIndex]
        local OpcodeValue = bit32.bxor(Instruction[1], OpcodeKey, DispatchKey)
        local DispatchValue = bit32.bxor(OpcodeValue, DispatchSeed)
        DispatchValue = bit32.bxor(DispatchValue, bit32.lshift(DispatchValue, DispatchShiftA))
        DispatchValue = bit32.bxor(DispatchValue, bit32.rshift(DispatchValue, DispatchShiftB))
        if DispatchValue < 0 then DispatchValue = DispatchValue + 4294967296 end
        local DispatchBucket = DispatchValue %% %d + 1
        local DispatchSlot = math.floor(DispatchValue / %d)
        Instruction[5] = OpcodeBuckets[DispatchBucket][DispatchSlot]
    end
    return true
end

function Call(ProtoId, Args, Upvalues, Env)
    local Proto = Protos[ProtoId]
    local Code = Proto.%%FIELD_CODE%%
    local OpcodeKey = Proto.%%FIELD_OPCODEKEY%%
    local UpvaluesList = Upvalues or {}
    local UpvalueBoxes = {}
    local RealRegisters = {}
]] .. (RegisterSetup:gsub("%%", "%%%%")) .. [[

    local StackBase = 0
    local Varargs = Proto.%%FIELD_ISVARARG%% and {} or EmptyVarargs
    local MicroStack = {}
    local FakeState = { OpcodeKey %% 2147483647, ProtoId %% 2147483647, 0, 1 }
    local NumParams = Proto.%%FIELD_NUMPARAMS%%
    
    do
        local PassedArgs = Args or {}
        local ArgsCount = PassedArgs.n or #PassedArgs
        for Index = 1, NumParams do 
            Registers[Index] = PassedArgs[Index] 
        end
        if Proto.%%FIELD_ISVARARG%% then
            Varargs.n = ArgsCount > NumParams and ArgsCount - NumParams or 0
            for Index = NumParams + 1, ArgsCount do 
                Varargs[Index - NumParams] = PassedArgs[Index] 
            end
        end
    end
    
    local OpcodeHandlersReady = Proto.%%FIELD_BUCKETS%%
    if not OpcodeHandlersReady then
        Proto.%%FIELD_BUCKETS%% = BuildBuckets(Proto)
    end

    -- One state table per frame rather than two: no field name is shared between
    -- the frame fields and the working-set fields, so the handler templates keep
    -- reading `Frame.X` and `WorkingSet.X` while the call only builds one table.
    -- Frame stays a handler argument, it just points at the same table.
    local WorkingSet = {
        InstructionPointer = 1,
        StackTop = Proto.%%FIELD_NUMLOCALS%% + 1,
        MicroStackTop = 0,
        TmpAccumulator = nil,
        _ReturnValues = nil,
        _ReturnSingle = nil,
        _HasReturn = false,
        Varargs = Varargs,
        UpvaluesList = UpvaluesList,
        UpvalueBoxes = UpvalueBoxes,
        StackBase = 0,
        FakeState = FakeState,
        Env = Env,
    }
    local Frame = WorkingSet

    local CodeLength = #Code
    local CanaryAccum = 0
    local LastCanaryClock = Clock()
    while WorkingSet.InstructionPointer <= CodeLength do
        local InstructionBuffer = Code[WorkingSet.InstructionPointer]
        WorkingSet.InstructionPointer = WorkingSet.InstructionPointer + 1
        local OpcodeHandler = InstructionBuffer[5]
        OpcodeHandler(Registers, InstructionBuffer, WorkingSet, MicroStack, Frame)
        if WorkingSet.InstructionPointer %% 64 == 0 then
            local OpcodeValue = bit32.bxor(InstructionBuffer[1], OpcodeKey, DispatchKey)
            local CanaryNow = Clock()
            CanaryAccum = bit32.bxor(CanaryAccum, bit32.band(math.floor((CanaryNow - LastCanaryClock) * 200), 0xFFFF))
            CanaryAccum = bit32.bxor(CanaryAccum, bit32.band(FakeState[(WorkingSet.InstructionPointer %% 4) + 1], 0xFFFF))
            LastCanaryClock = CanaryNow
            DecryptionKey = bit32.bxor(DecryptionKey, bit32.lshift(WorkingSet.InstructionPointer, 13), OpcodeValue, CanaryAccum)
        end
    end
    if WorkingSet._HasReturn then
        return WorkingSet._ReturnSingle
    end
    if WorkingSet._ReturnValues ~= nil then
        return table.unpack(WorkingSet._ReturnValues, 1, WorkingSet._ReturnValues.n)
    end
    return
end

local function Run(...)
    local PassedArgs = { ... }
    local RunResult = Call(0, PassedArgs, { EnvProxy }, EnvProxy)
    return RunResult
end

return Run(...)
]], DispatchCode, DispatcherBuckets, DispatcherBuckets, DispatcherBuckets, DispatcherBuckets, DispatcherBuckets))

	local CipherParameters = CompilerInstance.CipherParameters
	local Substitutions = {
        PAYLOAD_SOURCE = Context.PayloadSource,
        PAYLOAD_LENGTH = tostring(Context.PayloadLength),
        PAYLOAD_KEY = tostring(Context.PayloadKey),
        PAYLOAD_SHIFT_A = tostring(CipherParameters.PayloadShiftA),
        PAYLOAD_SHIFT_B = tostring(CipherParameters.PayloadShiftB),
        KEY_SHIFT_A = tostring(CipherParameters.KeyShiftA),
        KEY_SHIFT_B = tostring(CipherParameters.KeyShiftB),
        MASK_SHIFT_A = tostring(CipherParameters.MaskShiftA),
        MASK_SHIFT_B = tostring(CipherParameters.MaskShiftB),
        KEY_DERIV = GenerateKeyDerivation(CompilerInstance.BuildKey),
        INTEGRITY_CHECK = Context.IntegrityCheckCode,
        ENVIRONMENT_CHECKS = Context.EnvironmentChecksCode,
        TABLE_STR = TableXorCall,
        STR_PHASE_THRESHOLD = tostring(math_random(5, 10)),
        NUM_PHASE_THRESHOLD = tostring(math_random(3, 7)),
    }
	return Shared.Render(table_concat(Parts), CompilerInstance, Substitutions)
end

return BastionRuntime
