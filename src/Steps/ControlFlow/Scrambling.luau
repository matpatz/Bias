local ModuleHandler = require("../../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local ControlFlowScrambling = StepHandler:AddStep("ControlFlowScrambling")
local math_max = math.max
local math_min = math.min
local math_random = math.random

local function is_node(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function is_constant_condition(Node: table): boolean
	return Node.type == "BooleanLiteral"
		or Node.type == "NilLiteral"
		or Node.type == "NumericLiteral"
		or Node.type == "StringLiteral"
end

local function should_skip_function(Node: table): boolean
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

local function make_number(Value: number): table
	return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
end

local function make_encoded_condition(Condition: table): table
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
		right = make_number(TrueKey),
		inParens = true,
	}
	local Encoded = {
		type = "LogicalExpression",
		operator = "or",
		left = Selected,
		right = make_number(FalseKey),
		inParens = true,
	}

	return {
		type = "BinaryExpression",
		operator = "==",
		left = Encoded,
		right = make_number(TrueKey),
	}
end

function ControlFlowScrambling:apply(Ast: table, Pipeline: table): table
	local StepConfig = Pipeline.Config.Steps.ControlFlowScrambling or {}
	local Strength = math_min(math_max(StepConfig.Strength or 100, 0), 100)

	local function scramble_condition(Condition: table): table
		if not is_node(Condition) or is_constant_condition(Condition) then
			return Condition
		end
		if Strength < 100 and math_random(1, 100) > Strength then
			return Condition
		end
		return make_encoded_condition(Condition)
	end

	local function walk(Node: table)
		if not is_node(Node) or should_skip_function(Node) then
			return
		end

		if Node.type == "IfStatement" or Node.type == "WhileStatement" then
			if Node.type == "WhileStatement" then
				Node.condition = scramble_condition(Node.condition)
			else
				for _, Clause in next, Node.clauses or {} do
					if Clause.condition then
						Clause.condition = scramble_condition(Clause.condition)
					end
				end
			end
		elseif Node.type == "RepeatStatement" or Node.type == "IfExpression" then
			Node.condition = scramble_condition(Node.condition)
		end

		for Key, Value in next, Node do
			if type(Key) ~= "string" or Key ~= "MacroMetadata" then
				if is_node(Value) then
					walk(Value)
				elseif type(Value) == "table" then
					for _, Child in next, Value do
						if is_node(Child) then
							walk(Child)
						end
					end
				end
			end
		end
	end

	walk(Ast)
	return Ast
end

return ControlFlowScrambling
