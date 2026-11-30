local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local Parser = ModuleHandler:GetModule("Parser")

local EncryptStrings = StepHandler:AddStep("EncryptStrings")

local math_floor = math.floor
local string_byte = string.byte
local string_char = string.char
local string_rep = string.rep
local bit32_bxor = bit32.bxor
local buffer_fromstring = buffer.fromstring
local buffer_readu8 = buffer.readu8
local math_random = math.random
local math_randomseed = math.randomseed
local os_clock = os.clock
local string_sub = string.sub
local table_concat = table.concat
local table_create = table.create
local table_insert = table.insert
local utf8_char = utf8.char
local utf8_codes = utf8.codes

local Alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz{[|]~!#$%&*+,-./;>?@^_\`"
do
	local Characters = {}
	for Index = 1, #Alphabet do
		Characters[Index] = Alphabet:sub(Index, Index)
	end
	-- os.clock() is fractional; Lua 5.4 (wasmoon on the edge) requires an integer
	-- seed for math.randomseed, while Luau tolerates floats. Floor microseconds.
	math_randomseed(math_floor(os_clock() * 1000000) % 2147483647)
	for Position = #Characters, 2, -1 do
		local SwapPosition = math_random(1, Position)
		Characters[Position], Characters[SwapPosition] = Characters[SwapPosition], Characters[Position]
	end
	Alphabet = table_concat(Characters)
end
local ByteMap = {}
for Index = 1, #Alphabet do
    ByteMap[Index - 1] = string_byte(Alphabet, Index)
end

_G.ALPHABET = Alphabet

local function encode_85(StringValue: string): (string, number)
    local Pad = (4 - #StringValue % 4) % 4
    local Padded = StringValue .. string_rep("\0", Pad)
    local Result = {}
    for Index = 1, #Padded, 4 do
        local Byte1, Byte2, Byte3, Byte4 = string_byte(Padded, Index, Index + 3)
        local Number = Byte1 * 16777216 + Byte2 * 65536 + Byte3 * 256 + Byte4

        Result[#Result + 1] = string.char(
            ByteMap[math_floor(Number / 52200625) % 85],
            ByteMap[math_floor(Number / 614125) % 85],
            ByteMap[math_floor(Number / 7225) % 85],
            ByteMap[math_floor(Number / 85) % 85],
            ByteMap[Number % 85]
        )
    end
	return table_concat(Result), #StringValue
end

local function compress_string(StringValue: string): string
    local StringLength = #StringValue
    if StringLength < 3 then
        return StringValue
    end

    local LastPositions = {}
    local Output = {}
    local OutputIndex = 0
    local Position = 1

    local function read_byte(Index: number): number
        return string_byte(StringValue, Index) or 0
    end

    local function get_hash(Index: number): number
        return read_byte(Index) * 65536 + read_byte(Index + 1) * 256 + read_byte(Index + 2)
    end

    local function append_byte(Value: number)
        OutputIndex += 1
        Output[OutputIndex] = string_char(Value)
    end

    while Position <= StringLength do
        local FlagIndex = OutputIndex + 1
        OutputIndex += 1
        Output[FlagIndex] = "\0"
        local Flags = 0

        for Bit = 0, 7 do
            if Position > StringLength then
                break
            end

            local MatchLength = 0
            local MatchOffset = 0
            if Position + 2 <= StringLength then
                local Hash = get_hash(Position)
                local Candidate = LastPositions[Hash]
                if Candidate and Position - Candidate <= 4095 then
                    local CandidateLength = 0
                    while CandidateLength < 18
                        and Position + CandidateLength <= StringLength
                        and read_byte(Candidate + CandidateLength) == read_byte(Position + CandidateLength)
                    do
                        CandidateLength += 1
                    end
                    if CandidateLength >= 3 then
                        MatchLength = CandidateLength
                        MatchOffset = Position - Candidate
                    end
                end
            end

            if MatchLength >= 3 then
                Flags += 2 ^ Bit
                append_byte(MatchOffset % 256)
                append_byte(math.floor(MatchOffset / 256) * 16 + MatchLength - 3)
                for MatchIndex = 0, MatchLength - 1 do
                    if Position + MatchIndex + 2 <= StringLength then
                        LastPositions[get_hash(Position + MatchIndex)] = Position + MatchIndex
                    end
                end
                Position += MatchLength
            else
                append_byte(read_byte(Position))
                if Position + 2 <= StringLength then
                    LastPositions[get_hash(Position)] = Position
                end
                Position += 1
            end
        end

        Output[FlagIndex] = string_char(Flags)
    end

    return table_concat(Output)
end

local function mojibake(StringValue: string): string
    local Characters = {}
    for Index = 1, #StringValue do
		Characters[#Characters + 1] = utf8_char(bit32_bxor(string_byte(StringValue, Index), 128))
	end
	return table_concat(Characters)
end

local function xor_encode(StringValue: string, Key: number): string
    local Characters = {}
    for Index = 1, #StringValue do
		Characters[#Characters + 1] = string_char(bit32_bxor(string_byte(StringValue, Index), Key))
	end
	return table_concat(Characters)
end

-- The alphabet is the one piece of the decoder a reader can lift out of the
-- output in one go, and it is exactly what a static decode starts from. Emitting
-- it as a single string literal hands that over; emitting it as a table of short
-- fragments joined at runtime means the reader has to reassemble it from the
-- program text instead of copying one literal.
local AlphabetFragmentLength = 11

local function alphabet_expression(Value: string, ConcatName: string?): string
	local Fragments = {}
	for Index = 1, #Value, AlphabetFragmentLength do
		Fragments[#Fragments + 1] = '"' .. string_sub(Value, Index, Index + AlphabetFragmentLength - 1) .. '"'
	end
	return (ConcatName or "table.concat") .. "({" .. table_concat(Fragments, ", ") .. "})"
end

local DecoderTemplate = [=[
local function XorDecode(EncodedString, Key)
    local Source = buffer.fromstring(EncodedString)
    local Target = buffer.create(#EncodedString)
    for Index = 0, #EncodedString - 1 do
        buffer.writeu8(Target, Index, bit32.bxor(buffer.readu8(Source, Index), Key))
    end
    return buffer.tostring(Target)
end
local function MojibakeDecode(EncodedString)
	local Characters = {}
	for _, Codepoint in utf8.codes(EncodedString) do
		Characters[#Characters + 1] = string.char(bit32.bxor(Codepoint, 128))
	end
	return table.concat(Characters)
end
local Base85Alphabet = __BIAS_ALPHABET__
local function DecompressString(CompressedString, OriginalLength)
    local Input = buffer.fromstring(CompressedString)
    local Output = buffer.create(OriginalLength)
    local SourcePosition = 0
    local DestinationPosition = 0

    while SourcePosition < #CompressedString and DestinationPosition < OriginalLength do
        local Flags = buffer.readu8(Input, SourcePosition)
        SourcePosition += 1
        for Bit = 0, 7 do
            if DestinationPosition >= OriginalLength or SourcePosition >= #CompressedString then
                break
            end

            if bit32.band(Flags, bit32.lshift(1, Bit)) ~= 0 then
                local LowerOffset = buffer.readu8(Input, SourcePosition)
                local UpperLength = buffer.readu8(Input, SourcePosition + 1)
                SourcePosition += 2
                local Offset = LowerOffset + bit32.lshift(bit32.band(UpperLength, 0xF0), 4)
                local MatchLength = bit32.band(UpperLength, 0x0F) + 3
                for CopyIndex = 0, MatchLength - 1 do
                    buffer.writeu8(Output, DestinationPosition + CopyIndex, buffer.readu8(Output, DestinationPosition - Offset + CopyIndex))
                end
                DestinationPosition += MatchLength
            else
                buffer.writeu8(Output, DestinationPosition, buffer.readu8(Input, SourcePosition))
                SourcePosition += 1
                DestinationPosition += 1
            end
        end
    end

    return buffer.tostring(Output)
end
local function Decode85(EncodedString, OriginalLength)
	local AlphabetBuffer = buffer.fromstring(Base85Alphabet)
	local LookupTable = table.create(256, 0)
	for Index = 0, 84 do
		LookupTable[buffer.readu8(AlphabetBuffer, Index)] = Index
    end

    local DecodedLength = math.floor(#EncodedString / 5) * 4
    local Result = buffer.create(DecodedLength)
    local ResultPosition = 0
    for Index = 1, #EncodedString, 5 do
        local Byte1, Byte2, Byte3, Byte4, Byte5 = string.byte(EncodedString, Index, Index + 4)
        local Value = LookupTable[Byte1] * 52200625 +
                      LookupTable[Byte2] * 614125 +
                      LookupTable[Byte3] * 7225 +
                      LookupTable[Byte4] * 85 +
                      LookupTable[Byte5]

        buffer.writeu8(Result, ResultPosition, math.floor(Value / 16777216) % 256)
        buffer.writeu8(Result, ResultPosition + 1, math.floor(Value / 65536) % 256)
        buffer.writeu8(Result, ResultPosition + 2, math.floor(Value / 256) % 256)
        buffer.writeu8(Result, ResultPosition + 3, Value % 256)
        ResultPosition += 4
    end

    local DecodedString = buffer.tostring(Result)
	return OriginalLength and string.sub(DecodedString, 1, OriginalLength) or DecodedString
end
local function Decode85Range(EncodedString, StartPosition, Length)
	local AlphabetBuffer = buffer.fromstring(Base85Alphabet)
	local LookupTable = table.create(256, 0)
    for Index = 0, 84 do
		LookupTable[buffer.readu8(AlphabetBuffer, Index)] = Index
    end
    local FirstByte = StartPosition - 1
    local LastByte = FirstByte + Length - 1
    local Result = ""
    for BlockStart = FirstByte - FirstByte % 4, LastByte - LastByte % 4, 4 do
        local EncodedStart = BlockStart / 4 * 5 + 1
        local Byte1, Byte2, Byte3, Byte4, Byte5 = string.byte(EncodedString, EncodedStart, EncodedStart + 4)
        local Value = LookupTable[Byte1] * 52200625 + LookupTable[Byte2] * 614125 + LookupTable[Byte3] * 7225 + LookupTable[Byte4] * 85 + LookupTable[Byte5]
        local DecodedBlock = string.char(
            math.floor(Value / 16777216) % 256,
            math.floor(Value / 65536) % 256,
            math.floor(Value / 256) % 256,
            Value % 256
        )
        local BlockFirst = math.max(FirstByte - BlockStart, 0) + 1
        local BlockLast = math.min(LastByte - BlockStart + 1, 4)
        Result = Result .. string.sub(DecodedBlock, BlockFirst, BlockLast)
    end
    return Result
end
]=]

local DecoderSource = DecoderTemplate:gsub("__BIAS_ALPHABET__", function()
	return alphabet_expression(Alphabet)
end)

local function is_node(Value: any): boolean
    return type(Value) == "table" and type(Value.type) == "string"
end

local function walk_children(Node: table, Visit: (table, table, any) -> (), Parent: table?, Key: any)
    if Node.type == "FunctionDeclaration" and Node.MacroMetadata and Node.MacroMetadata.OMIT_CONSTANTS then
        return
    end
    for Index = 1, #Node do
        local Child = Node[Index]
        if is_node(Child) then
            Visit(Child, Node, Index)
            walk_children(Child, Visit, Node, Index)
        elseif type(Child) == "table" then
            walk_children(Child, Visit, Node, Index)
        end
    end
    for Field, Value in next, Node do
        if type(Field) == "string" then
            if is_node(Value) then
                Visit(Value, Node, Field)
                walk_children(Value, Visit, Node, Field)
            elseif type(Value) == "table" then
                walk_children(Value, Visit, Node, Field)
            end
        end
    end
end

local function make_decode_call(Encoded: string, Length: number): table
	local Key = math_random(1, 255)
    local Mojibaked = mojibake(xor_encode(Encoded, Key))
    return {
        type = "CallExpression",
        base = { type = "Identifier", name = "Decode85", isLocal = true },
        arguments = {
            {
                type = "CallExpression",
                base = { type = "Identifier", name = "XorDecode", isLocal = true },
                arguments = {
                    {
                        type = "CallExpression",
                        base = { type = "Identifier", name = "MojibakeDecode", isLocal = true },
                        arguments = {
                            { type = "StringLiteral", value = Mojibaked, raw = '"' .. Mojibaked .. '"' },
                        },
                    },
                    { type = "NumericLiteral", value = Key, raw = tostring(Key) },
                },
            },
            { type = "NumericLiteral", value = Length, raw = tostring(Length) },
        },
    }
end

EncryptStrings.Collected = {}
EncryptStrings.Seen = {}

function EncryptStrings:RegisterString(StringValue: string): number
    local Id = self.Seen[StringValue]
    if not Id then
        Id = #self.Collected + 1
        self.Collected[Id] = StringValue
        self.Seen[StringValue] = Id
    end
    return Id
end

function EncryptStrings:apply(ast: table, pipeline: table): table
    self.Collected = {}
    self.Seen = {}

    if pipeline.Config.Steps.Vmify and pipeline.Config.Steps.Vmify.Enabled then
        return ast
    end

    local function encrypt(Node)
        local Id = self:RegisterString(Node.value)
        for Key in next, Node do
            Node[Key] = nil
        end
        Node.type = "IndexExpression"
        Node.base = { type = "Identifier", name = "Strings", isLocal = true }
        Node.index = { type = "NumericLiteral", value = Id, raw = tostring(Id) }
        Node.indexer = "["
    end

    walk_children(ast, function(Node, Parent, Key)
        if Node.type ~= "StringLiteral" then
            return
        end

        if Parent.type == "StringCallExpression" and Key == "argument" then
            Parent.type = "CallExpression"
            Parent.arguments = { Node }
            Parent.argument = nil
        end

        if Parent.type == "MemberCallExpression" and Key == "argument" then
            Parent.type = "CallExpression"
            Parent.arguments = { Node }
            Parent.argument = nil
        end

            encrypt(Node)
        end)

    if #self.Collected == 0 then
        return ast
    end

	-- The decoder statements are spliced straight into the output AST and the
	-- later steps rewrite statements in place, so a cached decoder AST would hand
	-- the next obfuscation in the same process an already-transformed decoder
	-- (every run after the first then emits corrupt output). Parse it per run.
	local DecoderAst = Parser:Parse(DecoderSource)

	for _, Global in next, DecoderAst.globals do
        local Found = false
        for _, Existing in next, ast.globals do
            if Existing.name == Global.name then
                Found = true
                break
            end
        end
        if not Found then
            table_insert(ast.globals, Global)
        end
    end

    local DecoderCount = #DecoderAst.body
    for Index = #DecoderAst.body, 1, -1 do
        table_insert(ast.body, 1, DecoderAst.body[Index])
    end

    local Entries = {}
    for _, StringValue in next, self.Collected do
        local Encoded, Length = encode_85(StringValue)
        Entries[#Entries + 1] = {
            type = "TableValue",
            value = make_decode_call(Encoded, Length),
        }
    end

    local StringsDeclaration = {
        type = "LocalStatement",
        variables = { { type = "Identifier", name = "Strings", isLocal = true } },
        init = {
            {
                type = "TableConstructorExpression",
                fields = Entries,
            },
        },
    }

    table_insert(ast.body, DecoderCount + 1, StringsDeclaration)

    table_insert(pipeline.Tables, "Decode85")
    table_insert(pipeline.Tables, "XorDecode")
    table_insert(pipeline.Tables, "MojibakeDecode")
    table_insert(pipeline.Tables, "Strings")

    return ast
end

EncryptStrings.Encode85 = encode_85
EncryptStrings.CompressString = compress_string
EncryptStrings.Mojibake = mojibake
EncryptStrings.XorEncode = xor_encode
EncryptStrings.DecoderSource = DecoderSource
-- The shuffled alphabet the payloads above are written in. Callers that need to
-- decode with something other than the bundled DecoderSource read it from here
-- so both sides stay on the same alphabet.
EncryptStrings.Base85Alphabet = Alphabet
EncryptStrings.Alphabet = Alphabet
EncryptStrings.AlphabetExpression = alphabet_expression

return EncryptStrings
