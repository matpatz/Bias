local ModuleHandler = require("../Modules/ModuleHandler")
local GlobalProxyNames = ModuleHandler:GetModule("GlobalProxyNames")

local StepHandler = ModuleHandler:GetModule("StepHandler")
local ConstantArray = StepHandler:AddStep("ConstantArray")

local EncryptStrings = require("./EncryptStrings")

local table_insert = table.insert
local string_char = string.char

local function is_node(Value: any): boolean
    return type(Value) == "table" and type(Value.type) == "string"
end

local function deep_copy(Node: any): any
    if type(Node) ~= "table" then
        return Node
    end
    local Copy = {}
    for Key, Value in next, Node do
        Copy[Key] = deep_copy(Value)
    end
    return Copy
end

local function is_global_base(Node: table): boolean
    if Node.type == "Identifier" then
        return Node.isLocal == false
    end
    if Node.type == "CallExpression" and Node.base and Node.base.type == "Identifier" then
        return Node.base.isLocal == false
    end
    return false
end

local function base_global_name(Node: table): string?
    if Node.type == "Identifier" then
        return Node.name
    end
    if Node.type == "CallExpression" and Node.base and Node.base.type == "Identifier" then
        return Node.base.name
    end
    return nil
end

local function is_excluded_global(Node: table, UseAddProto: boolean): boolean
    local Name = base_global_name(Node)
    return UseAddProto and Name ~= nil and GlobalProxyNames[Name] == true
end

local function member_key(Node: table): string?
    local BaseName = base_global_name(Node.base)
    if not BaseName then
        return nil
    end
    return BaseName .. "." .. Node.identifier.name
end

-- A global reached through a call ("getfenv().SomeField") is stored as a path
-- whose first character is this marker; no identifier can start with it.
local CallMarker = "#"

ConstantArray.CallMarker = CallMarker

-- Slots are stored as base85 over a length-prefixed path, using the same
-- encoder and the same shuffled alphabet the string library already ships for
-- its own payloads, so the array never spells a builtin name and the emitted
-- blobs are indistinguishable from any other encoded string.
function ConstantArray.EncodeBuiltinPath(Path: string): string
    return EncryptStrings.Encode85(string_char(#Path) .. Path)
end

-- The collected entry is stored as the name that rebuilds it at runtime, so a
-- plain value is written down as a path instead of as the expression itself:
-- "table.member", "member" or "#table.member" when the base is called first.
-- A node that is not a global path has no name, and then the whole run keeps
-- the readable form.
local function entry_path(Node: table): string?
    if Node.type == "Identifier" then
        if Node.isLocal then
            return nil
        end
        return Node.name
    end

    if Node.type ~= "MemberExpression" then
        return nil
    end

    local MemberName = Node.identifier and Node.identifier.name
    if MemberName == nil then
        return nil
    end

    local Base = Node.base
    if Base.type == "Identifier" then
        if Base.isLocal then
            return nil
        end
        return Base.name .. "." .. MemberName
    end

    if
        Base.type == "CallExpression"
        and Base.base
        and Base.base.type == "Identifier"
        and not Base.base.isLocal
        and #(Base.arguments or {}) == 0
    then
        return CallMarker .. Base.base.name .. "." .. MemberName
    end

    return nil
end

-- The emitted resolver decodes every slot of the array, and AddProto appends
-- the proxy names plus a getfenv() slot to it afterwards, so either every path
-- the run will ever hold is a nameable path or none of them are.
local function collect_builtin_paths(Collected: { table }): { string }?
    local Paths = {}
    for Index, OriginalNode in next, Collected do
        local Path = entry_path(OriginalNode)
        if Path == nil then
            return nil
        end
        Paths[Index] = Path
    end
    return Paths
end

function ConstantArray:apply(ast: table, pipeline: table): table
    local Collected, IndexByKey, Nodes = {}, {}, {}
    local UseAddProto = pipeline.Config.Steps.AddProto.Enabled ~= false

    local function visit(Node)
        if
            Node.type == "MemberExpression"
            and is_global_base(Node.base)
            and not is_excluded_global(Node.base, UseAddProto)
        then
            local Key = member_key(Node)
            if Key then
                if not IndexByKey[Key] then
                    IndexByKey[Key] = #Collected + 1
                    Collected[IndexByKey[Key]] = Node
                end
                table_insert(Nodes, Node)
            end
        elseif
            Node.type == "CallExpression"
            and Node.base
            and Node.base.type == "Identifier"
            and Node.base.isLocal == false
            and not is_excluded_global(Node.base, UseAddProto)
        then
            local BaseName = Node.base.name
            if not IndexByKey[BaseName] then
                IndexByKey[BaseName] = #Collected + 1
                Collected[IndexByKey[BaseName]] = Node.base
            end
            table_insert(Nodes, Node.base)
        end
    end

    -- DEBUG: dump collected keys
    local function debug_dump()
        local Keys = {}
        for K in next, IndexByKey do Keys[#Keys+1] = K end
        table.sort(Keys)
        warn("[ConstantArray] collected", #Collected, "keys:", table.concat(Keys, ", "))
    end

    local function walk(Node)
        for Index = 1, #Node do
            local Child = Node[Index]
            if is_node(Child) then
                visit(Child)
                walk(Child)
            elseif type(Child) == "table" then
                walk(Child)
            end
        end
        for Field, Value in next, Node do
            if type(Field) == "string" then
                if is_node(Value) then
                    visit(Value)
                    walk(Value)
                elseif type(Value) == "table" then
                    walk(Value)
                end
            end
        end
    end

    walk(ast)

    if #Collected == 0 then
        return ast
    end

    local SeenGlobals = {}
    for _, Global in next, ast.globals do
        SeenGlobals[Global.name] = true
    end

    local BuiltinPaths = UseAddProto and collect_builtin_paths(Collected) or nil

    local Entries = {}
    for Index, OriginalNode in next, Collected do
        local Value
        if BuiltinPaths then
            Value = { type = "StringLiteral", value = ConstantArray.EncodeBuiltinPath(BuiltinPaths[Index]) }
        else
            Value = deep_copy(OriginalNode)
        end
        Entries[Index] = {
            type = "TableValue",
            value = Value,
        }

        if OriginalNode.type == "MemberExpression" then
            local BaseName = base_global_name(OriginalNode.base)
            if BaseName and not SeenGlobals[BaseName] then
                SeenGlobals[BaseName] = true
                table_insert(ast.globals, { type = "Identifier", name = BaseName, isLocal = false })
            end
        else
            local BaseName = OriginalNode.name
            if BaseName and not SeenGlobals[BaseName] then
                SeenGlobals[BaseName] = true
                table_insert(ast.globals, { type = "Identifier", name = BaseName, isLocal = false })
            end
        end
    end

    for _, Node in next, Nodes do
        local Key
        if Node.type == "MemberExpression" then
            Key = member_key(Node)
        else
            Key = Node.name
        end
        local Id = IndexByKey[Key]
        for Field in next, Node do
            Node[Field] = nil
        end
        Node.type = "IndexExpression"
        Node.base = { type = "Identifier", name = "Globals", isLocal = true }
        Node.index = { type = "NumericLiteral", value = Id, raw = tostring(Id) }
        Node.indexer = "["
    end

    local GlobalsDeclaration = {
        type = "LocalStatement",
        variables = { { type = "Identifier", name = "Globals", isLocal = true } },
        init = {
            {
                type = "TableConstructorExpression",
                fields = Entries,
            },
        },
    }

    table_insert(ast.body, 1, GlobalsDeclaration)

    pipeline.Tables = pipeline.Tables or {}
    table_insert(pipeline.Tables, 1, "Globals")

    -- AddProto appends the proxy names to this same array and emits the
    -- resolver, so it has to know whether this run wrote paths or plain values.
    pipeline.BuiltinPathsEncoded = BuiltinPaths ~= nil

    return ast
end

return ConstantArray

