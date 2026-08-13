local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local ControlFlowScrambling = StepHandler:AddStep("ControlFlowScrambling")
local math_max, math_min, math_random = math.max, math.min, math.random

local function IsNode(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function IsConstantCondition(Node: table): boolean
	return Node.type == "BooleanLiteral"
		or Node.type == "NilLiteral"
		or Node.type == "NumericLiteral"
		or Node.type == "StringLiteral"
end

local function ShouldSkipFunction(Node: table): boolean
	if Node.type ~= "FunctionDeclaration" and Node.type ~= "FunctionExpression" then
		return false
	end
	local Metadata = Node.MacroMetadata
	return Metadata ~= nil and (
		Metadata.OMIT
		or Metadata.OMIT_FUNCTION
		or Metadata.OMIT_CFF
	)
end

local function MakeNumber(Value: number): table
	return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
end

local function MakeEncodedCondition(Condition: table): table
	local TrueKey = math_random(1, 2147483646)
	local FalseKey = math_random(1, 2147483646)
	while FalseKey == TrueKey do
		FalseKey = math_random(1, 2147483646)
	end

	Condition.inParens = true
	local Selected = {
		type = "LogicalExpression",
		operator = "and",
		left = Condition,
		right = MakeNumber(TrueKey),
		inParens = true,
	}
	local Encoded = {
		type = "LogicalExpression",
		operator = "or",
		left = Selected,
		right = MakeNumber(FalseKey),
		inParens = true,
	}

	return {
		type = "BinaryExpression",
		operator = "==",
		left = Encoded,
		right = MakeNumber(TrueKey),
	}
end

function ControlFlowScrambling:apply(Ast: table, Pipeline: table): table
	local StepConfig = Pipeline.Config.Steps.ControlFlowScrambling or {}
	local Strength = math_min(math_max(StepConfig.Strength or 100, 0), 100)

	local function ScrambleCondition(Condition: table): table
		if not IsNode(Condition) or IsConstantCondition(Condition) then
			return Condition
		end
		if Strength < 100 and math_random(1, 100) > Strength then
			return Condition
		end
		return MakeEncodedCondition(Condition)
	end

	local function Walk(Node: table)
		if not IsNode(Node) or ShouldSkipFunction(Node) then
			return
		end

		if Node.type == "IfStatement" or Node.type == "WhileStatement" then
			if Node.type == "WhileStatement" then
				Node.condition = ScrambleCondition(Node.condition)
			else
				for _, Clause in next, Node.clauses or {} do
					if Clause.condition then
						Clause.condition = ScrambleCondition(Clause.condition)
					end
				end
			end
		elseif Node.type == "RepeatStatement" or Node.type == "IfExpression" then
			Node.condition = ScrambleCondition(Node.condition)
		end

		for Key, Value in next, Node do
			if type(Key) ~= "string" or Key ~= "MacroMetadata" then
				if IsNode(Value) then
					Walk(Value)
				elseif type(Value) == "table" then
					for _, Child in next, Value do
						if IsNode(Child) then
							Walk(Child)
						end
					end
				end
			end
		end
	end

	Walk(Ast)
	return Ast
end

return ControlFlowScrambling
