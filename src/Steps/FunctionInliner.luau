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

local function is_called_in_loop(Ast: table, Name: string): boolean
    local function visit(Node: any, LoopDepth: number): boolean
        if not is_node(Node) then
            return false
        end
        if LoopDepth > 0 and is_call_to(Node, Name) then
            return true
        end

        local ChildLoopDepth = LoopDepth
        if Node.type == "NumericForStatement"
            or Node.type == "ForNumericStatement"
            or Node.type == "GenericForStatement"
            or Node.type == "ForGenericStatement"
            or Node.type == "WhileStatement"
            or Node.type == "RepeatStatement" then
            ChildLoopDepth += 1
        end

        for Key, Child in next, Node do
            if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" and type(Child) == "table" then
                if visit(Child, ChildLoopDepth) then
                    return true
                end
            end
        end
        return false
    end

    return visit(Ast, 0)
end

local function is_simple_function(Function: table): boolean
    local Body = Function.Function.body or {}
    if #Body ~= 1 or Body[1].type ~= "ReturnStatement" then
        return false
    end

    local Parameters = {}
    for _, Parameter in next, Function.Function.parameters or {} do
        if Parameter.type == "Identifier" then
            Parameters[Parameter.name] = true
        end
    end

    local HasCapturedLocal = false
    local function inspect(Node: any)
        if not is_node(Node) or HasCapturedLocal then
            return
        end
        if Node.type == "Identifier" and Node.isLocal and not Parameters[Node.name] then
            HasCapturedLocal = true
            return
        end
        for _, Child in next, Node do
            if type(Child) == "table" then
                inspect(Child)
            end
        end
    end
    inspect(Body[1].arguments and Body[1].arguments[1])
    return not HasCapturedLocal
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

local function make_inline_expression(Call: table, Function: table): table
    local ReturnStatement = Function.Function.body[1]
    local Expression = clone(ReturnStatement.arguments[1])
    local Parameters = Function.Function.parameters or {}
    local Arguments = Call.arguments or {}

    local function substitute(Node: any)
        if not is_node(Node) then
            return
        end
        if Node.type == "Identifier" and Node.isLocal then
            for Index, Parameter in next, Parameters do
                if Parameter.type == "Identifier" and Parameter.name == Node.name and Arguments[Index] then
                    for Field in next, Node do
                        Node[Field] = nil
                    end
                    local Replacement = clone(Arguments[Index])
                    for Field, Value in next, Replacement do
                        Node[Field] = Value
                    end
                    return
                end
            end
        end
        for _, Child in next, Node do
            if type(Child) == "table" then
                substitute(Child)
            end
        end
    end

    substitute(Expression)
    Expression.loc = Call.loc
    return Expression
end

local function replace_calls(Node: any, Function: table)
    if not is_node(Node) then
        return
    end

    for Key, Child in next, Node do
        if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" and is_node(Child) then
            if is_call_to(Child, Function.Name) then
                Node[Key] = is_simple_function(Function)
                    and make_inline_expression(Child, Function)
                    or make_inline_call(Child, Function)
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
            Function.CalledInLoop = is_called_in_loop(Ast, Function.Name)
        else
            Function.CallCount = 0
            Function.CalledInLoop = false
        end
    end

    for FunctionIndex = #Functions, 1, -1 do
        local Function = Functions[FunctionIndex]
        if Function.CallCount == 1 and (not Function.CalledInLoop or is_simple_function(Function)) then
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
