local ModuleHandler = require("../../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local ArithmeticToExpression = StepHandler:AddStep("ArithmeticToExpression")

local math_random = math.random

local function numeric_node(Value: number): table
	return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
end

local function binary_operator(Operator: string, Left: table, Right: table): table
	return { type = "BinaryExpression", operator = Operator, left = Left, right = Right, inParens = true }
end

local function unary_operator(Operator: string, Argument: table): table
	return { type = "UnaryExpression", operator = Operator, argument = Argument }
end

local function bit32_call(FunctionName: string, ...: table): table
	return {
		type = "CallExpression",
		base = {
			type = "MemberExpression",
			indexer = ".",
			identifier = { type = "Identifier", name = FunctionName, isLocal = false },
			base = { type = "Identifier", name = "bit32", isLocal = false },
		},
		arguments = { ... },
	}
end

local function clone_node(Node: table): table
	local Copy = {}
	for Key, Value in next, Node do
		Copy[Key] = Value
	end
	return Copy
end

local function transform_addition(Left: table, Right: table): table
	local Strategy = math_random(1, 5)
	if Strategy == 1 then
		return binary_operator("+",
			bit32_call("bxor", clone_node(Left), clone_node(Right)),
			bit32_call("lshift", bit32_call("band", clone_node(Left), clone_node(Right)), numeric_node(1))
		)
	elseif Strategy == 2 then
		return binary_operator("+",
			bit32_call("bor", clone_node(Left), clone_node(Right)),
			bit32_call("band", clone_node(Left), clone_node(Right))
		)
	elseif Strategy == 3 then
		return binary_operator("-", clone_node(Left), unary_operator("-", clone_node(Right)))
	elseif Strategy == 4 then
		return binary_operator("-", clone_node(Right), unary_operator("-", clone_node(Left)))
	else
		return binary_operator("+", clone_node(Left), binary_operator("*", clone_node(Right), numeric_node(1)))
	end
end

local function transform_subtraction(Left: table, Right: table): table
	if math_random(1, 2) == 1 then
		return binary_operator("+", clone_node(Left), unary_operator("-", clone_node(Right)))
	else
		return binary_operator("-",
			bit32_call("bxor", clone_node(Left), clone_node(Right)),
			bit32_call("lshift", bit32_call("band", bit32_call("bnot", clone_node(Left)), clone_node(Right)), numeric_node(1))
		)
	end
end

local function transform_negation(Argument: table): table
	return binary_operator("-", numeric_node(0), clone_node(Argument))
end

local function is_node(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function is_numeric_literal(Node: table): boolean
	return is_node(Node) and Node.type == "NumericLiteral"
end

local NumericSafeOps = {
	["+"] = true, ["-"] = true, ["*"] = true, ["/"] = true, ["%"] = true, ["^"] = true,
	["<<"] = true, [">>"] = true, ["&"] = true, ["|"] = true, ["~"] = true,
}

-- True when the subexpression can only ever evaluate to a number, so algebraic
-- rewrites (which dispatch different operators / metamethods) stay correct.
local function is_safe_numeric(Node: any): boolean
	if not is_node(Node) then
		return false
	end
	if Node.type == "NumericLiteral" then
		return true
	elseif Node.type == "UnaryExpression" and Node.operator == "-" then
		return is_safe_numeric(Node.argument)
	elseif Node.type == "UnaryExpression" and Node.operator == "not" then
		return false
	elseif Node.type == "BinaryExpression" and NumericSafeOps[Node.operator] then
		return is_safe_numeric(Node.left) and is_safe_numeric(Node.right)
	end
	return false
end

local function transform_equality(Left: table, Right: table): table
	if is_numeric_literal(Left) and is_numeric_literal(Right) and math_random(1, 2) == 1 then
		return binary_operator("==", bit32_call("bxor", clone_node(Left), clone_node(Right)), numeric_node(0))
	else
		return unary_operator("not", binary_operator("~=", clone_node(Left), clone_node(Right)))
	end
end

local function transform_inequality(Left: table, Right: table): table
	if is_numeric_literal(Left) and is_numeric_literal(Right) and math_random(1, 2) == 1 then
		return binary_operator("~=", bit32_call("bxor", clone_node(Left), clone_node(Right)), numeric_node(0))
	else
		return unary_operator("not", binary_operator("==", clone_node(Left), clone_node(Right)))
	end
end

local function walk_transform(Node: table)
	if type(Node) ~= "table" then
		return
	end

	for Index = 1, #Node do
		local Child = Node[Index]
		if is_node(Child) then
			walk_transform(Child)
		elseif type(Child) == "table" then
			walk_transform(Child)
		end
	end
	for Field, Value in next, Node do
		if type(Field) == "string" then
			if is_node(Value) then
				walk_transform(Value)
			elseif type(Value) == "table" then
				walk_transform(Value)
			end
		end
	end

	if Node.type == "BinaryExpression" then
		if math_random(1, 3) ~= 1 then
			return
		end

		local Operator = Node.operator
		local Replacement
		if Operator == "+" then
			if is_safe_numeric(Node.left) and is_safe_numeric(Node.right) then
				Replacement = transform_addition(Node.left, Node.right)
			end
		elseif Operator == "-" then
			if is_safe_numeric(Node.left) and is_safe_numeric(Node.right) then
				Replacement = transform_subtraction(Node.left, Node.right)
			end
		elseif Operator == "==" then
			Replacement = transform_equality(Node.left, Node.right)
		elseif Operator == "~=" then
			Replacement = transform_inequality(Node.left, Node.right)
		end

		if Replacement then
			for Key in next, Node do Node[Key] = nil end
			for Key, Value in next, Replacement do Node[Key] = Value end
		end
	elseif Node.type == "UnaryExpression" and Node.operator == "-" then
		if math_random(1, 4) ~= 1 then
			return
		end
		if not is_safe_numeric(Node.argument) then
			return
		end

		local Replacement = transform_negation(Node.argument)
		for Key in next, Node do Node[Key] = nil end
		for Key, Value in next, Replacement do Node[Key] = Value end
	end
end

function ArithmeticToExpression:apply(ast: table, pipeline: table): table
	walk_transform(ast)
	return ast
end

return ArithmeticToExpression
