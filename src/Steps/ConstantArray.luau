local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local ConstantArray = StepHandler:AddStep("ConstantArray")
local table_insert = table.insert

local function IsNode(Value: any): boolean
    return type(Value) == "table" and type(Value.type) == "string"
end

local function DeepCopy(Node: any): any
    if type(Node) ~= "table" then
        return Node
    end
    local Copy = {}
    for Key, Value in next, Node do
        Copy[Key] = DeepCopy(Value)
    end
    return Copy
end

local function IsGlobalBase(Node: table): boolean
    if Node.type == "Identifier" then
        return Node.isLocal == false
    end
    if Node.type == "CallExpression" and Node.base and Node.base.type == "Identifier" then
        return Node.base.isLocal == false
    end
    return false
end

local function BaseGlobalName(Node: table): string?
    if Node.type == "Identifier" then
        return Node.name
    end
    if Node.type == "CallExpression" and Node.base and Node.base.type == "Identifier" then
        return Node.base.name
    end
    return nil
end

local function MemberKey(Node: table): string?
    local BaseName = BaseGlobalName(Node.base)
    if not BaseName then
        return nil
    end
    return BaseName .. "." .. Node.identifier.name
end

function ConstantArray:apply(ast: table, pipeline: table): table
    local Collected, IndexByKey, Nodes = {}, {}, {}

    local function Visit(Node)
        if
            Node.type == "MemberExpression"
            and IsGlobalBase(Node.base)
        then
            local Key = MemberKey(Node)
            if Key then
                if not IndexByKey[Key] then
                    IndexByKey[Key] = #Collected + 1
                    Collected[IndexByKey[Key]] = Node
                end
                table_insert(Nodes, Node)
            end
        end
    end

    local function Walk(Node)
        for Index = 1, #Node do
            local Child = Node[Index]
            if IsNode(Child) then
                Visit(Child)
                Walk(Child)
            elseif type(Child) == "table" then
                Walk(Child)
            end
        end
        for Field, Value in next, Node do
            if type(Field) == "string" then
                if IsNode(Value) then
                    Visit(Value)
                    Walk(Value)
                elseif type(Value) == "table" then
                    Walk(Value)
                end
            end
        end
    end

    Walk(ast)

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
            value = DeepCopy(OriginalNode),
        }

        local BaseName = BaseGlobalName(OriginalNode.base)
        if BaseName and not SeenGlobals[BaseName] then
            SeenGlobals[BaseName] = true
            table_insert(ast.globals, { type = "Identifier", name = BaseName, isLocal = false })
        end
    end

    for _, Node in next, Nodes do
        local Key = MemberKey(Node)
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
