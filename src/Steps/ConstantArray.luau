local ModuleHandler = require("../Modules/ModuleHandler")
local GlobalProxyNames = ModuleHandler:GetModule("GlobalProxyNames")

local StepHandler = ModuleHandler:GetModule("StepHandler")
local ConstantArray = StepHandler:AddStep("ConstantArray")

local table_insert = table.insert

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

    local Entries = {}
    for Index, OriginalNode in next, Collected do
        Entries[Index] = {
            type = "TableValue",
            value = deep_copy(OriginalNode),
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

    return ast
end

return ConstantArray
