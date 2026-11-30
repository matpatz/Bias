local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local GlobalProxyNames = ModuleHandler:GetModule("GlobalProxyNames")

local EncryptStrings = require("./EncryptStrings")
local ConstantArray = require("./ConstantArray")

local AddProto = StepHandler:AddStep("AddProto")
local Parser = ModuleHandler:GetModule("Parser")
local table_insert = table.insert
local table_remove = table.remove
local table_concat = table.concat

local function is_local_statement(Statement: table, Name: string): boolean
    return Statement.type == "LocalStatement"
        and #Statement.variables > 0
        and Statement.variables[1].name == Name
end

local function make_vararg(): table
    return { type = "VarargLiteral", value = "...", raw = "..." }
end

local function make_value(Node: table): table
    return { type = "TableValue", value = Node }
end

-- ConstantArray stores one encoded path per slot when it can (see
-- ConstantArray.EncodeBuiltinPath), and the resolver below rebuilds the real
-- values from the environment. `Encoded = false` means that run fell back to
-- plain expressions.
local function make_environment_value(Encoded: boolean): table
    if Encoded then
        return make_value({ type = "StringLiteral", value = ConstantArray.EncodeBuiltinPath(ConstantArray.CallMarker .. "getfenv") })
    end
    return make_value({ type = "CallExpression", base = { type = "Identifier", name = "getfenv", isLocal = false }, arguments = {} })
end

local function make_proxy_name_value(Name: string, Encoded: boolean): table
    if Encoded then
        return make_value({ type = "StringLiteral", value = ConstantArray.EncodeBuiltinPath(Name) })
    end
    return make_value({ type = "Identifier", name = Name, isLocal = false })
end

-- ConstantArray stores one encoded path per slot when it can, so the resolver
-- has to decode and resolve them - but it runs before the globals table exists
-- and cannot use anything that came out of it. It must therefore read nothing
-- by name: `("").sub/byte/char/find` reach the string library through the string
-- metatable, and the only modules it needs are looked up by character code so
-- no global name is ever spelled out.
--
-- The alphabet comes from EncryptStrings, so these paths are written in exactly
-- the same alphabet as every other payload the library emits.
local DecodeBuiltinPathsName = "DecodeBuiltinPaths"

-- Decodes one slot and resolves the path it describes against the environment.
-- The path is length prefixed, which also trims the base85 padding.
local function build_builtin_path_source(DataName: string, ResolvedName: string): string
    return table_concat({
        "local Sub, Byte, Char, Find = (\"\").sub, (\"\").byte, (\"\").char, (\"\").find",
        "local Environment = getfenv()",
        "local Concat = Environment[Char(116, 97, 98, 108, 101)][Char(99, 111, 110, 99, 97, 116)]",
        "local Alphabet = " .. EncryptStrings.AlphabetExpression(EncryptStrings.Base85Alphabet, "Concat"),
        "local Lookup = {}",
        "for Index = 1, #Alphabet do Lookup[Byte(Alphabet, Index)] = Index - 1 end",
        "local function " .. DecodeBuiltinPathsName .. "(Encoded)",
        "    local Parts = {}",
        "    for Position = 1, #Encoded, 5 do",
        "        local First, Second, Third, Fourth, Fifth = Byte(Encoded, Position, Position + 4)",
        "        local Value = Lookup[First] * 52200625 + Lookup[Second] * 614125 + Lookup[Third] * 7225 + Lookup[Fourth] * 85 + Lookup[Fifth]",
        "        Parts[#Parts + 1] = Char((Value - Value % 16777216) / 16777216 % 256, (Value - Value % 65536) / 65536 % 256, (Value - Value % 256) / 256 % 256, Value % 256)",
        "    end",
        "    return Concat(Parts)",
        "end",
        "local " .. ResolvedName .. " = {}",
        "do",
        "    for Index = 1, #" .. DataName .. " do",
        "        local Decoded = " .. DecodeBuiltinPathsName .. "(" .. DataName .. "[Index])",
        "        local Text = Sub(Decoded, 2, 1 + Byte(Decoded, 1))",
        "        local Called = Sub(Text, 1, 1) == \"" .. ConstantArray.CallMarker .. "\"",
        "        if Called then Text = Sub(Text, 2) end",
        "        local Split = Find(Text, \".\", 1, true)",
        "        local Value",
        -- A path the environment does not provide resolves to no value rather
        -- than being walked into: a global whose base is missing only exists on
        -- some hosts (Instance, game), and the code that uses it may be guarded
        -- so it is never reached. The plain-name branch below already leaves such
        -- a slot empty, and the member branch has to agree with it.
        "        if Split then",
        "            local Root = Environment[Sub(Text, 1, Split - 1)]",
        "            if Called and Root ~= nil then Root = Root() end",
        "            if Root ~= nil then Value = Root[Sub(Text, Split + 1)] end",
        "        else",
        "            Value = Environment[Text]",
        "            if Called and Value ~= nil then Value = Value() end",
        "        end",
        "        " .. ResolvedName .. "[Index] = Value",
        "    end",
        "end",
    }, "\n")
end

-- The resolver is parsed on its own, so its reference to the array declared
-- outside it is an identifier the parser has no scope for. Without marking it
-- the local renamer leaves the reference behind after renaming the array.
local function mark_local_references(Node: any, Name: string): ()
    if type(Node) ~= "table" then
        return
    end
    if Node.type == "Identifier" and Node.name == Name then
        Node.isLocal = true
        return
    end
    for Key, Value in next, Node do
        if Key ~= "globals" and Key ~= "comments" and type(Value) == "table" then
            mark_local_references(Value, Name)
        end
    end
end

local function make_globals_proxy(SourceName: string): table
    return {
        type = "LocalStatement",
        variables = {{ type = "Identifier", name = "Globals", isLocal = true }},
        init = {{
            type = "CallExpression",
            SkipReplace = true,
            base = { type = "Identifier", name = "setmetatable", isLocal = false },
            arguments = {
                { type = "TableConstructorExpression", fields = {} },
                {
                    type = "TableConstructorExpression",
                    fields = {
                        {
                            type = "MapValue",
                            key = { type = "Identifier", name = "__index", isLocal = false },
                            value = { type = "Identifier", name = SourceName, isLocal = true },
                        },
                        {
                            type = "MapValue",
                            key = { type = "Identifier", name = "__newindex", isLocal = false },
                            value = {
                                type = "FunctionDeclaration",
                                identifier = nil,
                                isLocal = false,
                                parameters = {
                                    { type = "Identifier", name = "_", isLocal = true },
                                    { type = "Identifier", name = "Key", isLocal = true },
                                    { type = "Identifier", name = "Value", isLocal = true },
                                },
                                body = {},
                            },
                        },
                    },
                },
            },
        }},
    }
end

local function replace_globals(Node: any, ExcludedIndexes: table)
    if type(Node) ~= "table" then
        return
    end

    if Node.type == "CallExpression" and not Node.SkipReplace and Node.base and Node.base.type == "Identifier" and not Node.base.isLocal then
        local Index = ExcludedIndexes[Node.base.name]
        if Index then
            Node.base = {
                type = "IndexExpression",
                base = { type = "Identifier", name = "Globals", isLocal = true },
                index = { type = "NumericLiteral", value = Index, raw = tostring(Index) },
                indexer = "[",
            }
        end
    end

    -- The name after the dot is a field, not a global reference, so it must not
    -- be rewritten (`buffer.tostring` matched tostring and became
    -- `buffer.Globals[30]`). ConstantArray already rewrote member accesses on a
    -- global base before this step runs, so only the base is left to visit.
    if Node.type == "MemberExpression" or Node.type == "MemberCallExpression" then
        replace_globals(Node.base, ExcludedIndexes)
        replace_globals(Node.arguments, ExcludedIndexes)
        return
    end

    -- Same for a table field name: rewriting the key of `{ type = 1 }` produced
    -- `{ Globals[36] = 1 }`, which is not valid Lua. `[type] = 1` is an
    -- expression key and still has to be visited.
    if Node.type == "MapValue" or Node.type == "TableKeyString" then
        replace_globals(Node.value, ExcludedIndexes)
        return
    end

    if Node.type == "Identifier" and not Node.isLocal then
        local Index = ExcludedIndexes[Node.name]
        if Index then
            for Field in next, Node do
                Node[Field] = nil
            end
            Node.type = "IndexExpression"
            Node.base = { type = "Identifier", name = "Globals", isLocal = true }
            Node.index = { type = "NumericLiteral", value = Index, raw = tostring(Index) }
            Node.indexer = "["
            return
        end
    end

    for _, Child in next, Node do
        if type(Child) == "table" then
            replace_globals(Child, ExcludedIndexes)
        end
    end
end

function AddProto:apply(Ast: table, Pipeline: table): table
    local OldBody = Ast.body
    Ast.body = {}

    local Proto = {
        type = "FunctionDeclaration",
        identifier = nil,
        isLocal = false,
        inParens = true,
        parameters = { make_vararg() },
        body = OldBody,
    }

    table_insert(Ast.body, {
        type = "ReturnStatement",
        arguments = {{
            type = "CallExpression",
            base = Proto,
            arguments = { make_vararg() },
        }},
    })

    for Index = #Ast.globals, 1, -1 do
        if GlobalProxyNames[Ast.globals[Index].name] then
            table_remove(Ast.globals, Index)
        end
    end

    local Encoded = Pipeline.BuiltinPathsEncoded == true

    local GlobalsDataStatement
    local GlobalsDataIndex
    for Index, Statement in next, OldBody do
        if is_local_statement(Statement, "Globals") then
            local Init = Statement.init[1]
            if Init and Init.type == "TableConstructorExpression" then
                Statement.variables[1].name = "_GlobalsData"
                table_insert(Init.fields, make_environment_value(Encoded))
                GlobalsDataStatement = Statement
                GlobalsDataIndex = Index
                break
            end
        end
    end

    if not GlobalsDataStatement then
        return Ast
    end

    local ResolvedName = Encoded and "GlobalsResolved" or "_GlobalsData"
    local Inserted = 1
    if Encoded then
        local ResolverAst = Parser:Parse(build_builtin_path_source("_GlobalsData", ResolvedName))
        -- Parsed on its own, so its reference to the array declared outside it is
        -- an identifier the parser has no scope for; without marking it the local
        -- renamer leaves the reference behind after renaming the array.
        mark_local_references(ResolverAst.body, "_GlobalsData")
        for _, Statement in next, ResolverAst.body do
            table_insert(OldBody, GlobalsDataIndex + Inserted, Statement)
            Inserted = Inserted + 1
        end
    end
    table_insert(OldBody, GlobalsDataIndex + Inserted, make_globals_proxy(ResolvedName))

    local Init = GlobalsDataStatement.init[1]
    local ExcludedIndexes = {}
    local BaseIndex = #Init.fields + 1
    for NameIndex, Name in next, GlobalProxyNames.Names do
        table_insert(Init.fields, make_proxy_name_value(Name, Encoded))
        ExcludedIndexes[Name] = BaseIndex + NameIndex - 1
    end

    for _, Statement in next, OldBody do
        if not (is_local_statement(Statement, "_GlobalsData") or is_local_statement(Statement, "Globals")) then
            replace_globals(Statement, ExcludedIndexes)
        end
    end

    return Ast
end

return AddProto
