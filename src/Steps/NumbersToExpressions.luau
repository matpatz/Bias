local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler, Parser = ModuleHandler:GetModule("StepHandler"), ModuleHandler:GetModule("Parser")

local NumbersToExpressions = StepHandler:AddStep("NumbersToExpressions")
local math_huge, math_max, math_min = math.huge, math.max, math.min
local table_insert = table.insert
local string_rep = string.rep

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
            if Child.type == "NumericLiteral" then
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
                if Value.type == "NumericLiteral" then
                    table_insert(Accumulator, Value)
                end
                collect_literals(Value, Accumulator)
            elseif type(Value) == "table" then
                collect_literals(Value, Accumulator)
            end
        end
    end
end

local math_random, math_floor = math.random, math.floor

local function is_integer(Value: number): boolean
    return Value == math_floor(Value) and Value ~= math_huge and Value ~= -math_huge and Value == Value
end

local function numeric_node(Value: number): table
    return {
        type = "NumericLiteral",
        value = Value,
        raw = tostring(Value),
    }
end

local function string_node(StringValue: string): table
    return {
        type = "StringLiteral",
        value = StringValue,
        raw = '"' .. StringValue .. '"',
    }
end

local function unary_length_node(Argument: table): table
    return {
        type = "UnaryExpression",
        operator = "#",
        argument = Argument,
    }
end

local function binary_node(Operator: string, Left: table, Right: table): table
    return {
        type = "BinaryExpression",
        operator = Operator,
        left = Left,
        right = Right,
    }
end

local MAX_K = 2 ^ 31 - 1

local function bit32_call(Operator: string, Arguments: {table}): table
    return {
        type = "CallExpression",
        base = {
            type = "MemberExpression",
            indexer = ".",
            identifier = { type = "Identifier", name = Operator, isLocal = false },
            base = { type = "Identifier", name = "bit32", isLocal = false },
        },
        arguments = Arguments,
    }
end

local MAX_UNIQUE_VALUES = 40

local function generate_bit_expression(Value: number, Depth: number): table
	if Depth <= 0 then
		return numeric_node(Value)
	end

	if not is_integer(Value) then
		return numeric_node(Value)
	end

	if Value < 0 or Value >= 2 ^ 32 then
		if Value < 0 then
			return {
				type = "UnaryExpression",
				operator = "-",
				argument = generate_bit_expression(-Value, Depth),
			}
		end
		return numeric_node(Value)
	end

	local EffectiveDepth = Value >= 1000000 and 1 or Depth

	local Strategy = math_random(1, Value >= 1 and 6 or 5)

	if Strategy == 1 then
		local Mask = math_random(0, MAX_K)
		return bit32_call("bxor", {
			bit32_call("bxor", { generate_bit_expression(Value, EffectiveDepth - 1), numeric_node(Mask) }),
			numeric_node(Mask),
		})
	elseif Strategy == 2 then
		local Mask = math_random(0, MAX_K)
		return bit32_call("bor", {
			bit32_call("band", { generate_bit_expression(Value, EffectiveDepth - 1), numeric_node(Mask) }),
			bit32_call("band", { numeric_node(Value), bit32_call("bnot", { numeric_node(Mask) }) }),
		})
	elseif Strategy == 3 then
		local ShiftAmount = math_random(1, 8)
		if Value > 0 and Value % (2 ^ ShiftAmount) == 0 then
			return bit32_call("lshift", {
				bit32_call("rshift", { generate_bit_expression(Value, EffectiveDepth - 1), numeric_node(ShiftAmount) }),
				numeric_node(ShiftAmount),
			})
		elseif Value * (2 ^ ShiftAmount) < 2 ^ 32 then
			return bit32_call("rshift", {
				bit32_call("lshift", { generate_bit_expression(Value, EffectiveDepth - 1), numeric_node(ShiftAmount) }),
				numeric_node(ShiftAmount),
			})
		else
			local Mask = math_random(0, MAX_K)
			return bit32_call("bxor", {
				bit32_call("bxor", { numeric_node(Value), numeric_node(Mask) }),
				numeric_node(Mask),
			})
		end
	elseif Strategy == 4 then
		local Mask = math_random(0, MAX_K)
		return bit32_call("bxor", {
			generate_bit_expression(Value, EffectiveDepth - 1),
			bit32_call("bxor", { numeric_node(Mask), numeric_node(Mask) }),
		})
	elseif Strategy == 5 then
		local MaxLen = math_min(15, math_max(1, Value))
		local StringLength = math_random(1, MaxLen)
		local Str = string_rep("x", StringLength)
		local Diff = Value - StringLength
		return binary_node("+", unary_length_node(string_node(Str)), generate_bit_expression(Diff, EffectiveDepth - 1))
	else
		local Offset = math_random(1, 1000)
		return binary_node("-", binary_node("+", generate_bit_expression(Value, EffectiveDepth - 1), numeric_node(Offset)), numeric_node(Offset))
	end
end

function NumbersToExpressions:apply(ast: table, pipeline: table): table
    local Literals = {}
    collect_literals(ast, Literals)

    if #Literals == 0 then
        return ast
    end

    local Seen, UniqueValues = {}, {}
    for _, Node in next, Literals do
        if Node.type == "NumericLiteral" then
            local Value = tonumber(Node.value)
            if Value ~= nil and not Seen[Value] then
                Seen[Value] = true
                table_insert(UniqueValues, Value)
            end
        end
    end

    local Transformable = {}
    if #UniqueValues > MAX_UNIQUE_VALUES then
        local Shuffled = {}
        for Index, Value in next, UniqueValues do Shuffled[Index] = Value end
        for Index = #Shuffled, 2, -1 do
            local SwapWith = math_random(1, Index)
            Shuffled[Index], Shuffled[SwapWith] = Shuffled[SwapWith], Shuffled[Index]
        end
        for Index = 1, MAX_UNIQUE_VALUES do
            Transformable[Shuffled[Index]] = true
        end
    else
        for _, Value in next, UniqueValues do
            Transformable[Value] = true
        end
    end

    local Collected, ValueToId = {}, {}

    for _, Node in next, Literals do
        if Node.type == "NumericLiteral" then
            local Value = tonumber(Node.value)
            if Value ~= nil and Transformable[Value] then
                local Id = ValueToId[Value]
                if not Id then
                    Id = #Collected + 1
                    Collected[Id] = generate_bit_expression(Value, 2)
                    ValueToId[Value] = Id
                end

                for Key in next, Node do
                    Node[Key] = nil
                end
                Node.type = "IndexExpression"
                Node.base = { type = "Identifier", name = "Numbers", isLocal = true }
                Node.index = { type = "NumericLiteral", value = Id, raw = tostring(Id) }
                Node.indexer = "["
            end
        end
    end

    if #Collected == 0 then
        return ast
    end

    local Entries = {}
    for Index, Expr in next, Collected do
        Entries[Index] = {
            type = "TableValue",
            value = Expr,
        }
    end

    local NumbersDeclaration = {
        type = "LocalStatement",
        variables = { { type = "Identifier", name = "Numbers", isLocal = true } },
        init = {
            {
                type = "TableConstructorExpression",
                fields = Entries,
            },
        },
    }

    table_insert(ast.body, 1, NumbersDeclaration)

    pipeline.Tables = pipeline.Tables or {}
    table_insert(pipeline.Tables, 1, "Numbers")

    return ast
end

NumbersToExpressions.GenBitExpr = generate_bit_expression

return NumbersToExpressions
