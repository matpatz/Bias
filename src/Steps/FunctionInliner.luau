local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local FunctionInliner = StepHandler:AddStep("FunctionInliner")

local function IsNode(Value: any): boolean
    return type(Value) == "table"
end

local function IsCallTo(Node: table, Name: string): boolean
    local Base = Node.type == "CallExpression" and Node.base
    return IsNode(Base) and Base.type == "Identifier" and Base.name == Name
end

local function GetFunctionName(Node: table): string?
    local Identifier = Node.identifier
    if IsNode(Identifier) then
        return Identifier.name
    end
    return nil
end

local function Clone(Value: any): any
    if not IsNode(Value) then
        return Value
    end

    local Copy = {}
    for Key, Child in next, Value do
        Copy[Key] = Clone(Child)
    end
    return Copy
end

local function Walk(Node: any, Visitor: (table, table?, any?) -> (), Parent: table?, Key: any?)
    if not IsNode(Node) then
        return
    end

    Visitor(Node, Parent, Key)
    for ChildKey, Child in next, Node do
        if ChildKey ~= "globals" and ChildKey ~= "comments" and ChildKey ~= "loc" then
            Walk(Child, Visitor, Node, ChildKey)
        end
    end
end

local function IsLocalFunctionAssignment(Node: table): table?
    if Node.type ~= "LocalStatement" or #Node.variables ~= 1 or #Node.init ~= 1 then
        return nil
    end

    local Variable = Node.variables[1]
    local Function = Node.init[1]
    if not IsNode(Variable) or Variable.type ~= "Identifier" or not IsNode(Function) or Function.type ~= "FunctionDeclaration" then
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

local function FindFunctions(Ast: table): {any}
    local Functions = {}
    Walk(Ast, function(Node: table, Parent: table?, Key: any?)
        local Name = Node.type == "FunctionDeclaration" and GetFunctionName(Node)
        if Name then
            Functions[#Functions + 1] = {
                Name = Name,
                Function = Node,
                Parent = Parent,
                Key = Key,
            }
            return
        end

        local Assignment = IsLocalFunctionAssignment(Node)
        if Assignment then
            Assignment.Parent = Parent
            Assignment.Key = Key
            Functions[#Functions + 1] = Assignment
        end
    end)
    return Functions
end

local function IsRecursive(Function: table): boolean
    local Recursive = false
    Walk(Function.Function.body, function(Node: table)
        if IsCallTo(Node, Function.Name) then
            Recursive = true
        end
    end)
    return Recursive
end

local function CountCalls(Ast: table): table
    local Counts = {}
    Walk(Ast, function(Node: table)
        local Base = Node.type == "CallExpression" and Node.base
        if IsNode(Base) and Base.type == "Identifier" and Base.name then
            local Name = Base.name
            Counts[Name] = (Counts[Name] or 0) + 1
        end
    end)
    return Counts
end

local function RemoveFunction(Function: table)
    if type(Function.Key) == "number" then
        table.remove(Function.Parent, Function.Key)
    else
        Function.Parent[Function.Key] = nil
    end
end

local function MakeInlineCall(Call: table, Function: table): table
    local InlineFunction = Clone(Function.Function)
    InlineFunction.identifier = nil
    InlineFunction.isLocal = false
    InlineFunction.inParens = true

    return {
        type = "CallExpression",
        base = InlineFunction,
        arguments = Clone(Call.arguments),
        loc = Call.loc,
    }
end

local function ReplaceCalls(Node: any, Function: table)
    if not IsNode(Node) then
        return
    end

    for Key, Child in next, Node do
        if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" and IsNode(Child) then
            if IsCallTo(Child, Function.Name) then
                Node[Key] = MakeInlineCall(Child, Function)
            else
                ReplaceCalls(Child, Function)
            end
        end
    end
end

function FunctionInliner.process(Ast: table): table
    local Functions = FindFunctions(Ast)
    local CallCounts = CountCalls(Ast)

    for FunctionIndex = #Functions, 1, -1 do
        local Function = Functions[FunctionIndex]
        Function.Recursive = IsRecursive(Function)
        if not Function.Recursive then
            Function.CallCount = CallCounts[Function.Name] or 0
        else
            Function.CallCount = 0
        end
    end

    for FunctionIndex = #Functions, 1, -1 do
        local Function = Functions[FunctionIndex]
        if Function.CallCount > 0 then
            RemoveFunction(Function)
            ReplaceCalls(Ast, Function)
        end
    end
    return Ast
end

function FunctionInliner:apply(Ast: table, Pipeline: table): table
    return FunctionInliner.process(Ast)
end

return FunctionInliner
