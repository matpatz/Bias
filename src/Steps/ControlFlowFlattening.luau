local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler, Logger = ModuleHandler:GetModule("StepHandler"), ModuleHandler:GetModule("Logger")

local ControlFlowFlattening = StepHandler:AddStep("ControlFlowFlattening")
local math_floor, math_max, math_random = math.floor, math.max, math.random
local bit32_bxor = bit32.bxor
local table_insert, table_remove, table_sort = table.insert, table.remove, table.sort

local function IsNode(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function GenerateToken(): number
	return math_random(1, 2147483646)
end

-- ============================================================================
-- AST node builders
-- ============================================================================

local function MakeIdentifier(Name: string): table
	return { type = "Identifier", name = Name, isLocal = true }
end

local function MakeNumberLiteral(Value: number): table
	return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
end

local function MakeBoolLiteral(Value: boolean): table
	return { type = "BooleanLiteral", value = Value, raw = Value and "true" or "false" }
end

local function MakeNilLiteral(): table
	return { type = "NilLiteral" }
end

local function MakeLocalDecl(Names: {string}, Inits: {table}?): table
	local Variables = {}
	for _, Name in next, Names do
		Variables[#Variables + 1] = MakeIdentifier(Name)
	end
	return { type = "LocalStatement", variables = Variables, init = Inits or {} }
end

local function MakeAssign(Variable: string, Value: table): table
	return {
		type = "AssignmentStatement",
		variables = { MakeIdentifier(Variable) },
		init = { Value },
	}
end

local function MakeBinary(Op: string, Left: table, Right: table): table
	return { type = "BinaryExpression", operator = Op, left = Left, right = Right }
end

local function MakeCall(Func: table, Args: {table}): table
	return { type = "CallExpression", base = Func, arguments = Args }
end

local function MakeXorExpression(A: table, B: table): table
	return MakeCall(
		MakeIdentifier("bit32_bxor"),
		{ A, B }
	)
end

local function MakeComparison(Op: string, Left: table, Right: table): table
	return { type = "BinaryExpression", operator = Op, left = Left, right = Right }
end

-- ============================================================================
-- Block structure:
--   token   = random 32-bit value (the decrypted dispatch key for this block)
--   stmts   = AST statements in this block
--   links   = {token, ...} -- next block tokens (resolved from nextTokens)
--   isReturn = true if this block ends with a return
-- ============================================================================

local function NewBlock(Token: number): table
	return { token = Token, stmts = {}, isReturn = false }
end

-- ============================================================================
-- Loop context stack for nested loops
-- ============================================================================

local function PushLoop(LoopStack: table, BreakToken: number, ContinueToken: number)
	LoopStack[#LoopStack + 1] = { breakToken = BreakToken, continueToken = ContinueToken }
end

local function PopLoop(LoopStack: table)
	table_remove(LoopStack)
end

local function GetLoopBreakToken(LoopStack: table): number?
	if #LoopStack > 0 then
		return LoopStack[#LoopStack].breakToken
	end
	return nil
end

local function GetLoopContinueToken(LoopStack: table): number?
	if #LoopStack > 0 then
		return LoopStack[#LoopStack].continueToken
	end
	return nil
end

-- ============================================================================
-- Flatten: decompose a function body into basic blocks connected by state tokens.
-- Each block is straight-line code ending with a state transition.
-- IfStatements are converted into conditional state assignments.
-- ============================================================================

local function FlattenBody(Body: table): {table}
	local Blocks = {}

	local function MakeBlock(): table
		local Block = NewBlock(GenerateToken())
		Blocks[#Blocks + 1] = Block
		return Block
	end

	-- Build an AST node that sets CffState to Token (uses the CffKey variable).
	local function MakeStateSet(Token: number): table
		return MakeAssign("CffState", MakeXorExpression(
			MakeNumberLiteral(Token),
			MakeIdentifier("CffKey")
		))
	end

	-- Build an if/else AST that sets CffState to one of two tokens based on a condition.
	-- Returns the IfStatement node.
	local function MakeConditionalJump(Condition: table, TrueToken: number, FalseToken: number): table
		return {
			type = "IfStatement",
			clauses = {
				{
					type = "IfClause",
					condition = Condition,
					body = { MakeStateSet(TrueToken) },
				},
				{
					type = "ElseClause",
					body = { MakeStateSet(FalseToken) },
				},
			},
		}
	end

	-- Process statements into blocks. Returns the last block created.
	-- LoopStack: {{ breakToken, continueToken }, ...}
	local function ProcessStatements(Statements: {table}, CurrentBlock: table, LoopStack: table): table
		for _, Statement in next, Statements do
			if not IsNode(Statement) then
				continue
			end

			local StmtType = Statement.type

			if StmtType == "ReturnStatement" then
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
				CurrentBlock.isReturn = true
				CurrentBlock = MakeBlock()

			elseif StmtType == "BreakStatement" then
				local BreakToken = GetLoopBreakToken(LoopStack)
				if BreakToken then
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeStateSet(BreakToken)
				else
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
				end
				CurrentBlock = MakeBlock()

			elseif StmtType == "IfStatement" then
				-- Decompose: each clause becomes its own body block, with links to the after-block.
				local AfterBlock = MakeBlock()
				local AfterToken = AfterBlock.token

				-- Process each clause body into a new block
				local ClauseTokens = {}
				for _, Clause in next, Statement.clauses or {} do
					local ClauseBodyBlock = MakeBlock()
					ClauseBodyBlock = ProcessStatements(Clause.body or {}, ClauseBodyBlock, LoopStack)
					-- Clause body falls through to AfterBlock
					if not ClauseBodyBlock.isReturn then
						ClauseBodyBlock.stmts[#ClauseBodyBlock.stmts + 1] = MakeStateSet(AfterToken)
					end
					ClauseTokens[#ClauseTokens + 1] = ClauseBodyBlock.token
				end

				-- Build the dispatch in the current block: chain of if/elseif/else setting state
				if #ClauseTokens == 1 then
					-- Single if (no else/elseif): jump to body if true, else fall through
					local Clause = Statement.clauses[1]
					local ElseToken = AfterToken
					if Clause.type == "ElseClause" then
						-- Unconditional jump
						CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeStateSet(ClauseTokens[1])
					else
						CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeConditionalJump(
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
								body = { MakeStateSet(ClauseTokens[Index]) },
							}
						else
							local ClauseType = (Clause.type == "IfClause") and "IfClause" or "ElseifClause"
							ChainClauses[#ChainClauses + 1] = {
								type = ClauseType,
								condition = Clause.condition,
								body = { MakeStateSet(ClauseTokens[Index]) },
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
							body = { MakeStateSet(AfterToken) },
						}
					end
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = {
						type = "IfStatement",
						clauses = ChainClauses,
					}
				end

				CurrentBlock = AfterBlock

			elseif StmtType == "WhileStatement" then
				local HeaderBlock = MakeBlock()
				local BodyBlock = MakeBlock()
				local ExitBlock = MakeBlock()

				PushLoop(LoopStack, ExitBlock.token, HeaderBlock.token)

				-- Header: if condition → body, else → exit
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = MakeConditionalJump(
					Statement.condition, BodyBlock.token, ExitBlock.token
				)

				-- Link current to header
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeStateSet(HeaderBlock.token)
				CurrentBlock = HeaderBlock

				-- Process body, link back to header
				BodyBlock = ProcessStatements(Statement.body or {}, BodyBlock, LoopStack)
				if not BodyBlock.isReturn then
					BodyBlock.stmts[#BodyBlock.stmts + 1] = MakeStateSet(HeaderBlock.token)
				end

				PopLoop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "RepeatStatement" then
				local BodyBlock = MakeBlock()
				local FooterBlock = MakeBlock()
				local ExitBlock = MakeBlock()

				PushLoop(LoopStack, ExitBlock.token, FooterBlock.token)

				-- Link current to body
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeStateSet(BodyBlock.token)
				CurrentBlock = BodyBlock

				-- Process body, link to footer
				CurrentBlock = ProcessStatements(Statement.body or {}, CurrentBlock, LoopStack)
				if not CurrentBlock.isReturn then
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeStateSet(FooterBlock.token)
				end

				-- Footer: if not condition → body, else → exit
				FooterBlock.stmts[#FooterBlock.stmts + 1] = MakeConditionalJump(
					{
						type = "UnaryExpression",
						operator = "not",
						argument = Statement.condition,
					},
					BodyBlock.token,
					ExitBlock.token
				)

				PopLoop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "NumericForStatement" or StmtType == "ForNumericStatement" then
				local Variable = Statement.variable
				local StartExpr = Statement.start
				local EndExpr = Statement.end_
				local StepExpr = Statement.step or MakeNumberLiteral(1)

				local InitBlock = MakeBlock()
				local HeaderBlock = MakeBlock()
				local BodyBlock = MakeBlock()
				local IncrementBlock = MakeBlock()
				local ExitBlock = MakeBlock()

				PushLoop(LoopStack, ExitBlock.token, IncrementBlock.token)

				-- Init: set loop variable
				InitBlock.stmts[#InitBlock.stmts + 1] = MakeAssign(Variable.name, StartExpr)
				InitBlock.stmts[#InitBlock.stmts + 1] = MakeStateSet(HeaderBlock.token)

				-- Header: if variable <= end → body, else → exit
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = MakeConditionalJump(
					MakeComparison("<=", MakeIdentifier(Variable.name), EndExpr),
					BodyBlock.token,
					ExitBlock.token
				)

				-- Link current to init
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeStateSet(InitBlock.token)
				CurrentBlock = InitBlock

				-- Process body, link to increment
				BodyBlock = ProcessStatements(Statement.body or {}, BodyBlock, LoopStack)
				if not BodyBlock.isReturn then
					BodyBlock.stmts[#BodyBlock.stmts + 1] = MakeStateSet(IncrementBlock.token)
				end

				-- Increment: variable += step, then back to header
				IncrementBlock.stmts[#IncrementBlock.stmts + 1] = MakeAssign(
					Variable.name,
					MakeBinary("+", MakeIdentifier(Variable.name), StepExpr)
				)
				IncrementBlock.stmts[#IncrementBlock.stmts + 1] = MakeStateSet(HeaderBlock.token)

				PopLoop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "GenericForStatement" or StmtType == "ForGenericStatement" then
				local Variables = Statement.variables
				local Iterators = Statement.iterators

				local InitBlock = MakeBlock()
				local HeaderBlock = MakeBlock()
				local BodyBlock = MakeBlock()
				local ExitBlock = MakeBlock()

				PushLoop(LoopStack, ExitBlock.token, HeaderBlock.token)

				-- Init: call iterator to get func, state, first value
				InitBlock.stmts[#InitBlock.stmts + 1] = {
					type = "LocalStatement",
					variables = {
						MakeIdentifier("CffGenFunc"),
						MakeIdentifier("CffGenState"),
					},
					init = { Iterators[1], Iterators[2] or MakeNilLiteral() },
				}
				-- First value goes into the loop variable
				local FirstValueVar = "_CffGenFirst"
				InitBlock.stmts[#InitBlock.stmts + 1] = MakeLocalDecl(
					{ FirstValueVar },
					{ Iterators[3] or MakeNilLiteral() }
				)
				if #Variables >= 1 then
					InitBlock.stmts[#InitBlock.stmts + 1] = MakeAssign(Variables[1].name, MakeIdentifier(FirstValueVar))
				end
				InitBlock.stmts[#InitBlock.stmts + 1] = MakeStateSet(HeaderBlock.token)

				-- Header: call func(state, prev) → check if first result is nil
				-- We need to call the function and check the result
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = MakeLocalDecl(
					{ FirstValueVar },
					{
						MakeCall(
							MakeIdentifier("CffGenFunc"),
							{ MakeIdentifier("CffGenState"), MakeIdentifier(FirstValueVar) }
						),
					}
				)
				-- If result ~= nil → body, else → exit
				HeaderBlock.stmts[#HeaderBlock.stmts + 1] = MakeConditionalJump(
					MakeComparison("~=", MakeIdentifier(FirstValueVar), MakeNilLiteral()),
					BodyBlock.token,
					ExitBlock.token
				)

				-- Link current to init
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = MakeStateSet(InitBlock.token)
				CurrentBlock = InitBlock

				-- Process body: first statement should assign FirstValueVar to loop variables
				BodyBlock.stmts[#BodyBlock.stmts + 1] = {
					type = "LocalStatement",
					variables = {},
					init = {},
				}
				for VarIndex, Var in next, Variables do
					BodyBlock.stmts[#BodyBlock.stmts].variables[#BodyBlock.stmts[#BodyBlock.stmts].variables + 1] = MakeIdentifier(Var.name)
					if VarIndex == 1 then
						BodyBlock.stmts[#BodyBlock.stmts].init[#BodyBlock.stmts[#BodyBlock.stmts].init + 1] = MakeIdentifier(FirstValueVar)
					else
						BodyBlock.stmts[#BodyBlock.stmts].init[#BodyBlock.stmts[#BodyBlock.stmts].init + 1] = MakeNilLiteral()
					end
				end

				BodyBlock = ProcessStatements(Statement.body or {}, BodyBlock, LoopStack)
				if not BodyBlock.isReturn then
					BodyBlock.stmts[#BodyBlock.stmts + 1] = MakeStateSet(HeaderBlock.token)
				end

				PopLoop(LoopStack)
				CurrentBlock = ExitBlock

			elseif StmtType == "DoStatement" then
				if Statement.body then
					CurrentBlock = ProcessStatements(Statement.body, CurrentBlock, LoopStack)
				end

			else
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
			end
		end
		return CurrentBlock
	end

	local EntryBlock = MakeBlock()
	ProcessStatements(Body, EntryBlock, {})

	-- Remove empty trailing blocks
	while #Blocks > 0 and #Blocks[#Blocks].stmts == 0 and not Blocks[#Blocks].isReturn do
		table_remove(Blocks)
	end

	return Blocks
end

-- ============================================================================
-- Dummy blocks: realistic-looking dead code that routes back to the real flow
-- ============================================================================

local DummyTemplates = {
	function()
		local VarA = "_CffD" .. math_random(1000, 9999)
		local VarB = "_CffD" .. math_random(1000, 9999)
		return {
			MakeLocalDecl({ VarA }, { MakeNumberLiteral(math_random(0, 255)) }),
			MakeAssign(VarB, MakeBinary("+", MakeIdentifier(VarA), MakeNumberLiteral(math_random(1, 100)))),
		}
	end,
	function()
		local VarA = "_CffM" .. math_random(1000, 9999)
		local A, B = math_random(1, 100), math_random(1, 100)
		return {
			MakeLocalDecl({ VarA }, { MakeBinary("+", MakeNumberLiteral(A), MakeNumberLiteral(B)) }),
			MakeAssign(VarA, MakeBinary("*", MakeNumberLiteral(A), MakeNumberLiteral(B))),
		}
	end,
	function()
		local VarA = "_CffT" .. math_random(1000, 9999)
		return {
			MakeLocalDecl({ VarA }, { { type = "TableConstructorExpression", fields = {} } }),
			MakeAssign(VarA, MakeNilLiteral()),
		}
	end,
	function()
		local VarA = "_CffN" .. math_random(1000, 9999)
		local Val = math_random(0, 1)
		return {
			MakeLocalDecl({ VarA }, { MakeBoolLiteral(Val == 1) }),
			{
				type = "IfStatement",
				clauses = {
					{
						type = "IfClause",
						condition = MakeIdentifier(VarA),
						body = { MakeAssign(VarA, MakeBoolLiteral(false)) },
					},
				},
			},
		}
	end,
}

local function GenerateDummyBlock(): table
	local Template = DummyTemplates[math_random(1, #DummyTemplates)]
	local Block = NewBlock(GenerateToken())
	for _, Stmt in next, Template() do
		Block.stmts[#Block.stmts + 1] = Stmt
	end
	return Block
end

local function InsertDummyBlocks(Blocks: {table}, Strength: number): {table}
	if Strength <= 0 or #Blocks <= 1 then
		return Blocks
	end

	local Result = {}
	local TotalDummies = math_floor(Strength)
	local Gaps = #Blocks - 1
	local DummiesPerGap = math_max(math_floor(TotalDummies / Gaps), 1)

	for Index, Block in next, Blocks do
		Result[#Result + 1] = Block

		if Index < #Blocks then
			for _ = 1, DummiesPerGap do
				local Dummy = GenerateDummyBlock()
				-- Find what the NEXT real block is and set state to go there after dummy
				local NextToken = Blocks[Index + 1].token
				-- Find the state-set call at the end of the previous block and reroute through dummy
				local PrevBlock = Result[#Result]
				if PrevBlock and not PrevBlock.isReturn and #PrevBlock.stmts > 0 then
					local LastStmt = PrevBlock.stmts[#PrevBlock.stmts]
					-- Replace: if the last statement is a state-set, change its token to dummy
					if LastStmt.type == "AssignmentStatement"
						and LastStmt.variables[1]
						and LastStmt.variables[1].name == "CffState" then
						-- Reroute: previous → dummy
						LastStmt.init[1] = MakeXorExpression(
							MakeNumberLiteral(Dummy.token),
							MakeIdentifier("CffKey")
						)
					end
				end
				-- Dummy → next real block
				Dummy.stmts[#Dummy.stmts + 1] = MakeAssign("CffState", MakeXorExpression(
					MakeNumberLiteral(NextToken),
					MakeIdentifier("CffKey")
				))
				Result[#Result + 1] = Dummy
			end
		end
	end

	return Result
end

-- ============================================================================
-- Build the state machine AST
-- ============================================================================

local function BuildStateMachine(Blocks: {table}): {table}
	-- Ensure all tokens are unique
	local TokenSet = {}
	for _, Block in next, Blocks do
		while TokenSet[Block.token] do
			Block.token = GenerateToken()
		end
		TokenSet[Block.token] = true
	end

	-- Generate per-function XOR key
	local CffKey = math_random(1, 2147483646)

	local Body = {}

	-- CffReturn, CffHasReturn
	Body[1] = MakeLocalDecl(
		{ "CffReturn", "CffHasReturn" },
		{ MakeNilLiteral(), MakeBoolLiteral(false) }
	)

	-- CffKey constant
	Body[2] = MakeLocalDecl(
		{ "CffKey" },
		{ MakeNumberLiteral(CffKey) }
	)

	-- CffState = bit32.bxor(entryToken, CffKey)
	local EntryToken = Blocks[1] and Blocks[1].token or 1
	Body[3] = MakeLocalDecl(
		{ "CffState" },
		{ MakeXorExpression(MakeNumberLiteral(EntryToken), MakeNumberLiteral(CffKey)) }
	)

	-- Build dispatch clauses (one per block)
	-- Blocks already contain their own state transitions in stmts.
	-- We only need to add CffHasReturn/CffState=-1 for return blocks.
	local Clauses = {}
	for _, Block in next, Blocks do
		local ClauseBody = {}

		for _, Statement in next, Block.stmts do
			ClauseBody[#ClauseBody + 1] = Statement
		end

		if Block.isReturn then
			ClauseBody[#ClauseBody + 1] = MakeAssign("CffHasReturn", MakeBoolLiteral(true))
			ClauseBody[#ClauseBody + 1] = MakeAssign("CffState", MakeXorExpression(
				MakeNumberLiteral(-1),
				MakeNumberLiteral(CffKey)
			))
		end

		local Condition = MakeComparison("==",
			MakeXorExpression(MakeIdentifier("CffState"), MakeIdentifier("CffKey")),
			MakeNumberLiteral(Block.token)
		)

		Clauses[#Clauses + 1] = {
			type = "IfClause",
			condition = Condition,
			body = ClauseBody,
		}
	end

	-- Exit clause for return (token -1)
	Clauses[#Clauses + 1] = {
		type = "IfClause",
		condition = MakeComparison("==",
			MakeXorExpression(MakeIdentifier("CffState"), MakeIdentifier("CffKey")),
			MakeNumberLiteral(-1)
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
				condition = MakeComparison("==",
					MakeXorExpression(
						MakeBinary("*",
							MakeIdentifier("CffState"),
							MakeNumberLiteral(math_random(2, 997))
						),
						MakeNumberLiteral(math_random(1, 2147483646))
					),
					MakeNumberLiteral(math_random(1, 2147483646))
				),
				body = {},
			}
			table_insert(Clauses, math_random(1, #Clauses), JunkClause)
		end
	end

	Body[4] = {
		type = "WhileStatement",
		condition = MakeBoolLiteral(true),
		body = {
			{
				type = "IfStatement",
				clauses = Clauses,
			},
		},
	}

	Body[5] = {
		type = "IfStatement",
		clauses = {
			{
				type = "IfClause",
				condition = MakeIdentifier("CffHasReturn"),
				body = {
					{
						type = "ReturnStatement",
						arguments = { MakeIdentifier("CffReturn") },
					},
				},
			},
		},
	}

	return Body
end

-- ============================================================================
-- Apply: walk AST and flatten eligible functions
-- ============================================================================

function ControlFlowFlattening:apply(ast: table, pipeline: table): table
	local Metadata = pipeline.MacroMetadata or {}
	local Strength = pipeline.Config.Steps.ControlFlowFlattening.Strength or 0
	local DeadCode = pipeline.Config.Steps.ControlFlowFlattening.DeadCode
	if DeadCode == nil then DeadCode = true end

	local function Walk(Node)
		if not IsNode(Node) then
			return
		end

		if Node.type == "FunctionDeclaration" then
			local Meta = Node.MacroMetadata or Metadata[Node] or {}
			local ShouldFlatten = not (Meta.OMIT or Meta.OMIT_FUNCTION or Meta.OMIT_CFF)

			if ShouldFlatten and Node.body then
				local Blocks = FlattenBody(Node.body)
				if #Blocks > 1 then
					if DeadCode then
						Blocks = InsertDummyBlocks(Blocks, Strength)
					end
					Node.body = BuildStateMachine(Blocks)
				end
			end
		end

		for Index = 1, #Node do
			local Child = Node[Index]
			if IsNode(Child) then
				Walk(Child)
			end
		end
		for Key, Value in next, Node do
			if type(Key) == "string" and IsNode(Value) then
				Walk(Value)
			end
		end
	end

	Walk(ast)
	return ast
end

return ControlFlowFlattening
