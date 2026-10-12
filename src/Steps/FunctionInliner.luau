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

-- Collects the identifiers the parser marked as local declarations, so a usage
-- count can tell a declaration apart from a reference to it.
local function collect_declarations(Ast: table): { [table]: boolean }
    local Declarations = {}

    local function mark_identifier(Node: any)
        if is_node(Node) and Node.type == "Identifier" and Node.isLocal then
            Declarations[Node] = true
        end
    end

    local function mark_variables(Variables: { any }?)
        for _, Variable in next, Variables or {} do
            mark_identifier(Variable)
        end
    end

    walk(Ast, function(Node: table)
        local NodeType = Node.type
        if NodeType == "LocalStatement" then
            mark_variables(Node.variables)
        elseif NodeType == "FunctionDeclaration" or NodeType == "FunctionExpression" then
            if Node.isLocal then
                mark_identifier(Node.identifier)
            end
            mark_variables(Node.parameters)
        elseif NodeType == "NumericForStatement" then
            mark_identifier(Node.variable)
        elseif NodeType == "GenericForStatement" then
            mark_variables(Node.variables)
        end
    end)

    return Declarations
end

-- Counts, per local name, how often it is declared, referenced and called. The
-- inliner matches functions by name, so a name is only safe to inline when it is
-- declared exactly once and every reference to it is a local call: a global call
-- of the same name, or a reference that hands the function somewhere (such as a
-- callback argument), has to keep the declaration alive.
local function collect_name_usage(Ast: table): { [string]: any }
    local DeclarationNodes = collect_declarations(Ast)
    local Usage = {}

    local function record(Name: string): table
        local Entry = Usage[Name]
        if Entry == nil then
            Entry = { Declarations = 0, References = 0, Calls = 0 }
            Usage[Name] = Entry
        end
        return Entry
    end

    walk(Ast, function(Node: table)
        if Node.type == "Identifier" and Node.isLocal then
            local Entry = record(Node.name)
            if DeclarationNodes[Node] then
                Entry.Declarations += 1
            else
                Entry.References += 1
            end
            return
        end

        local Base = Node.type == "CallExpression" and Node.base
        if is_node(Base) and Base.type == "Identifier" and Base.isLocal then
            record(Base.name).Calls += 1
        end
    end)

    return Usage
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
        -- The wrapper is still a call, so it has to keep the call site's
        -- parentheses: `(F())` truncates the result to one value and that has to
        -- survive the rewrite.
        inParens = Call.inParens,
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
    -- Keep the call site's parentheses: `(F())` truncates the result to one value.
    Expression.inParens = Call.inParens or Expression.inParens
    return Expression
end

-- A parenthesized expression is truncated to one value, so a call site wrapped in
-- parentheses must not be treated as expanding even when the expression inside
-- would expand.
local function is_multi_value(Node: any): boolean
    if not is_node(Node) or Node.inParens then
        return false
    end
    local NodeType = Node.type
    return NodeType == "CallExpression"
        or NodeType == "MemberCallExpression"
        or NodeType == "StringCallExpression"
        or NodeType == "VarargLiteral"
end

local function body_uses_vararg(Function: table): boolean
    local UsesVararg = false
    walk(Function.Function.body, function(Node: table)
        if Node.type == "VarargLiteral" then
            UsesVararg = true
        end
    end)
    return UsesVararg
end

local function named_parameter_count(Function: table): number
    local Count = 0
    for _, Parameter in next, Function.Function.parameters or {} do
        if Parameter.type == "Identifier" then
            Count += 1
        end
    end
    return Count
end

-- Splicing the returned expression in place of the call is only equivalent to
-- calling the function when nothing about the call's arity is lost: the body has
-- to return exactly one value, must not read `...` (it belongs to the enclosing
-- function, not to the inlined one), and every named parameter needs an argument
-- that yields exactly one value, or the parameter would read an expanded tail.
-- A statement call also has to stay a call, since a bare expression is not a
-- statement. Everything else keeps the call wrapper, which is always faithful.
local function can_splice_expression(Call: table, Function: table): boolean
    local Body = Function.Function.body or {}
    if #Body ~= 1 or Body[1].type ~= "ReturnStatement" then
        return false
    end
    local Returns = Body[1].arguments or {}
    if #Returns ~= 1 or is_multi_value(Returns[1]) then
        return false
    end
    if body_uses_vararg(Function) then
        return false
    end
    local Arguments = Call.arguments or {}
    if #Arguments ~= named_parameter_count(Function) then
        return false
    end
    for _, Argument in next, Arguments do
        if is_multi_value(Argument) then
            return false
        end
    end
    return true
end

local function replace_calls(Node: any, Function: table)
    if not is_node(Node) then
        return
    end

    for Key, Child in next, Node do
        if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" and is_node(Child) then
            if is_call_to(Child, Function.Name) and Child.base.isLocal then
                Node[Key] = is_simple_function(Function)
                    and Node.type ~= "CallStatement"
                    and can_splice_expression(Child, Function)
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
    local Usage = collect_name_usage(Ast)

    for FunctionIndex = #Functions, 1, -1 do
        local Function = Functions[FunctionIndex]
        Function.Recursive = is_recursive(Function)
        if not Function.Recursive then
            local Entry = Usage[Function.Name]
            Function.Inlinable = Entry ~= nil
                and Entry.Declarations == 1
                and Entry.Calls == 1
                and Entry.References == Entry.Calls
            Function.CalledInLoop = is_called_in_loop(Ast, Function.Name)
        else
            Function.Inlinable = false
            Function.CalledInLoop = false
        end
    end

    for FunctionIndex = #Functions, 1, -1 do
        local Function = Functions[FunctionIndex]
        if Function.Inlinable and (not Function.CalledInLoop or is_simple_function(Function)) then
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
