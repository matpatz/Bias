local ModuleHandler = require("../../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local Logger = ModuleHandler:GetModule("Logger")

local ControlFlowFlattening = StepHandler:AddStep("ControlFlowFlattening")
local math_floor = math.floor
local math_max = math.max
local math_random = math.random

--local bit32_bxor = bit32.bxor

local table_insert 
local table_remove
local table_insert = table.insert
local table_remove = table.remove
local table_sort = table.sort
local ExitToken = 4294967295

local function is_node(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function generate_token(): number
	return math_random(1, 2147483646)
end

local function generate_name(Prefix: string): string
	return Prefix .. tostring(math_random(100000, 999999))
end
-- AST node builders

local function make_identifier(Name: string): table
	return { type = "Identifier", name = Name, isLocal = true }
end

local function make_number_literal(Value: number): table
	return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
end

local function make_bool_literal(Value: boolean): table
	return { type = "BooleanLiteral", value = Value, raw = Value and "true" or "false" }
end

local function make_nil_literal(): table
	return { type = "NilLiteral" }
end

local function make_local_declaration(Names: {string}, Inits: {table}?): table
	local Variables = {}
	for _, Name in next, Names do
		Variables[#Variables + 1] = make_identifier(Name)
	end
	return { type = "LocalStatement", variables = Variables, init = Inits or {} }
end

local function make_assignment(Variable: string, Value: table): table
	return {
		type = "AssignmentStatement",
		variables = { make_identifier(Variable) },
		init = { Value },
	}
end

local function make_multi_assignment(Variables: {string}, Values: {table}): table
	local Targets = {}
	for _, Variable in next, Variables do
		Targets[#Targets + 1] = make_identifier(Variable)
	end
	return { type = "AssignmentStatement", variables = Targets, init = Values }
end

local function make_binary_expression(Op: string, Left: table, Right: table): table
	return { type = "BinaryExpression", operator = Op, left = Left, right = Right }
end

local function make_call(Func: table, Args: {table}): table
	return { type = "CallExpression", base = Func, arguments = Args }
end

local function make_xor_expression(A: table, B: table): table
	return make_call(
		{
			type = "MemberExpression",
			base = make_identifier("bit32"),
			identifier = make_identifier("bxor"),
			indexer = ".",
		},
		{ A, B }
	)
end

local function make_comparison_expression(Op: string, Left: table, Right: table): table
	return { type = "BinaryExpression", operator = Op, left = Left, right = Right }
end

-- Block structure:
--   token   = random 32-bit value (the decrypted dispatch key for this block)
--   stmts   = AST statements in this block
--   links   = {token, ...} -- next block tokens (resolved from nextTokens)
--   isReturn = true if this block ends with a return

local function new_block(Token: number): table
	return { token = Token, stmts = {}, isReturn = false }
end
-- Loop context stack for nested loops

local function push_loop(LoopStack: table, BreakToken: number, ContinueToken: number)
	LoopStack[#LoopStack + 1] = { breakToken = BreakToken, continueToken = ContinueToken }
end

local function pop_loop(LoopStack: table)
	table_remove(LoopStack)
end

local function get_loop_break_token(LoopStack: table): number?
	if #LoopStack > 0 then
		return LoopStack[#LoopStack].breakToken
	end
	return nil
end

local function get_loop_continue_token(LoopStack: table): number?
	if #LoopStack > 0 then
		return LoopStack[#LoopStack].continueToken
	end
	return nil
end

-- Flatten: decompose a function body into basic blocks connected by state tokens.
-- Each block is straight-line code ending with a state transition.
-- IfStatements are converted into conditional state assignments.

local function flatten_body(Body: table): {table}
	local Blocks = {}
	local Declarations = {}

	local function make_block(): table
		local Block = new_block(generate_token())
		Blocks[#Blocks + 1] = Block
		return Block
	end

	-- Build an AST node that sets CffState to Token (uses the CffKey variable).
	local function make_state_set(Token: number): table
		return make_assignment("CffState", make_xor_expression(
			make_number_literal(Token),
			make_identifier("CffKey")
		))
	end

	-- Build an if/else AST that sets CffState to one of two tokens based on a condition.
	-- Returns the IfStatement node.
	local function make_conditional_jump(Condition: table, TrueToken: number, FalseToken: number): table
		return {
			type = "IfStatement",
			clauses = {
				{
					type = "IfClause",
					condition = Condition,
					body = { make_state_set(TrueToken) },
				},
				{
					type = "ElseClause",
					body = { make_state_set(FalseToken) },
				},
			},
		}
	end

	-- Process statements into blocks. Returns the last block created.
	-- LoopStack: {{ breakToken, continueToken }, ...}
	local function process_statements(Statements: {table}, CurrentBlock: table, LoopStack: table): table
		for _, Statement in next, Statements do
			if not is_node(Statement) then
				continue
			end

			local StmtType = Statement.type

			-- Flattened blocks become clause bodies of one dispatch if-statement,
			-- so a local declared in one block would be invisible to every other
			-- block (and fall back to a nil global). Hoist every declaration to
			-- the function's top scope and replace it with a plain assignment.
			if StmtType == "LocalStatement" then
				local Names = {}
				for _, Variable in next, Statement.variables do
					Names[#Names + 1] = Variable.name
				end
				Declarations[#Declarations + 1] = make_local_declaration(Names, {})
				if #(Statement.init or {}) > 0 then
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = {
						type = "AssignmentStatement",
						variables = Statement.variables,
						init = Statement.init,
					}
				end
				continue
			end

			if StmtType == "FunctionDeclaration" and Statement.isLocal and Statement.identifier then
				local Name = Statement.identifier.name
				Declarations[#Declarations + 1] = make_local_declaration({ Name }, {})
				Statement.isLocal = false
				Statement.identifier = nil
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = {
					type = "AssignmentStatement",
					variables = { make_identifier(Name) },
					init = { Statement },
				}
				continue
			end

			if StmtType == "ReturnStatement" then
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
				CurrentBlock.isReturn = true
				return CurrentBlock

			elseif StmtType == "BreakStatement" then
				local BreakToken = get_loop_break_token(LoopStack)
				if BreakToken then
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_state_set(BreakToken)
				else
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
				end
				CurrentBlock = make_block()

			elseif StmtType == "IfStatement" then
				-- Decompose: each clause becomes its own body block, with links to the after-block.
				local AfterBlock = make_block()
				local AfterToken = AfterBlock.token

				-- Process each clause body into a new block
				local ClauseTokens = {}
				for _, Clause in next, Statement.clauses or {} do
					-- The clause is entered at its first block, but the body can end
					-- in a different block (a nested if/loop leaves its dispatch in
					-- the entry block and returns the block that follows it). Link
					-- the dispatch to the entry block, and put the fall-through on
					-- the block the body actually ends in.
					local ClauseEntryBlock = make_block()
					local ClauseFinalBlock = process_statements(Clause.body or {}, ClauseEntryBlock, LoopStack)
					-- Clause body falls through to AfterBlock
					if not ClauseFinalBlock.isReturn then
						ClauseFinalBlock.stmts[#ClauseFinalBlock.stmts + 1] = make_state_set(AfterToken)
					end
					ClauseTokens[#ClauseTokens + 1] = ClauseEntryBlock.token
				end

				-- Build the dispatch in the current block: chain of if/elseif/else setting state
				if #ClauseTokens == 1 then
					-- Single if (no else/elseif): jump to body if true, else fall through
					local Clause = Statement.clauses[1]
					local ElseToken = AfterToken
					if Clause.type == "ElseClause" then
						-- Unconditional jump
						CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_state_set(ClauseTokens[1])
					else
						CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_conditional_jump(
							Clause.condition, ClauseTokens[1], ElseToken
						)
					end
				else
					-- Multiple clauses: chain if/elseif/else
					local ChainClauses = {}
					for Index, Clause in next, Statement.clauses or {} do
						if Clause.type == "ElseClause" then
							ChainClauses[#ChainClauses + 1] = {
								type = "ElseClause",
								body = { make_state_set(ClauseTokens[Index]) },
							}
						else
							local ClauseType = (Clause.type == "IfClause") and "IfClause" or "ElseifClause"
							ChainClauses[#ChainClauses + 1] = {
								type = ClauseType,
								condition = Clause.condition,
								body = { make_state_set(ClauseTokens[Index]) },
							}
						end
					end
					-- If no ElseClause, add fallthrough to AfterBlock
					local HasElse = false
					for _, Clause in next, Statement.clauses or {} do
						if Clause.type == "ElseClause" then HasElse = true; break end
					end
					if not HasElse then
						ChainClauses[#ChainClauses + 1] = {
							type = "ElseClause",
							body = { make_state_set(AfterToken) },
						}
					end
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = {
						type = "IfStatement",
						clauses = ChainClauses,
					}
				end

				CurrentBlock = AfterBlock

			elseif StmtType == "WhileStatement" then
				local HeaderBlock = make_block()
				local BodyBlock = make_block()
				local ExitBlock = make_block()

				push_loop(LoopStack, ExitBlock.token, HeaderBlock.token)

				-- Header: if condition → body, else → exit
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = make_conditional_jump(
					Statement.condition, BodyBlock.token, ExitBlock.token
				)

				-- Link current to header
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_state_set(HeaderBlock.token)
				CurrentBlock = HeaderBlock

				-- Process body, link back to header
				BodyBlock = process_statements(Statement.body or {}, BodyBlock, LoopStack)
				if not BodyBlock.isReturn then
					BodyBlock.stmts[#BodyBlock.stmts + 1] = make_state_set(HeaderBlock.token)
				end

				pop_loop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "RepeatStatement" then
				local BodyBlock = make_block()
				local FooterBlock = make_block()
				local ExitBlock = make_block()

				push_loop(LoopStack, ExitBlock.token, FooterBlock.token)

				-- Link current to body
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_state_set(BodyBlock.token)
				CurrentBlock = BodyBlock

				-- Process body, link to footer
				CurrentBlock = process_statements(Statement.body or {}, CurrentBlock, LoopStack)
				if not CurrentBlock.isReturn then
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_state_set(FooterBlock.token)
				end

				-- Footer: if not condition → body, else → exit
				FooterBlock.stmts[#FooterBlock.stmts + 1] = make_conditional_jump(
					{
						type = "UnaryExpression",
						operator = "not",
						argument = Statement.condition,
					},
					BodyBlock.token,
					ExitBlock.token
				)

				pop_loop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "NumericForStatement" or StmtType == "ForNumericStatement" then
				local Variable = Statement.variable
				local StartExpr = Statement.start
				local EndExpr = Statement["end"] or Statement.end_
				local StepExpr = Statement.step or make_number_literal(1)
				local EndName = generate_name("CffForEnd")
				local StepName = generate_name("CffForStep")
				Declarations[#Declarations + 1] = make_local_declaration(
					{ EndName, StepName, Variable.name },
					{ make_nil_literal(), make_nil_literal(), make_nil_literal() }
				)

				local InitBlock = make_block()
				local HeaderBlock = make_block()
				local BodyBlock = make_block()
				local IncrementBlock = make_block()
				local ExitBlock = make_block()

				push_loop(LoopStack, ExitBlock.token, IncrementBlock.token)

				-- Evaluate loop bounds once, then initialize the loop variable.
				InitBlock.stmts[#InitBlock.stmts + 1] = make_multi_assignment(
					{ EndName, StepName, Variable.name },
					{ StartExpr, EndExpr, StepExpr }
				)
				InitBlock.stmts[#InitBlock.stmts + 1] = make_state_set(HeaderBlock.token)

				-- Header: positive steps use <=; negative steps use >=.
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = make_conditional_jump(
					{
						type = "LogicalExpression",
						operator = "or",
						left = {
							type = "LogicalExpression",
							operator = "and",
							left = make_comparison_expression(">=", make_identifier(StepName), make_number_literal(0)),
							right = make_comparison_expression("<=", make_identifier(Variable.name), make_identifier(EndName)),
						},
						right = {
							type = "LogicalExpression",
							operator = "and",
							left = make_comparison_expression("<", make_identifier(StepName), make_number_literal(0)),
							right = make_comparison_expression(">=", make_identifier(Variable.name), make_identifier(EndName)),
						},
					},
					BodyBlock.token,
					ExitBlock.token
				)

				-- Link current to init
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_state_set(InitBlock.token)
				CurrentBlock = InitBlock

				-- Process body, link to increment
				BodyBlock = process_statements(Statement.body or {}, BodyBlock, LoopStack)
				if not BodyBlock.isReturn then
					BodyBlock.stmts[#BodyBlock.stmts + 1] = make_state_set(IncrementBlock.token)
				end

				-- Increment: variable += step, then back to header
				IncrementBlock.stmts[#IncrementBlock.stmts + 1] = make_assignment(
					Variable.name,
					make_binary_expression("+", make_identifier(Variable.name), make_identifier(StepName))
				)
				IncrementBlock.stmts[#IncrementBlock.stmts + 1] = make_state_set(HeaderBlock.token)

				pop_loop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "GenericForStatement" or StmtType == "ForGenericStatement" then
				local Variables = Statement.variables
				local Iterators = Statement.iterators

				local InitBlock = make_block()
				local HeaderBlock = make_block()
				local BodyBlock = make_block()
				local ExitBlock = make_block()

				push_loop(LoopStack, ExitBlock.token, HeaderBlock.token)

				-- Init: call iterator to get func, state, first value
				InitBlock.stmts[#InitBlock.stmts + 1] = {
					type = "LocalStatement",
					variables = {
						make_identifier("CffGenFunc"),
						make_identifier("CffGenState"),
					},
					init = { Iterators[1], Iterators[2] or make_nil_literal() },
				}
				-- First value goes into the loop variable
				local FirstValueVar = "CffGenFirst"
				InitBlock.stmts[#InitBlock.stmts + 1] = make_local_declaration(
					{ FirstValueVar },
					{ Iterators[3] or make_nil_literal() }
				)
				if #Variables >= 1 then
					InitBlock.stmts[#InitBlock.stmts + 1] = make_assignment(Variables[1].name, make_identifier(FirstValueVar))
				end
				InitBlock.stmts[#InitBlock.stmts + 1] = make_state_set(HeaderBlock.token)

				-- Header: call func(state, prev) → check if first result is nil
				-- We need to call the function and check the result
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = make_local_declaration(
					{ FirstValueVar },
					{
						make_call(
							make_identifier("CffGenFunc"),
							{ make_identifier("CffGenState"), make_identifier(FirstValueVar) }
						),
					}
				)
				-- If result ~= nil → body, else → exit
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = make_conditional_jump(
					make_comparison_expression("~=", make_identifier(FirstValueVar), make_nil_literal()),
					BodyBlock.token,
					ExitBlock.token
				)

				-- Link current to init
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = make_state_set(InitBlock.token)
				CurrentBlock = InitBlock

				-- Process body: first statement should assign FirstValueVar to loop variables
				BodyBlock.stmts[#BodyBlock.stmts + 1] = {
					type = "LocalStatement",
					variables = {},
					init = {},
				}
				for VarIndex, Var in next, Variables do
					BodyBlock.stmts[#BodyBlock.stmts].variables[#BodyBlock.stmts[#BodyBlock.stmts].variables + 1] = make_identifier(Var.name)
					if VarIndex == 1 then
						BodyBlock.stmts[#BodyBlock.stmts].init[#BodyBlock.stmts[#BodyBlock.stmts].init + 1] = make_identifier(FirstValueVar)
					else
						BodyBlock.stmts[#BodyBlock.stmts].init[#BodyBlock.stmts[#BodyBlock.stmts].init + 1] = make_nil_literal()
					end
				end

				BodyBlock = process_statements(Statement.body or {}, BodyBlock, LoopStack)
				if not BodyBlock.isReturn then
					BodyBlock.stmts[#BodyBlock.stmts + 1] = make_state_set(HeaderBlock.token)
				end

				pop_loop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "DoStatement" then
				if Statement.body then
					CurrentBlock = process_statements(Statement.body, CurrentBlock, LoopStack)
				end

			else
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
			end
		end
		return CurrentBlock
	end

	local EntryBlock = make_block()
	local FinalBlock = process_statements(Body, EntryBlock, {})
	if not FinalBlock.isReturn then
		FinalBlock.stmts[#FinalBlock.stmts + 1] = make_state_set(ExitToken)
		FinalBlock.isReturn = true
	end

	-- Remove empty trailing blocks
	while #Blocks > 0 and #Blocks[#Blocks].stmts == 0 and not Blocks[#Blocks].isReturn do
		table_remove(Blocks)
	end

	return Blocks, Declarations
end

-- Dummy blocks: realistic-looking dead code that routes back to the real flow

local DummyTemplates = {
	function()
		return {
			{
				type = "IfStatement",
				clauses = {
					{
						type = "IfClause",
						condition = make_comparison_expression("==", make_identifier("Globals"), make_bool_literal(true)),
						body = { make_assignment("CffState", make_number_literal(0)) },
					},
				},
			},
		}
	end,
	function()
		return {
			{
				type = "IfStatement",
				clauses = {
					{
						type = "IfClause",
						condition = make_comparison_expression("==", make_identifier("CffState"), make_identifier("CffKey")),
						body = { make_assignment("CffState", make_number_literal(0)) },
					},
				},
			},
		}
	end,
	function()
		return {
			{
				type = "IfStatement",
				clauses = {
					{
						type = "IfClause",
						condition = make_comparison_expression("==", make_identifier("Registers"), make_bool_literal(true)),
						body = { make_assignment("CffState", make_number_literal(0)) },
					},
				},
			},
		}
	end,
	function()
		return {
			{
				type = "IfStatement",
				clauses = {
					{
						type = "IfClause",
						condition = make_comparison_expression("==", make_identifier("CffKey"), make_bool_literal(true)),
						body = { make_assignment("CffState", make_number_literal(0)) },
					},
				},
			},
		}
	end,
}

local function generate_dummy_block(): table
	local Template = DummyTemplates[math_random(1, #DummyTemplates)]
	local Block = new_block(generate_token())
	for _, Stmt in next, Template() do
		Block.stmts[#Block.stmts + 1] = Stmt
	end
	return Block
end

local function insert_dummy_blocks(Blocks: {table}, Strength: number): {table}
	if Strength <= 0 or #Blocks <= 1 then
		return Blocks
	end

	local Result = {}
	local TotalDummies = math_floor(Strength)
	for _, Block in next, Blocks do
		Result[#Result + 1] = Block
	end

	-- Dummies are deliberately unreachable. Routing by array adjacency is
	-- incorrect because CFG block creation order is not execution order.
	local DummiesPerGap = math_max(math_floor(TotalDummies / math_max(#Blocks - 1, 1)), 1)
	for _ = 1, math_max(#Blocks - 1, 1) do
		for _ = 1, DummiesPerGap do
			local Dummy = generate_dummy_block()
			local TargetBlock = Blocks[math_random(1, #Blocks)]
			Dummy.stmts[#Dummy.stmts + 1] = make_assignment("CffState", make_xor_expression(
				make_number_literal(TargetBlock.token),
				make_identifier("CffKey")
			))
			Result[#Result + 1] = Dummy
		end
	end

	return Result
end

-- Build the state machine AST

local function build_state_machine(Blocks: {table}, Declarations: {table}): {table}
	-- Ensure all tokens are unique
	local TokenSet = {}
	for _, Block in next, Blocks do
		while TokenSet[Block.token] do
			Block.token = generate_token()
		end
		TokenSet[Block.token] = true
	end

	-- Generate per-function XOR key
	local CffKey = math_random(1, 2147483646)

	local Body = {}

	-- CffKey constant
	Body[1] = make_local_declaration(
		{ "CffKey" },
		{ make_number_literal(CffKey) }
	)

	-- CffState = bit32.bxor(entryToken, CffKey)
	local EntryToken = Blocks[1] and Blocks[1].token or 1
	Body[2] = make_local_declaration(
		{ "CffState" },
		{ make_xor_expression(make_number_literal(EntryToken), make_number_literal(CffKey)) }
	)
	for _, Declaration in next, Declarations do
		Body[#Body + 1] = Declaration
	end

	-- Build dispatch clauses (one per block)
	-- Blocks already contain their own state transitions in stmts.
	-- Return blocks transition to the unsigned 32-bit exit token.
	local Clauses = {}
	for _, Block in next, Blocks do
		local ClauseBody = {}

		for _, Statement in next, Block.stmts do
			ClauseBody[#ClauseBody + 1] = Statement
		end

		local Condition = make_comparison_expression("==",
			make_xor_expression(make_identifier("CffState"), make_identifier("CffKey")),
			make_number_literal(Block.token)
		)

		Clauses[#Clauses + 1] = {
			type = "IfClause",
			condition = Condition,
			body = ClauseBody,
		}
	end

	-- Exit clause for return.
	Clauses[#Clauses + 1] = {
		type = "IfClause",
		condition = make_comparison_expression("==",
			make_xor_expression(make_identifier("CffState"), make_identifier("CffKey")),
			make_number_literal(ExitToken)
		),
		body = { { type = "BreakStatement" } },
	}

	-- Shuffle the dispatch clauses
	for Index = #Clauses, 2, -1 do
		local SwapWith = math_random(1, Index)
		Clauses[Index], Clauses[SwapWith] = Clauses[SwapWith], Clauses[Index]
	end

	-- Inject junk opaque-predicate clauses (never match but look like real dispatch)
	if #Clauses > 3 then
		local JunkCount = math_random(1, math_floor(#Clauses / 4))
		for _ = 1, JunkCount do
			local JunkClause = {
				type = "IfClause",
				condition = make_comparison_expression("==", make_identifier("CffState"), make_identifier("CffKey")),
				body = {},
			}
			table_insert(Clauses, math_random(1, #Clauses), JunkClause)
		end
	end

	Body[#Body + 1] = {
		type = "WhileStatement",
		condition = make_bool_literal(true),
		body = {
			{
				type = "IfStatement",
				clauses = Clauses,
			},
		},
	}

	return Body
end

-- Apply: walk AST and flatten eligible functions

function ControlFlowFlattening:apply(ast: table, pipeline: table): table
	local Metadata = pipeline.MacroMetadata or {}
	local Strength = pipeline.Config.Steps.ControlFlowFlattening.Strength or 0
	local DeadCode = pipeline.Config.Steps.ControlFlowFlattening.DeadCode
	if DeadCode == nil then DeadCode = true end

	local Visited = {}
	local function contains_loop(Node: any, Seen: table): boolean
		if type(Node) ~= "table" or Seen[Node] then
			return false
		end
		Seen[Node] = true
		if Node.type == "WhileStatement"
			or Node.type == "RepeatStatement"
			or Node.type == "NumericForStatement"
			or Node.type == "ForNumericStatement"
			or Node.type == "GenericForStatement"
			or Node.type == "ForGenericStatement" then
			return true
		end
		for _, Value in next, Node do
			if type(Value) == "table" and contains_loop(Value, Seen) then
				return true
			end
		end
		return false
	end

	local function has_recursive_call(Node: any, FunctionName: string, Seen: table): boolean
		if type(Node) ~= "table" or Seen[Node] then
			return false
		end
		Seen[Node] = true
		if Node.type == "CallExpression" and Node.base and Node.base.type == "Identifier" and Node.base.name == FunctionName then
			return true
		end
		for _, Value in next, Node do
			if type(Value) == "table" and has_recursive_call(Value, FunctionName, Seen) then
				return true
			end
		end
		return false
	end

	local function contains_nested_function(Node: any): boolean
		if type(Node) ~= "table" then
			return false
		end
		if Node.type == "FunctionDeclaration" or Node.type == "FunctionExpression" then
			return true
		end
		for _, Value in next, Node do
			if type(Value) == "table" and contains_nested_function(Value) then
				return true
			end
		end
		return false
	end

	local function walk(Node)
		if not is_node(Node) then
			return
		end
		if Visited[Node] then
			return
		end
		Visited[Node] = true

		if Node.type == "FunctionDeclaration" then
			local Meta = Node.MacroMetadata or Metadata[Node] or {}
			local ShouldFlatten = not (Meta.OMIT or Meta.OMIT_FUNCTION or Meta.OMIT_CFF)
			local FunctionName = Node.identifier and Node.identifier.name
			local IsRecursive = FunctionName and has_recursive_call(Node.body, FunctionName, {}) or false
			local HasLoop = contains_loop(Node.body, {})
			local HasNestedFunction = contains_nested_function(Node.body)

			if ShouldFlatten and not IsRecursive and not HasLoop and not HasNestedFunction and Node.body then
				local Blocks, Declarations = flatten_body(Node.body)
				if #Blocks > 1 then
					if DeadCode then
						Blocks = insert_dummy_blocks(Blocks, Strength)
					end
					Node.body = build_state_machine(Blocks, Declarations)
				end
			end
		end

		for Key, Value in next, Node do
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

	walk(ast)
	return ast
end

return ControlFlowFlattening
