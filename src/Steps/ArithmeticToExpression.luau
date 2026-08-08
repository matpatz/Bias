local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local ArithmeticToExpression = StepHandler:AddStep("ArithmeticToExpression")

local Random = math.random

local function NumNode(Value: number): table
	return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
end

local function BinOp(Operator: string, Left: table, Right: table): table
	return { type = "BinaryExpression", operator = Operator, left = Left, right = Right, inParens = true }
end

local function UnaryOp(Operator: string, Argument: table): table
	return { type = "UnaryExpression", operator = Operator, argument = Argument }
end

local function Bit32Call(FunctionName: string, ...: table): table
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

local function CloneNode(Node: table): table
	local Copy = {}
	for Key, Value in next, Node do
		Copy[Key] = Value
	end
	return Copy
end

local function TransformAddition(Left: table, Right: table): table
	local Strategy = Random(1, 5)
	if Strategy == 1 then
		return BinOp("+",
			Bit32Call("bxor", CloneNode(Left), CloneNode(Right)),
			Bit32Call("lshift", Bit32Call("band", CloneNode(Left), CloneNode(Right)), NumNode(1))
		)
	elseif Strategy == 2 then
		return BinOp("+",
			Bit32Call("bor", CloneNode(Left), CloneNode(Right)),
			Bit32Call("band", CloneNode(Left), CloneNode(Right))
		)
	elseif Strategy == 3 then
		return BinOp("-", CloneNode(Left), UnaryOp("-", CloneNode(Right)))
	elseif Strategy == 4 then
		return BinOp("-", CloneNode(Right), UnaryOp("-", CloneNode(Left)))
	else
		return BinOp("+", CloneNode(Left), BinOp("*", CloneNode(Right), NumNode(1)))
	end
end

local function TransformSubtraction(Left: table, Right: table): table
	if Random(1, 2) == 1 then
		return BinOp("+", CloneNode(Left), UnaryOp("-", CloneNode(Right)))
	else
		return BinOp("-",
			Bit32Call("bxor", CloneNode(Left), CloneNode(Right)),
			Bit32Call("lshift", Bit32Call("band", Bit32Call("bnot", CloneNode(Left)), CloneNode(Right)), NumNode(1))
		)
	end
end

local function TransformNegation(Argument: table): table
	return BinOp("-", NumNode(0), CloneNode(Argument))
end

local function IsNode(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function IsNumericLiteral(Node: table): boolean
	return IsNode(Node) and Node.type == "NumericLiteral"
end

local NumericSafeOps = {
	["+"] = true, ["-"] = true, ["*"] = true, ["/"] = true, ["%"] = true, ["^"] = true,
	["<<"] = true, [">>"] = true, ["&"] = true, ["|"] = true, ["~"] = true,
}

-- True when the subexpression can only ever evaluate to a number, so algebraic
-- rewrites (which dispatch different operators / metamethods) stay correct.
local function IsSafeNumeric(Node: any): boolean
	if not IsNode(Node) then
		return false
	end
	if Node.type == "NumericLiteral" then
		return true
	elseif Node.type == "UnaryExpression" and Node.operator == "-" then
		return IsSafeNumeric(Node.argument)
	elseif Node.type == "UnaryExpression" and Node.operator == "not" then
		return false
	elseif Node.type == "BinaryExpression" and NumericSafeOps[Node.operator] then
		return IsSafeNumeric(Node.left) and IsSafeNumeric(Node.right)
	end
	return false
end

local function TransformEquality(Left: table, Right: table): table
	if IsNumericLiteral(Left) and IsNumericLiteral(Right) and Random(1, 2) == 1 then
		return BinOp("==", Bit32Call("bxor", CloneNode(Left), CloneNode(Right)), NumNode(0))
	else
		return UnaryOp("not", BinOp("~=", CloneNode(Left), CloneNode(Right)))
	end
end

local function TransformInequality(Left: table, Right: table): table
	if IsNumericLiteral(Left) and IsNumericLiteral(Right) and Random(1, 2) == 1 then
		return BinOp("~=", Bit32Call("bxor", CloneNode(Left), CloneNode(Right)), NumNode(0))
	else
		return UnaryOp("not", BinOp("==", CloneNode(Left), CloneNode(Right)))
	end
end

local function WalkTransform(Node: table)
	if type(Node) ~= "table" then
		return
	end

	for Index = 1, #Node do
		local Child = Node[Index]
		if IsNode(Child) then
			WalkTransform(Child)
		elseif type(Child) == "table" then
			WalkTransform(Child)
		end
	end
	for Field, Value in next, Node do
		if type(Field) == "string" then
			if IsNode(Value) then
				WalkTransform(Value)
			elseif type(Value) == "table" then
				WalkTransform(Value)
			end
		end
	end

	if Node.type == "BinaryExpression" then
		if Random(1, 3) ~= 1 then
			return
		end

		local Operator = Node.operator
		local Replacement
		if Operator == "+" then
			if IsSafeNumeric(Node.left) and IsSafeNumeric(Node.right) then
				Replacement = TransformAddition(Node.left, Node.right)
			end
		elseif Operator == "-" then
			if IsSafeNumeric(Node.left) and IsSafeNumeric(Node.right) then
				Replacement = TransformSubtraction(Node.left, Node.right)
			end
		elseif Operator == "==" then
			Replacement = TransformEquality(Node.left, Node.right)
		elseif Operator == "~=" then
			Replacement = TransformInequality(Node.left, Node.right)
		end

		if Replacement then
			for Key in next, Node do Node[Key] = nil end
			for Key, Value in next, Replacement do Node[Key] = Value end
		end
	elseif Node.type == "UnaryExpression" and Node.operator == "-" then
		if Random(1, 4) ~= 1 then
			return
		end
		if not IsSafeNumeric(Node.argument) then
			return
		end

		local Replacement = TransformNegation(Node.argument)
		for Key in next, Node do Node[Key] = nil end
		for Key, Value in next, Replacement do Node[Key] = Value end
	end
end

function ArithmeticToExpression:apply(ast: table, pipeline: table): table
	WalkTransform(ast)
	return ast
end

return ArithmeticToExpression
