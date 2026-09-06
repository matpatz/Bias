local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local FunctionInliner = StepHandler:AddStep("FunctionInliner")

local function is_node(Value: any): boolean
    return type(Value) == "table"
end

local function is_call_to(Node: table, Name: string): boolean
    local Base = Node.type == "CallExpression" and Node.base
    return is_node(Base) and Base.type == "Identifier" and Base.name == Name
end

local function get_function_name(Node: table): string?
    local Identifier = Node.identifier
    if is_node(Identifier) then
        return Identifier.name
    end
    return nil
end

local function clone(Value: any): any
    if not is_node(Value) then
        return Value
    end

    local Copy = {}
    for Key, Child in next, Value do
        Copy[Key] = clone(Child)
    end
    return Copy
end

local function walk(Node: any, Visitor: (table, table?, any?) -> (), Parent: table?, Key: any?)
    if not is_node(Node) then
        return
    end

    Visitor(Node, Parent, Key)
    for ChildKey, Child in next, Node do
        if ChildKey ~= "globals" and ChildKey ~= "comments" and ChildKey ~= "loc" then
            walk(Child, Visitor, Node, ChildKey)
        end
    end
end

local function is_local_function_assignment(Node: table): table?
    if Node.type ~= "LocalStatement" or #Node.variables ~= 1 or #Node.init ~= 1 then
        return nil
    end

    local Variable = Node.variables[1]
    local Function = Node.init[1]
    if not is_node(Variable) or Variable.type ~= "Identifier" or not is_node(Function) or Function.type ~= "FunctionDeclaration" then
        return nil
    end
    if Function.identifier ~= nil then
        return nil
    end

    return {
        Name = Variable.name,
        Function = Function,
    }
end

local function find_functions(Ast: table): {any}
    local Functions = {}
    walk(Ast, function(Node: table, Parent: table?, Key: any?)
        local Name = Node.type == "FunctionDeclaration" and get_function_name(Node)
        if Name then
            Functions[#Functions + 1] = {
                Name = Name,
                Function = Node,
                Parent = Parent,
                Key = Key,
            }
            return
        end

        local Assignment = is_local_function_assignment(Node)
        if Assignment then
            Assignment.Parent = Parent
            Assignment.Key = Key
            Functions[#Functions + 1] = Assignment
        end
    end)
    return Functions
end

local function is_recursive(Function: table): boolean
    local Recursive = false
    walk(Function.Function.body, function(Node: table)
        if is_call_to(Node, Function.Name) then
            Recursive = true
        end
    end)
    return Recursive
end

local function count_calls(Ast: table): table
    local Counts = {}
    walk(Ast, function(Node: table)
        local Base = Node.type == "CallExpression" and Node.base
        if is_node(Base) and Base.type == "Identifier" and Base.name then
            local Name = Base.name
            Counts[Name] = (Counts[Name] or 0) + 1
        end
    end)
    return Counts
end

local function remove_function(Function: table)
    if type(Function.Key) == "number" then
        table.remove(Function.Parent, Function.Key)
    else
        Function.Parent[Function.Key] = nil
    end
end

local function make_inline_call(Call: table, Function: table): table
    local InlineFunction = clone(Function.Function)
    InlineFunction.identifier = nil
    InlineFunction.isLocal = false
    InlineFunction.inParens = true

    return {
        type = "CallExpression",
        base = InlineFunction,
        arguments = clone(Call.arguments),
        loc = Call.loc,
    }
end

local function replace_calls(Node: any, Function: table)
    if not is_node(Node) then
        return
    end

    for Key, Child in next, Node do
        if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" and is_node(Child) then
            if is_call_to(Child, Function.Name) then
                Node[Key] = make_inline_call(Child, Function)
            else
                replace_calls(Child, Function)
            end
        end
    end
end

function FunctionInliner.process(Ast: table): table
    local Functions = find_functions(Ast)
    local CallCounts = count_calls(Ast)

    for FunctionIndex = #Functions, 1, -1 do
        local Function = Functions[FunctionIndex]
        Function.Recursive = is_recursive(Function)
        if not Function.Recursive then
            Function.CallCount = CallCounts[Function.Name] or 0
        else
            Function.CallCount = 0
        end
    end

    for FunctionIndex = #Functions, 1, -1 do
        local Function = Functions[FunctionIndex]
        if Function.CallCount > 0 then
            remove_function(Function)
            replace_calls(Ast, Function)
        end
    end
    return Ast
end

function FunctionInliner:apply(Ast: table, Pipeline: table): table
    return FunctionInliner.process(Ast)
end

return FunctionInliner
