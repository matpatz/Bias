local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local BoolToExpression = StepHandler:AddStep("BoolToExpression")

local Random = math.random
local table_insert = table.insert

local function NumNode(Value: number): table
    return {
        type = "NumericLiteral",
        value = Value,
        raw = tostring(Value),
    }
end

local function BinOp(Operator: string, Left: table, Right: table): table
    return {
        type = "BinaryExpression",
        operator = Operator,
        left = Left,
        right = Right,
    }
end

local function LogOp(Operator: string, Left: table, Right: table): table
    return {
        type = "LogicalExpression",
        operator = Operator,
        left = Left,
        right = Right,
    }
end

local function GenerateComplexOp(TargetBool: boolean, Depth: number): table
    Depth = Depth or 0
    if Depth > 2 then
        local Anchor = Random(1, 10000)
        if TargetBool then
            return BinOp("==", NumNode(Anchor), NumNode(Anchor))
        else
            return BinOp("~=", NumNode(Anchor), NumNode(Anchor))
        end
    end

    local Strategy = Random(1, 4)
    if Strategy == 1 then
        local OperandA = Random(1, 100)
        local OperandB = Random(1, 100)
        local Sum = OperandA + OperandB
        local Offset = TargetBool and 0 or Random(1, 10)
        return BinOp("==", BinOp("+", NumNode(OperandA), NumNode(OperandB)), NumNode(Sum + Offset))
    elseif Strategy == 2 then
        local Inner = GenerateComplexOp(not TargetBool, Depth + 1)
        Inner.inParens = true
        return {
            type = "UnaryExpression",
            operator = "not",
            argument = Inner
        }
    elseif Strategy == 3 then
        if TargetBool then
            if Random(1, 2) == 1 then
                return LogOp("and", GenerateComplexOp(true, Depth + 1), GenerateComplexOp(true, Depth + 1))
            else
                return LogOp("or", GenerateComplexOp(true, Depth + 1), GenerateComplexOp(false, Depth + 1))
            end
        else
            if Random(1, 2) == 1 then
                return LogOp("or", GenerateComplexOp(false, Depth + 1), GenerateComplexOp(false, Depth + 1))
            else
                return LogOp("and", GenerateComplexOp(false, Depth + 1), GenerateComplexOp(true, Depth + 1))
            end
        end
    else
        local OperandA = Random(1, 1000)
        local OperandB = Random(1, 1000)
        if OperandA == OperandB then
        	OperandB = OperandB + 1
        end
        if TargetBool then
            if OperandA > OperandB then return BinOp(">", NumNode(OperandA), NumNode(OperandB))
            else return BinOp("<", NumNode(OperandA), NumNode(OperandB)) end
        else
            if OperandA > OperandB then return BinOp("<", NumNode(OperandA), NumNode(OperandB))
            else return BinOp(">", NumNode(OperandA), NumNode(OperandB)) end
        end
    end
end

local function GenerateTrueExpression(): table
    return GenerateComplexOp(true, 0)
end

local function GenerateFalseExpression(): table
    return GenerateComplexOp(false, 0)
end

local function IsNode(Value: any): boolean
    return type(Value) == "table" and type(Value.type) == "string"
end

local function CollectLiterals(Node: table, Accumulator: {table})
    if Node.type == "FunctionDeclaration" and Node.MacroMetadata and Node.MacroMetadata.OMIT_CONSTANTS then
        return
    end
    for Index = 1, #Node do
        local Child = Node[Index]
        if IsNode(Child) then
            if Child.type == "BooleanLiteral" then
                table_insert(Accumulator, Child)
            end
            CollectLiterals(Child, Accumulator)
        elseif type(Child) == "table" then
            CollectLiterals(Child, Accumulator)
        end
    end
    for Field, Value in next, Node do
        if type(Field) == "string" then
            if IsNode(Value) then
                if Value.type == "BooleanLiteral" then
                    table_insert(Accumulator, Value)
                end
                CollectLiterals(Value, Accumulator)
            elseif type(Value) == "table" then
                CollectLiterals(Value, Accumulator)
            end
        end
    end
end

function BoolToExpression:apply(ast: table, pipeline: table): table
    local Literals = {}
    CollectLiterals(ast, Literals)

    for _, Node in next, Literals do
    if Node.type == "BooleanLiteral" then
        local Replacement = Node.value and GenerateTrueExpression() or GenerateFalseExpression()
        Replacement.inParens = true

        for Key in next, Node do
            Node[Key] = nil
        end
        for Key, Value in next, Replacement do
            Node[Key] = Value
        end
    end
    end

    return ast
end

return BoolToExpression
