local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler, Parser = ModuleHandler:GetModule("StepHandler"), ModuleHandler:GetModule("Parser")

local NumbersToExpressions = StepHandler:AddStep("NumbersToExpressions")
local math_huge, math_max, math_min = math.huge, math.max, math.min
local table_insert = table.insert
local string_rep = string.rep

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
            if Child.type == "NumericLiteral" then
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
                if Value.type == "NumericLiteral" then
                    table_insert(Accumulator, Value)
                end
                CollectLiterals(Value, Accumulator)
            elseif type(Value) == "table" then
                CollectLiterals(Value, Accumulator)
            end
        end
    end
end

local Random, Floor = math.random, math.floor

local function IsInteger(Value: number): boolean
    return Value == Floor(Value) and Value ~= math_huge and Value ~= -math_huge and Value == Value
end

local function NumNode(Value: number): table
    return {
        type = "NumericLiteral",
        value = Value,
        raw = tostring(Value),
    }
end

local function StringNode(StringValue: string): table
    return {
        type = "StringLiteral",
        value = StringValue,
        raw = '"' .. StringValue .. '"',
    }
end

local function UnaryLenNode(Argument: table): table
    return {
        type = "UnaryExpression",
        operator = "#",
        argument = Argument,
    }
end

local function BinaryNode(Operator: string, Left: table, Right: table): table
    return {
        type = "BinaryExpression",
        operator = Operator,
        left = Left,
        right = Right,
    }
end

local MAX_K = 2 ^ 31 - 1

local function BitCall(Operator: string, Arguments: {table}): table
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

local function GenBitExpr(Value: number, Depth: number): table
	if Depth <= 0 then
		return NumNode(Value)
	end

	if not IsInteger(Value) then
		return NumNode(Value)
	end

	if Value < 0 or Value >= 2 ^ 32 then
		if Value < 0 then
			return {
				type = "UnaryExpression",
				operator = "-",
				argument = GenBitExpr(-Value, Depth),
			}
		end
		return NumNode(Value)
	end

	local EffectiveDepth = Value >= 1000000 and 1 or Depth

	local Strategy = Random(1, Value >= 1 and 6 or 5)

	if Strategy == 1 then
		local Mask = Random(0, MAX_K)
		return BitCall("bxor", {
			BitCall("bxor", { GenBitExpr(Value, EffectiveDepth - 1), NumNode(Mask) }),
			NumNode(Mask),
		})
	elseif Strategy == 2 then
		local Mask = Random(0, MAX_K)
		return BitCall("bor", {
			BitCall("band", { GenBitExpr(Value, EffectiveDepth - 1), NumNode(Mask) }),
			BitCall("band", { NumNode(Value), BitCall("bnot", { NumNode(Mask) }) }),
		})
	elseif Strategy == 3 then
		local ShiftAmount = Random(1, 8)
		if Value > 0 and Value % (2 ^ ShiftAmount) == 0 then
			return BitCall("lshift", {
				BitCall("rshift", { GenBitExpr(Value, EffectiveDepth - 1), NumNode(ShiftAmount) }),
				NumNode(ShiftAmount),
			})
		elseif Value * (2 ^ ShiftAmount) < 2 ^ 32 then
			return BitCall("rshift", {
				BitCall("lshift", { GenBitExpr(Value, EffectiveDepth - 1), NumNode(ShiftAmount) }),
				NumNode(ShiftAmount),
			})
		else
			local Mask = Random(0, MAX_K)
			return BitCall("bxor", {
				BitCall("bxor", { NumNode(Value), NumNode(Mask) }),
				NumNode(Mask),
			})
		end
	elseif Strategy == 4 then
		local Mask = Random(0, MAX_K)
		return BitCall("bxor", {
			GenBitExpr(Value, EffectiveDepth - 1),
			BitCall("bxor", { NumNode(Mask), NumNode(Mask) }),
		})
	elseif Strategy == 5 then
		local MaxLen = math_min(15, math_max(1, Value))
		local StringLength = Random(1, MaxLen)
		local Str = string_rep("x", StringLength)
		local Diff = Value - StringLength
		return BinaryNode("+", UnaryLenNode(StringNode(Str)), GenBitExpr(Diff, EffectiveDepth - 1))
	else
		local Offset = Random(1, 1000)
		return BinaryNode("-", BinaryNode("+", GenBitExpr(Value, EffectiveDepth - 1), NumNode(Offset)), NumNode(Offset))
	end
end

function NumbersToExpressions:apply(ast: table, pipeline: table): table
    local Literals = {}
    CollectLiterals(ast, Literals)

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
            local SwapWith = Random(1, Index)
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
                    Collected[Id] = GenBitExpr(Value, 2)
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

NumbersToExpressions.GenBitExpr = GenBitExpr

return NumbersToExpressions
