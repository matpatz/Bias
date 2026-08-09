local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler, Logger = ModuleHandler:GetModule("StepHandler"), ModuleHandler:GetModule("Logger")

local ControlFlowFlattening = StepHandler:AddStep("ControlFlowFlattening")
local math_ceil, math_floor, math_max = math.ceil, math.floor, math.max
local table_remove = table.remove

local UnhandledTypes = {
	WhileStatement = true,
	RepeatStatement = true,
	ForNumericStatement = true,
	ForGenericStatement = true,
	BreakStatement = true,
}

local function IsNode(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function ContainsUnhandled(Body: table): boolean
	for _, Statement in next, Body or {} do
		if not IsNode(Statement) then
			continue
		end
		if UnhandledTypes[Statement.type] then
			return true
		end
		if Statement.type == "DoStatement" then
			if ContainsUnhandled(Statement.body) then
				return true
			end
		end
		if Statement.type == "IfStatement" then
			for _, Clause in next, Statement.clauses or {} do
				if ContainsUnhandled(Clause.body) then
					return true
				end
			end
		end
	end
	return false
end

local function FlattenBody(Body: table): {table}
	local Blocks, NextState = {}, 1

	local function NewBlock()
		local Block = { id = NextState, stmts = {} }
		NextState = NextState + 1
		Blocks[#Blocks + 1] = Block
		return Block
	end

	local function ProcessStatements(Statements, CurrentBlock)
		for _, Statement in next, Statements do
			if not IsNode(Statement) then
				continue
			end

			local Type = Statement.type

			if Type == "ReturnStatement" then
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
				CurrentBlock.returns = true
				CurrentBlock = NewBlock()
			elseif Type == "IfStatement" then
				local AfterBlock = NewBlock()
				local ProcessedClauses = {}

				for _, Clause in next, Statement.clauses or {} do
					local ClauseBody = ProcessStatements(Clause.body or {}, NewBlock())
					if Clause.type == "ElseClause" then
						ProcessedClauses[#ProcessedClauses + 1] = {
							type = "ElseClause",
							body = ClauseBody.stmts,
						}
					else
						local ClauseType = (Clause.type == "IfClause") and "IfClause" or "ElseifClause"
						ProcessedClauses[#ProcessedClauses + 1] = {
							type = ClauseType,
							condition = Clause.condition,
							body = ClauseBody.stmts,
						}
					end
				end

				for _, Clause in next, ProcessedClauses do
					Clause.body[#Clause.body + 1] = {
						type = "AssignmentStatement",
						variables = { { type = "Identifier", name = "CffState", isLocal = true } },
						init = { { type = "NumericLiteral", value = AfterBlock.id, raw = tostring(AfterBlock.id) } },
					}
				end

				if #ProcessedClauses > 0 then
					CurrentBlock.stmts[#CurrentBlock.stmts + 1] = {
						type = "IfStatement",
						clauses = ProcessedClauses,
					}
				end

				CurrentBlock = AfterBlock
			elseif Type == "DoStatement" then
				if Statement.body then
					CurrentBlock = ProcessStatements(Statement.body, CurrentBlock)
				end
			elseif Type == "LocalStatement" or Type == "AssignmentStatement" or Type == "CallStatement" then
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
			else
				CurrentBlock.stmts[#CurrentBlock.stmts + 1] = Statement
			end
		end
		return CurrentBlock
	end

	ProcessStatements(Body, NewBlock())

	while #Blocks > 0 and #Blocks[#Blocks].stmts == 0 and not Blocks[#Blocks].returns do
		table_remove(Blocks)
	end

	return Blocks
end

local function InsertDummyBlocks(Blocks: {table}, Strength: number): {table}
	if Strength <= 0 or #Blocks <= 1 then
		return Blocks
	end

	local Result = {}
	local TotalDummies = math_floor(Strength)
	local Gaps = #Blocks - 1
	local DummiesPerGap = math_max(math_ceil(TotalDummies / Gaps), 1)

	for Index, Block in next, Blocks do
		Result[#Result + 1] = Block

		if Index < #Blocks then
			for _ = 1, DummiesPerGap do
				Result[#Result + 1] = {
					stmts = {
						{
							type = "LocalStatement",
							variables = { { type = "Identifier", name = "_DummyVariable", isLocal = true } },
							init = { { type = "NumericLiteral", value = 0, raw = "0" } },
						},
					},
				}
			end
		end
	end

	for Index, Block in next, Result do
		Block.id = Index
	end

	return Result
end

local function BuildStateMachine(Blocks: {table}): {table}
	local Body = {}

	Body[1] = {
		type = "LocalStatement",
		variables = {
			{ type = "Identifier", name = "CffReturn", isLocal = true },
			{ type = "Identifier", name = "CffHasReturn", isLocal = true },
		},
		init = {
			{ type = "NilLiteral" },
			{ type = "BooleanLiteral", value = false, raw = "false" },
		},
	}

	Body[2] = {
		type = "LocalStatement",
		variables = { { type = "Identifier", name = "CffState", isLocal = true } },
		init = { { type = "NumericLiteral", value = 1, raw = "1" } },
	}

	local Clauses = {}
	for _, Block in next, Blocks do
		local ClauseBody = {}

		for _, Statement in next, Block.stmts do
			ClauseBody[#ClauseBody + 1] = Statement
		end

		if Block.returns then
			ClauseBody[#ClauseBody + 1] = {
				type = "AssignmentStatement",
				variables = { { type = "Identifier", name = "CffHasReturn", isLocal = true } },
				init = { { type = "BooleanLiteral", value = true, raw = "true" } },
			}
			ClauseBody[#ClauseBody + 1] = {
				type = "AssignmentStatement",
				variables = { { type = "Identifier", name = "CffState", isLocal = true } },
				init = { { type = "NumericLiteral", value = -1, raw = "-1" } },
			}
		else
			local NextId = -1
			for Index = Block.id, #Blocks do
				if Index > Block.id and (#Blocks[Index].stmts > 0 or Blocks[Index].returns) then
					NextId = Blocks[Index].id
					break
				end
			end
			if NextId >= 0 then
				ClauseBody[#ClauseBody + 1] = {
					type = "AssignmentStatement",
					variables = { { type = "Identifier", name = "CffState", isLocal = true } },
					init = { { type = "NumericLiteral", value = NextId, raw = tostring(NextId) } },
				}
			end
		end

		Clauses[#Clauses + 1] = {
			type = "IfClause",
			condition = {
				type = "BinaryExpression",
				operator = "==",
				left = { type = "Identifier", name = "CffState", isLocal = true },
				right = { type = "NumericLiteral", value = Block.id, raw = tostring(Block.id) },
			},
			body = ClauseBody,
		}
	end

	Clauses[#Clauses + 1] = {
		type = "IfClause",
		condition = {
			type = "BinaryExpression",
			operator = "==",
			left = { type = "Identifier", name = "CffState", isLocal = true },
			right = { type = "NumericLiteral", value = -1, raw = "-1" },
		},
		body = { { type = "BreakStatement" } },
	}

	Body[3] = {
		type = "WhileStatement",
		condition = { type = "BooleanLiteral", value = true, raw = "true" },
		body = {
			{
				type = "IfStatement",
				clauses = Clauses,
			},
		},
	}

	Body[4] = {
		type = "IfStatement",
		clauses = {
			{
				type = "IfClause",
				condition = { type = "Identifier", name = "CffHasReturn", isLocal = true },
				body = {
					{
						type = "ReturnStatement",
						arguments = { { type = "Identifier", name = "CffReturn", isLocal = true } },
					},
				},
			},
		},
	}

	return Body
end

function ControlFlowFlattening:apply(ast: table, pipeline: table): table
	local Metadata, Processed, Strength = pipeline.MacroMetadata or {}, {}, pipeline.Config.Steps.ControlFlowFlattening.Strength or 0

	local function Walk(Node)
		if not IsNode(Node) then
			return
		end

		if Node.type == "FunctionDeclaration" then
			local Meta = Node.MacroMetadata or Metadata[Node] or {}
			local ShouldFlatten = not (Meta.OMIT or Meta.OMIT_FUNCTION or Meta.OMIT_CFF)

			if ShouldFlatten and Node.body then
				if ContainsUnhandled(Node.body) then
					Logger:Info("CFF skipped function: contains unhandled control flow (loops/break)")
				else
					local Blocks = FlattenBody(Node.body)
					if #Blocks > 1 then
						Blocks = InsertDummyBlocks(Blocks, Strength)
						Node.body = BuildStateMachine(Blocks)
					end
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
