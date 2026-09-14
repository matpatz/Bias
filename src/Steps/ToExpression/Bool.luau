local ModuleHandler = require("../../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local BoolToExpression = StepHandler:AddStep("BoolToExpression")

local math_random = math.random
local table_insert = table.insert

local function numeric_node(Value: number): table
    return {
        type = "NumericLiteral",
        value = Value,
        raw = tostring(Value),
    }
end

local function binary_operator(Operator: string, Left: table, Right: table): table
    return {
        type = "BinaryExpression",
        operator = Operator,
        left = Left,
        right = Right,
    }
end

local function logical_operator(Operator: string, Left: table, Right: table): table
    return {
        type = "LogicalExpression",
        operator = Operator,
        left = Left,
        right = Right,
    }
end

local function generate_complex_operator(TargetBool: boolean, Depth: number): table
    Depth = Depth or 0
    if Depth > 2 then
        local Anchor = math_random(1, 10000)
        if TargetBool then
            return binary_operator("==", numeric_node(Anchor), numeric_node(Anchor))
        else
            return binary_operator("~=", numeric_node(Anchor), numeric_node(Anchor))
        end
    end

    local Strategy = math_random(1, 4)
    if Strategy == 1 then
        local OperandA = math_random(1, 100)
        local OperandB = math_random(1, 100)
        local Sum = OperandA + OperandB
        local Offset = TargetBool and 0 or math_random(1, 10)
        return binary_operator("==", binary_operator("+", numeric_node(OperandA), numeric_node(OperandB)), numeric_node(Sum + Offset))
    elseif Strategy == 2 then
        local Inner = generate_complex_operator(not TargetBool, Depth + 1)
        Inner.inParens = true
        return {
            type = "UnaryExpression",
            operator = "not",
            argument = Inner
        }
    elseif Strategy == 3 then
        if TargetBool then
            if math_random(1, 2) == 1 then
                return logical_operator("and", generate_complex_operator(true, Depth + 1), generate_complex_operator(true, Depth + 1))
            else
                return logical_operator("or", generate_complex_operator(true, Depth + 1), generate_complex_operator(false, Depth + 1))
            end
        else
            if math_random(1, 2) == 1 then
                return logical_operator("or", generate_complex_operator(false, Depth + 1), generate_complex_operator(false, Depth + 1))
            else
                return logical_operator("and", generate_complex_operator(false, Depth + 1), generate_complex_operator(true, Depth + 1))
            end
        end
    else
        local OperandA = math_random(1, 1000)
        local OperandB = math_random(1, 1000)
        if OperandA == OperandB then
        	OperandB = OperandB + 1
        end
        if TargetBool then
            if OperandA > OperandB then return binary_operator(">", numeric_node(OperandA), numeric_node(OperandB))
            else return binary_operator("<", numeric_node(OperandA), numeric_node(OperandB)) end
        else
            if OperandA > OperandB then return binary_operator("<", numeric_node(OperandA), numeric_node(OperandB))
            else return binary_operator(">", numeric_node(OperandA), numeric_node(OperandB)) end
        end
    end
end

local function generate_true_expression(): table
    return generate_complex_operator(true, 0)
end

local function generate_false_expression(): table
    return generate_complex_operator(false, 0)
end

local function is_node(Value: any): boolean
    return type(Value) == "table" and type(Value.type) == "string"
end

local function collect_literals(Node: table, Accumulator: {table})
    if Node.type == "FunctionDeclaration" and Node.MacroMetadata and Node.MacroMetadata.OMIT_CONSTANTS then
        return
    end
    for Index = 1, #Node do
        local Child = Node[Index]
        if is_node(Child) then
            if Child.type == "BooleanLiteral" then
                table_insert(Accumulator, Child)
            end
            collect_literals(Child, Accumulator)
        elseif type(Child) == "table" then
            collect_literals(Child, Accumulator)
        end
    end
    for Field, Value in next, Node do
        if type(Field) == "string" then
            if is_node(Value) then
                if Value.type == "BooleanLiteral" then
                    table_insert(Accumulator, Value)
                end
                collect_literals(Value, Accumulator)
            elseif type(Value) == "table" then
                collect_literals(Value, Accumulator)
            end
        end
    end
end

function BoolToExpression:apply(ast: table, pipeline: table): table
    local Literals = {}
    collect_literals(ast, Literals)

    for _, Node in next, Literals do
    if Node.type == "BooleanLiteral" then
        local Replacement = Node.value and generate_true_expression() or generate_false_expression()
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
