local ModuleHandler = require("../Modules/ModuleHandler")
local GenerateIdentifer = require("../Modules/GenerateIdentifer")
local StepHandler = ModuleHandler:GetModule("StepHandler")

-- Runs after Vmify on the generated output. Padding statements put into the VM
-- payload pre-Vmify are charged to the whole script at startup: every opcode the
-- padding introduces pulls another handler into the generated runtime (~1.3ms
-- per KB of output, measured), whether or not the padding ever runs. Outside the
-- VM the same statements are plain Lua, so they cost nothing.
local PadPayload = StepHandler:AddStep("PadPayload")

local math_random = math.random
local string_format = string.format
local string_sub = string.sub
local table_concat = table.concat
local table_insert = table.insert

local MinLiteralValue = 2
local MaxLiteralValue = 4096
local MinLetterLength = 3
local MaxLetterLength = 10
local DefaultPadCount = 10

local ComparisonOperators = { "==", "~=", "<", ">", "<=", ">=" }
local ArithmeticOperators = { "+", "-", "*" }
local LetterAlphabet = "abcdefghijklmnopqrstuvwxyz"

local build_padding

local function pick_random(List: { any }): any
	return List[math_random(1, #List)]
end

local function make_identifier(Name: string): table
	return { type = "Identifier", name = Name, isLocal = true }
end

local function make_global(Name: string): table
	return { type = "Identifier", name = Name, isLocal = false }
end

local function make_number(Value: number?): table
	local Number = Value ~= nil and Value or math_random(MinLiteralValue, MaxLiteralValue)
	return { type = "NumericLiteral", value = Number, raw = tostring(Number) }
end

local function make_letters(): table
	local Length = math_random(MinLetterLength, MaxLetterLength)
	local Letters = {}
	for Index = 1, Length do
		local Position = math_random(1, #LetterAlphabet)
		Letters[Index] = string_sub(LetterAlphabet, Position, Position)
	end
	local Value = table_concat(Letters)
	return { type = "StringLiteral", value = Value, raw = string_format("%q", Value) }
end

local function make_value(): table
	if math_random(1, 2) == 1 then
		return make_letters()
	end
	return make_number()
end

-- Equality accepts any two values, but a relational comparison only ever sees
-- numbers, so padding can never raise on a mismatched operand.
local function make_equality_operand(): table
	local Kind = math_random(1, 3)
	if Kind == 1 then
		return make_letters()
	elseif Kind == 2 then
		local Value = math_random(1, 2) == 1
		return { type = "BooleanLiteral", value = Value, raw = tostring(Value) }
	end
	return make_number()
end

local function make_table(FieldCount: number): table
	local Fields = {}
	for Index = 1, FieldCount do
		Fields[Index] = { type = "TableValue", value = make_value() }
	end
	return { type = "TableConstructorExpression", fields = Fields }
end

local function make_binary(Operator: string, Left: table, Right: table): table
	return { type = "BinaryExpression", operator = Operator, left = Left, right = Right, inParens = true }
end

local function make_local(Name: string, Value: table): table
	return { type = "LocalStatement", variables = { make_identifier(Name) }, init = { Value } }
end

local function make_conditional(Condition: table, Body: { table }): table
	return {
		type = "IfStatement",
		clauses = {
			{
				type = "IfClause",
				condition = Condition,
				body = Body,
			},
		},
	}
end

local function make_condition(Name: string): table
	local Operator = pick_random(ComparisonOperators)
	if Operator == "==" or Operator == "~=" then
		return make_binary(Operator, make_identifier(Name), make_equality_operand())
	end
	return make_binary(Operator, make_identifier(Name), make_number())
end

-- A short run of locals where each one may fold in the previous value. Padding
-- only ever reads and writes locals it declares itself, so it stays inert no
-- matter which branch of it ends up running.
local function build_locals(UsedNames: { [string]: boolean }, Count: number): { table }
	local Statements = {}
	local PreviousName = nil
	local PreviousIsNumber = false

	for Index = 1, Count do
		local Name = GenerateIdentifer.GenerateAlias(UsedNames)
		local Value
		if PreviousIsNumber and math_random(1, 2) == 1 then
			Value = make_binary(pick_random(ArithmeticOperators), make_identifier(PreviousName), make_number())
		else
			Value = make_value()
		end
		table_insert(Statements, make_local(Name, Value))
		PreviousName = Name
		PreviousIsNumber = Value.type == "NumericLiteral" or Value.type == "BinaryExpression"
	end

	return Statements
end

local function build_body(UsedNames: { [string]: boolean }, Depth: number): { table }
	if Depth > 0 then
		return build_padding(UsedNames, Depth - 1)
	end
	return build_locals(UsedNames, math_random(1, 2))
end

local function build_guarded_scope(UsedNames: { [string]: boolean }, Depth: number): { table }
	local Name = GenerateIdentifer.GenerateAlias(UsedNames)
	return {
		make_local(Name, make_number()),
		make_conditional(make_condition(Name), build_body(UsedNames, Depth)),
	}
end

local function build_negated_scope(UsedNames: { [string]: boolean }, Depth: number): { table }
	local Name = GenerateIdentifer.GenerateAlias(UsedNames)
	local Condition = {
		type = "UnaryExpression",
		operator = "not",
		argument = make_condition(Name),
	}
	return {
		make_local(Name, make_number()),
		make_conditional(Condition, build_body(UsedNames, Depth)),
	}
end

local function build_nested_scope(UsedNames: { [string]: boolean }, Depth: number): { table }
	local OuterName = GenerateIdentifer.GenerateAlias(UsedNames)
	local InnerName = GenerateIdentifer.GenerateAlias(UsedNames)
	local InnerCondition = make_binary(pick_random(ComparisonOperators), make_identifier(InnerName), make_number())
	return {
		make_local(OuterName, make_number()),
		make_local(InnerName, make_number()),
		make_conditional(
			make_binary(pick_random(ComparisonOperators), make_identifier(OuterName), make_identifier(InnerName)),
			{ make_conditional(InnerCondition, build_body(UsedNames, Depth)) }
		),
	}
end

local function build_joined_scope(UsedNames: { [string]: boolean }, Depth: number): { table }
	local LeftName = GenerateIdentifer.GenerateAlias(UsedNames)
	local RightName = GenerateIdentifer.GenerateAlias(UsedNames)
	local Condition = {
		type = "LogicalExpression",
		operator = pick_random({ "and", "or" }),
		left = make_condition(LeftName),
		right = make_condition(RightName),
		inParens = true,
	}
	return {
		make_local(LeftName, make_number()),
		make_local(RightName, make_number()),
		{
			type = "IfStatement",
			clauses = {
				{ type = "IfClause", condition = Condition, body = build_body(UsedNames, Depth) },
				{ type = "ElseClause", body = build_locals(UsedNames, 1) },
			},
		},
	}
end

local function build_lookup_scope(UsedNames: { [string]: boolean }, Depth: number): { table }
	local TableName = GenerateIdentifer.GenerateAlias(UsedNames)
	local IndexName = GenerateIdentifer.GenerateAlias(UsedNames)
	local Lookup = {
		type = "IndexExpression",
		base = make_identifier(TableName),
		index = make_identifier(IndexName),
	}
	local Condition = make_binary("~=", Lookup, { type = "NilLiteral", value = nil, raw = "nil" })
	return {
		make_local(TableName, make_table(math_random(1, 3))),
		make_local(IndexName, make_number()),
		make_conditional(Condition, build_body(UsedNames, Depth)),
	}
end

local function build_typed_scope(UsedNames: { [string]: boolean }, Depth: number): { table }
	local Name = GenerateIdentifer.GenerateAlias(UsedNames)
	local TypeCall = {
		type = "CallExpression",
		base = make_global("type"),
		arguments = { make_identifier(Name) },
	}
	return {
		make_local(Name, make_number()),
		make_conditional(make_binary("==", TypeCall, make_letters()), build_body(UsedNames, Depth)),
	}
end

local function build_scoped_block(UsedNames: { [string]: boolean }): { table }
	return {
		{
			type = "DoStatement",
			body = build_locals(UsedNames, math_random(1, 3)),
		},
	}
end

local function build_table_scope(UsedNames: { [string]: boolean }): { table }
	local TableName = GenerateIdentifer.GenerateAlias(UsedNames)
	local Length = {
		type = "UnaryExpression",
		operator = "#",
		argument = make_identifier(TableName),
	}
	return {
		make_local(TableName, make_table(math_random(1, 3))),
		make_local(GenerateIdentifer.GenerateAlias(UsedNames), make_binary("+", Length, make_number())),
	}
end

local function build_string_scope(UsedNames: { [string]: boolean }): { table }
	local SourceName = GenerateIdentifer.GenerateAlias(UsedNames)
	local Length = {
		type = "UnaryExpression",
		operator = "#",
		argument = make_identifier(SourceName),
	}
	return {
		make_local(SourceName, make_binary("..", make_letters(), make_letters())),
		make_local(GenerateIdentifer.GenerateAlias(UsedNames), make_binary("-", Length, make_number())),
	}
end

local function build_conditional_value(UsedNames: { [string]: boolean }): { table }
	local Name = GenerateIdentifer.GenerateAlias(UsedNames)
	return {
		make_local(Name, {
			type = "IfExpression",
			condition = make_binary(pick_random(ComparisonOperators), make_number(), make_number()),
			trueExpr = make_value(),
			falseExpr = make_value(),
		}),
	}
end

local function build_local_function(UsedNames: { [string]: boolean }): { table }
	local Name = GenerateIdentifer.GenerateAlias(UsedNames)
	local LeftParameter = GenerateIdentifer.GenerateAlias(UsedNames)
	local RightParameter = GenerateIdentifer.GenerateAlias(UsedNames)
	return {
		{
			type = "FunctionDeclaration",
			identifier = make_identifier(Name),
			parameters = { make_identifier(LeftParameter), make_identifier(RightParameter) },
			body = {
				{
					type = "ReturnStatement",
					arguments = {
						make_binary(pick_random(ArithmeticOperators), make_identifier(LeftParameter), make_identifier(RightParameter)),
					},
				},
			},
			isLocal = true,
			inParens = false,
		},
	}
end

local PaddingBuilders = {
	build_guarded_scope,
	build_negated_scope,
	build_nested_scope,
	build_joined_scope,
	build_lookup_scope,
	build_typed_scope,
	build_scoped_block,
	build_table_scope,
	build_string_scope,
	build_conditional_value,
	build_local_function,
}

build_padding = function(UsedNames: { [string]: boolean }, Depth: number): { table }
	return pick_random(PaddingBuilders)(UsedNames, Depth)
end

-- Padding is placed only where it runs at most once per script: the chunk itself
-- and the entry function AddProto wraps the output in. Function bodies are
-- deliberately skipped — after Vmify they are the VM's per-instruction opcode
-- handlers, and anything placed in there runs per instruction.
local function collect_insert_blocks(ast: table): { table }
	local Blocks = {}
	if ast.body then
		table_insert(Blocks, ast.body)
	end

	for _, Statement in next, ast.body or {} do
		if Statement.type == "ReturnStatement" then
			local EntryCall = Statement.arguments and Statement.arguments[1]
			local EntryFunction = EntryCall and EntryCall.base
			if EntryFunction and EntryFunction.type == "FunctionDeclaration" and EntryFunction.body then
				table_insert(Blocks, EntryFunction.body)
			end
		end
	end

	return Blocks
end

-- A `return` has to stay the last statement of its block, so padding is never
-- inserted behind one: the rendered output would not parse again.
local function collect_insert_points(Block: { table }): { number }
	local InsertPoints = {}
	for Index = 1, #Block + 1 do
		local Previous = Block[Index - 1]
		if Previous == nil or Previous.type ~= "ReturnStatement" then
			table_insert(InsertPoints, Index)
		end
	end
	return InsertPoints
end

function PadPayload:apply(ast: table, pipeline: table): table
    local StepConfig = pipeline.Config.Steps.PadPayload
    if StepConfig == nil or not StepConfig.Enabled then
    	return ast
    end

    local Blocks = collect_insert_blocks(ast)

    if #Blocks == 0 then
        table_insert(Blocks, ast.body)
    end

    local Count = StepConfig.Count or DefaultPadCount
    local InsertPoints = {}
    for _, Block in next, Blocks do
        for _, Point in next, collect_insert_points(Block) do
            table_insert(InsertPoints, { Block = Block, Index = Point })
        end
    end

    local UsedNames = {}
    for _ = 1, Count do
        local Chosen = InsertPoints[math_random(1, #InsertPoints)]
        local Padding = build_padding(UsedNames, math_random(0, 1))

        for Offset, Statement in next, Padding do
            table_insert(Chosen.Block, Chosen.Index + Offset - 1, Statement)
        end
        Chosen.Index = Chosen.Index + #Padding
    end

    return ast
end

return PadPayload
