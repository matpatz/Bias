local ModuleHandler = require("../../Modules/ModuleHandler")
local GenerateIdentifer = require("../../Modules/GenerateIdentifer")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local ControlFlowTraps = StepHandler:AddStep("ControlFlowTraps")

local math_max = math.max
local math_min = math.min
local math_random = math.random
local table_insert = table.insert

local DefaultStrength = 100
local MinTrapCount = 1
local MaxTrapCount = 2
local MinOuterIterations = 2
local MaxOuterIterations = 4
local MinInnerIterations = 2
local MaxInnerIterations = 4

local function is_node(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function make_identifier(Name: string): table
	return { type = "Identifier", name = Name, isLocal = true }
end

local function make_number(Value: number): table
	return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
end

-- A decompiler trap shaped like:
--     for Outer = 1, 3 do
--         for Inner = 1, 3 do
--             if Inner == 2 then break end
--         end
--         Accumulator = Accumulator + Outer
--     end
-- The inner loop always breaks on its second iteration, so the whole construct
-- costs one iteration of each loop and only writes to a local that is never
-- read. Reconstructing the `break` target, and the statement the outer body
-- runs after the inner loop, trips up control-flow recovery in Lua decompilers
-- while staying inert at runtime.
local function build_trap(UsedNames: { [string]: boolean }): table
	local OuterIndexName = GenerateIdentifer.GenerateAlias(UsedNames)
	local InnerIndexName = GenerateIdentifer.GenerateAlias(UsedNames)
	local AccumulatorName = GenerateIdentifer.GenerateAlias(UsedNames)

	local OuterFinish = math_random(MinOuterIterations, MaxOuterIterations)
	local InnerFinish = math_random(MinInnerIterations, MaxInnerIterations)
	local InnerBreakAt = math_random(2, InnerFinish)

	local InnerLoop = {
		type = "NumericForStatement",
		variable = make_identifier(InnerIndexName),
		start = make_number(1),
		["end"] = make_number(InnerFinish),
		body = {
			{
				type = "IfStatement",
				clauses = {
					{
						type = "IfClause",
						condition = {
							type = "BinaryExpression",
							operator = "==",
							left = make_identifier(InnerIndexName),
							right = make_number(InnerBreakAt),
						},
						body = {
							{ type = "BreakStatement" },
						},
					},
				},
			},
		},
	}

	local OuterLoop = {
		type = "NumericForStatement",
		variable = make_identifier(OuterIndexName),
		start = make_number(1),
		["end"] = make_number(OuterFinish),
		body = {
			InnerLoop,
			{
				type = "AssignmentStatement",
				variables = { make_identifier(AccumulatorName) },
				init = {
					{
						type = "BinaryExpression",
						operator = "+",
						left = make_identifier(AccumulatorName),
						right = make_identifier(OuterIndexName),
					},
				},
			},
		},
	}

	return {
		type = "DoStatement",
		body = {
			{
				type = "LocalStatement",
				variables = { make_identifier(AccumulatorName) },
				init = { make_number(0) },
			},
			OuterLoop,
		},
	}
end

-- Traps are only planted in the script's outermost statement lists: the chunk
-- body, the entry function AddProto wraps it in, and the `do` / `if` blocks
-- nested inside those. Function bodies are skipped because the VM's per
-- instruction opcode handlers live in them, and loop bodies are skipped so a
-- trap never ends up running once per iteration of the script's own loops.
local function collect_nested_bodies(Node: any, NestedBodies: { table }): ()
	if not is_node(Node) then
		return
	end

	local NodeType = Node.type
	if NodeType == "DoStatement" then
		if Node.body then
			table_insert(NestedBodies, Node.body)
		end
		return
	end

	if NodeType == "IfStatement" then
		for _, Clause in next, Node.clauses or {} do
			if Clause.body then
				table_insert(NestedBodies, Clause.body)
			end
		end
		return
	end

	if NodeType == "ReturnStatement" then
		for _, Argument in next, Node.arguments or {} do
			if is_node(Argument) and Argument.type == "CallExpression" and is_node(Argument.base)
				and Argument.base.type == "FunctionDeclaration" and Argument.base.body
			then
				table_insert(NestedBodies, Argument.base.body)
			end
		end
	end
end

local function insert_traps(Body: { table }, UsedNames: { [string]: boolean }): ()
	local InsertLimit = #Body
	if InsertLimit > 0 and Body[InsertLimit].type == "ReturnStatement" then
		-- `return` has to stay the last statement of its block, so traps go before it.
		InsertLimit -= 1
	end

	local TrapCount = math_random(MinTrapCount, MaxTrapCount)
	for _ = 1, TrapCount do
		table_insert(Body, math_random(1, InsertLimit + 1), build_trap(UsedNames))
	end
end

function ControlFlowTraps:apply(Ast: table, Pipeline: table): table
	local StepConfig = Pipeline.Config.Steps.ControlFlowTraps or {}
	local Strength = math_min(math_max(StepConfig.Strength or DefaultStrength, 0), 100)
	if Strength <= 0 then
		return Ast
	end

	local UsedNames = {}

	local function walk_body(Body: { table }): ()
		local NestedBodies = {}
		for _, Statement in next, Body do
			collect_nested_bodies(Statement, NestedBodies)
		end

		for _, NestedBody in next, NestedBodies do
			walk_body(NestedBody)
		end

		if Strength >= 100 or math_random(1, 100) <= Strength then
			insert_traps(Body, UsedNames)
		end
	end

	walk_body(Ast.body)
	return Ast
end

return ControlFlowTraps
