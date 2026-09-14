local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local GlobalProxyNames = ModuleHandler:GetModule("GlobalProxyNames")

local AddProto = StepHandler:AddStep("AddProto")
local table_insert = table.insert
local table_remove = table.remove

local function is_local_statement(Statement: table, Name: string): boolean
    return Statement.type == "LocalStatement"
        and #Statement.variables > 0
        and Statement.variables[1].name == Name
end

local function make_vararg(): table
    return { type = "VarargLiteral", value = "...", raw = "..." }
end

local function make_globals_proxy(): table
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
                            value = { type = "Identifier", name = "_GlobalsData", isLocal = true },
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

    local GlobalsDataStatement
    local GlobalsDataIndex
    for Index, Statement in next, OldBody do
        if is_local_statement(Statement, "Globals") then
            local Init = Statement.init[1]
            if Init and Init.type == "TableConstructorExpression" then
                Statement.variables[1].name = "_GlobalsData"
                table_insert(Init.fields, {
                    type = "TableValue",
                    value = {
                        type = "CallExpression",
                        base = { type = "Identifier", name = "getfenv", isLocal = false },
                        arguments = {},
                    },
                })
                GlobalsDataStatement = Statement
                GlobalsDataIndex = Index
                break
            end
        end
    end

    if not GlobalsDataStatement then
        return Ast
    end

    table_insert(OldBody, GlobalsDataIndex + 1, make_globals_proxy())

    local Init = GlobalsDataStatement.init[1]
    local ExcludedIndexes = {}
    local BaseIndex = #Init.fields + 1
    for NameIndex, Name in next, GlobalProxyNames.Names do
        table_insert(Init.fields, {
            type = "TableValue",
            value = { type = "Identifier", name = Name, isLocal = false },
        })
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
