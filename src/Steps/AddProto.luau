local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local table_insert, table_remove = table.insert, table.remove

local AddProto = StepHandler:AddStep("AddProto")

local ExcludedGlobals = {
    rawequal = true, typeof = true, tostring = true, error = true, pcall = true, setmetatable = true, tonumber = true, Numbers = true, unpack = true, type = true, pairs = true,
    getmetatable = true, collectgarbage = true, rawget = true, loadstring = true, _VERSION = true, next = true, newproxy = true,
}

function AddProto:apply(ast: table, pipeline: table): table
    local OldBody = ast.body
    ast.body = {}

    local Parameters = {
        { type = "VarargLiteral", value = "...", raw = "..." },
    }

    local Proto = {
        type = "FunctionDeclaration",
        identifier = nil,
        isLocal = false,
        inParens = true,
        parameters = Parameters,
        body = OldBody,
    }

    -- Wrap as `return (function(...) <body> end)(...)` so a top-level `return`
    -- in the wrapped program is not discarded. The main proto must propagate
    -- the wrapper's result (e.g. module tables) instead of dropping it.
    local Invoke = {
        type = "ReturnStatement",
        arguments = {
            {
                type = "CallExpression",
                base = Proto,
                arguments = {
                    { type = "VarargLiteral", value = "...", raw = "..." },
                },
            },
        },
    }

    table_insert(ast.body, Invoke)

    for Index = #ast.globals, 1, -1 do
        if ExcludedGlobals[ast.globals[Index].name] then
            table_remove(ast.globals, Index)
        end
    end

    for _, Statement in next, OldBody do
        if Statement.type == "LocalStatement" and #Statement.variables > 0 and Statement.variables[1].name == "Globals" then
            local Init = Statement.init[1]
            if Init and Init.type == "TableConstructorExpression" then
                Statement.variables[1].name = "_GlobalsData"

                local StatementIndex
                for Index, Stmt in next, OldBody do
                    if Stmt == Statement then
                    	StatementIndex = Index; break
                    end
                end

                table_insert(Init.fields, {
                    type = "TableValue",
                    value = {
                        type = "CallExpression",
                        base = { type = "Identifier", name = "getfenv", isLocal = false },
                        arguments = {},
                    },
                })

                local ProxyStatement = {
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
                                    {
                                        type = "MapValue",
                                        key = { type = "Identifier", name = "__len", isLocal = false },
                                        value = {
                                            type = "FunctionDeclaration",
                                            identifier = nil,
                                            isLocal = false,
                                            parameters = {},
                                            body = {
                                                {
                                                    type = "ReturnStatement",
                                                    arguments = {{ type = "NumericLiteral", value = 0, raw = "0" }},
                                                },
                                            },
                                        },
                                    },
                                },
                            },
                        },
                    }},
                }
                table_insert(OldBody, StatementIndex + 1, ProxyStatement)
            end
            break
        end
    end

    for _, Statement in next, OldBody do
        if Statement.type == "LocalStatement" and #Statement.variables > 0 and Statement.variables[1].name == "_GlobalsData" then
            local Init = Statement.init[1]
            if Init and Init.type == "TableConstructorExpression" then
                local ExtraGlobals = { "typeof", "rawequal", "tostring", "error", "pcall", "setmetatable", "tonumber", "unpack", "type", "pairs", "next", "getmetatable", "collectgarbage", "rawget", "loadstring", "_VERSION", "newproxy", "setfenv", "rawset" }
                local BaseIndex = #Init.fields + 1
                for Index, Name in next, ExtraGlobals do
                    table_insert(Init.fields, {
                        type = "TableValue",
                        value = {
                            type = "Identifier",
                            name = Name,
                            isLocal = false,
                        },
                    })
                end
                local ExcludedIndex = {}
                for Index, Name in next, ExtraGlobals do
                    ExcludedIndex[Name] = BaseIndex + Index - 1
                end
                local function WalkReplace(Node: any)
                    if type(Node) ~= "table" then
                    	return
                    end
                    if Node.type == "CallExpression" and not Node.SkipReplace and Node.base and Node.base.type == "Identifier" and not Node.base.isLocal then
                        local Idx = ExcludedIndex[Node.base.name]
                        if Idx then
                            Node.base = {
                                type = "IndexExpression",
                                base = { type = "Identifier", name = "Globals", isLocal = true },
                                index = { type = "NumericLiteral", value = Idx, raw = tostring(Idx) },
                                indexer = "[",
                            }
                        end
                    end
                    if Node.type == "Identifier" and not Node.isLocal then
                        local Idx = ExcludedIndex[Node.name]
                        if Idx then
                            for Key in next, Node do Node[Key] = nil end
                            Node.type = "IndexExpression"
                            Node.indexer = "["
                            Node.base = { type = "Identifier", name = "Globals", isLocal = true }
                            Node.index = { type = "NumericLiteral", value = Idx, raw = tostring(Idx) }
                            return
                        end
                    end
                    if Node.type == "Identifier" and Node.name == "Numbers" and not Node.isLocal then
                        Node.isLocal = true
                    end
                    for _, Value in next, Node do
                        if type(Value) == "table" then
                        	WalkReplace(Value)
                        end
                    end
                end
                for _, Stmt in next, OldBody do
                    if Stmt.type == "LocalStatement" and #Stmt.variables > 0 then
                        local VarName = Stmt.variables[1].name
                        if VarName == "_GlobalsData" or VarName == "Globals" then
                            continue
                        end
                    end
                    WalkReplace(Stmt)
                end
            end
            break
        end
    end

    return ast
end

return AddProto
