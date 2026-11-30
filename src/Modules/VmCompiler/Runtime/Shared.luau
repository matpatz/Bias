local ModuleHandler = require("../../ModuleHandler")

local Shared = ModuleHandler:AddModule("VmRuntimeShared")

local GenerateIdentifer = require("../../GenerateIdentifer")

local bit32_bxor = bit32.bxor
local math_random = math.random
local string_gsub = string.gsub
local string_sub = string.sub
local table_concat = table.concat

-- Environment probes. They change no behaviour on their own: a probe that fails
-- folds a wrong value into DecryptionKey, which the hardened runtime carries into
-- everything it decodes.
local function GenerateEnvironmentChecks(): string
    local VmCompiler = ModuleHandler:GetModule("VmCompiler")
    local Checks = {}

    local PcallTestError, PcallCorruptKey = math_random(100000, 999999), math_random(1, 2147483647)
    Checks[#Checks + 1] = "do\n\tlocal _, PcallResult = pcall(function() error(" .. PcallTestError .. ", 0) end)\n\tif _ and PcallResult ~= " .. PcallTestError .. " then\n\t\tDecryptionKey = bit32.bxor(DecryptionKey, " .. PcallCorruptKey .. ")\n\tend\nend"

    local TestString = GenerateIdentifer.GenerateLowercase(math_random(6, 12))
    local SubStart = math_random(1, #TestString - 1)
    local SubEnd = math_random(SubStart + 1, #TestString)
    local ExpectedSub = string_sub(TestString, SubStart, SubEnd)
    local StringCorruptKey = math_random(1, 2147483647)
    Checks[#Checks + 1] = "if string.sub(\"" .. TestString .. "\", " .. SubStart .. ", " .. SubEnd .. ") ~= \"" .. ExpectedSub .. "\" then\n\tDecryptionKey = bit32.bxor(DecryptionKey, " .. StringCorruptKey .. ")\nend"

    local RawEqualCorruptKey, RawEqualTestValue = math_random(1, 2147483647), math_random(10000, 99999)
    Checks[#Checks + 1] = "if not rawequal(" .. RawEqualTestValue .. ", " .. RawEqualTestValue .. ") then\n\tDecryptionKey = bit32.bxor(DecryptionKey, " .. RawEqualCorruptKey .. ")\nend"

    local UnpackTestValue, UnpackCorruptKey, UnpackKey = math_random(10000, 99999), math_random(1, 2147483647), math_random(1, 5)
    Checks[#Checks + 1] = "if ({unpack({[" .. UnpackKey .. "] = " .. UnpackTestValue .. "})})[1] ~= " .. UnpackTestValue .. " then\n\tDecryptionKey = bit32.bxor(DecryptionKey, " .. UnpackCorruptKey .. ")\nend"

    for _, Extra in next, VmCompiler.ExtraEnvChecks do
        Checks[#Checks + 1] = Extra
    end
    VmCompiler.ExtraEnvChecks = {}

    return table_concat(Checks, "\n")
end

Shared.GenerateEnvironmentChecks = GenerateEnvironmentChecks

-- ReadValue and MaskDecode are the two primitives every decoder is built from, so
-- both runtimes emit the same pair and only the decoders composed from them differ.
Shared.ReaderSource = [[

local function ReadValue(Packed, Position)
    local Value = 0
    local Multiplier = 1
    while true do
        local ByteValue = string.byte(Packed, Position)
        Position = Position + 1
        Value = Value + (ByteValue % 128) * Multiplier
        if ByteValue < 128 then
            return Value, Position
        end
        Multiplier = Multiplier * 128
    end
end

-- Constant pools are masked with a 4-byte key cut from the proto key instead of
-- a single byte. The loop shape is the same as the old one (one mask lookup per
-- byte), so decode cost is unchanged, but a straight frequency attack on a
-- single xor byte no longer applies and the key space is the full proto key.
local function MaskDecode(Encoded, Key)
    local First, Second, Third, Fourth = Key % 256, math.floor(Key / 256) % 256, math.floor(Key / 65536) % 256, math.floor(Key / 16777216) % 256
    local Mask = { First, Second, Third, Fourth }
    local Source = buffer.fromstring(Encoded)
    local Target = buffer.create(#Encoded)
    for Index = 0, #Encoded - 1 do
        buffer.writeu8(Target, Index, bit32.bxor(buffer.readu8(Source, Index), Mask[Index % 4 + 1]))
    end
    return buffer.tostring(Target)
end

]]

-- Registers is either the plain slot table or a proxy that mirrors writes into the
-- upvalue cell a captured register reads from.
Shared.RegisterSetup = [[local Registers
    if Proto.%FIELD_REGISTERPROXY% then
        -- Reads go through __index as a table rather than a function: a table
        -- __index is one hash lookup, a function __index is a call on every
        -- register read. Writes still need a function because the value has to be
        -- mirrored into the upvalue cell that captured the register, and the
        -- proxy table itself has to stay empty for __newindex to keep firing.
        local RegisterMeta = {
        __newindex = function(_, Key, Value)
            RealRegisters[Key] = Value
            if UpvalueBoxes[Key] then
                UpvalueBoxes[Key][1] = Value
            end
        end,
        }
        RegisterMeta.__index = RealRegisters
        Registers = setmetatable({}, RegisterMeta)
    else
        Registers = RealRegisters
    end]]

Shared.ValuePrelude = [[
local function Pack(...)
    return { n = select("#", ...), ... }
end

-- Protos that are not vararg still hand their handlers a Varargs table, and it is
-- only ever read. Sharing one empty table keeps a table allocation out of every
-- call that cannot use it. Vararg counts live next to the values because nils in
-- the middle of the list would stop `#` early.
local EmptyVarargs = { n = 0 }
]]

-- Substitutes %FIELD_*% (the proto field names are per build) and any %%NAME%%
-- block a runtime leaves for the orchestrator. One implementation, so a name a
-- runtime asks for resolves the same way in both VMs.
function Shared.Render(Runtime: string, CompilerInstance: table, Substitutions: table): string
	for Field, FieldName in next, CompilerInstance.FieldNames do
		Substitutions["FIELD_" .. Field:upper()] = FieldName
	end
	return (string_gsub(Runtime, "%%([A-Z_]+)%%", function(Key)
		return Substitutions[Key] or "%" .. Key .. "%"
	end))
end

return Shared
