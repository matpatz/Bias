local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler, Logger = ModuleHandler:GetModule("StepHandler"), ModuleHandler:GetModule("Logger")

local Macros = StepHandler:AddStep("Macros")
local math_random, string_gmatch = math.random, string.gmatch
local table_insert = table.insert
local bit32_bxor, bit32_lshift, bit32_band = bit32.bxor, bit32.lshift, bit32.band

local function HashString(Str: string): number
	local Hash = 5381
	for Index = 1, #Str do
		Hash = bit32_bxor(bit32_lshift(Hash, 5) + Hash, string.byte(Str, Index))
	end
	return bit32_band(Hash, 0x7FFFFFFF)
end

local FunctionMacros = {
	CFF = true,
	VM = true,
	JIT = true,
	JIT_MAX = true,
	NO_VIRTUALIZE = true,
	NO_UPVALUES = true,
	INLINE = true,
	OMIT = true,
	OMIT_FUNCTION = true,
	OMIT_CFF = true,
	OMIT_VM = true,
	OMIT_CONSTANTS = true,
	ENC_FUNC = true,
	ENCFUNC = true,
}

-- Function macros that wrap the argument in a proxy rather than just stripping the macro call.
-- NO_UPVALUES: wraps in a zero-upvalue proxy for callback compatibility.
local WrapperFunctionMacros = {
	NO_UPVALUES = function(InnerFn: table): table
		local Vararg = { type = "VarargLiteral" }
		return {
			type = "CallExpression",
			base = {
				type = "FunctionDeclaration",
				parameters = { { type = "Identifier", name = "fn" } },
				body = { {
					type = "ReturnStatement",
					arguments = { {
						type = "FunctionDeclaration",
						parameters = { Vararg },
						body = { {
							type = "ReturnStatement",
							arguments = { {
								type = "CallExpression",
								base = { type = "Identifier", name = "fn" },
								arguments = { Vararg },
							} },
						} },
					} },
				} },
			},
			arguments = { InnerFn },
		}
	end,
}

local function EnsureDecoder(Ast: table, Pipeline: table)
	if Pipeline.Decode85Injected then
		return
	end
	Pipeline.Decode85Injected = true

	local EncryptStringsStep = require("./EncryptStrings")
	local ParserModule = ModuleHandler:GetModule("Parser")

	if not EncryptStringsStep.CachedDecoderAst then
		EncryptStringsStep.CachedDecoderAst = ParserModule:Parse(EncryptStringsStep.DecoderSource)
	end
	local DecoderAst = EncryptStringsStep.CachedDecoderAst

	for _, Global in next, DecoderAst.globals do
		local Found = false
		for _, Existing in next, Ast.globals do
			if Existing.name == Global.name then
				Found = true
				break
			end
		end
		if not Found then
		table_insert(Ast.globals, Global)
		end
	end

	for Index = #DecoderAst.body, 1, -1 do
		table_insert(Ast.body, 1, DecoderAst.body[Index])
	end

	Pipeline.Tables = Pipeline.Tables or {}
	table_insert(Pipeline.Tables, "Decode85")
	table_insert(Pipeline.Tables, "XorDecode")
	table_insert(Pipeline.Tables, "MojibakeDecode")
end

local function MakeDecodeCall(Encoded: string, Length: number): table
	local Key = math_random(1, 255)
	local Mojibaked = require("./EncryptStrings").Mojibake(require("./EncryptStrings").XorEncode(Encoded, Key))
	return {
		type = "CallExpression",
		base = { type = "Identifier", name = "Decode85", isLocal = true },
		arguments = {
			{
				type = "CallExpression",
				base = { type = "Identifier", name = "XorDecode", isLocal = true },
				arguments = {
					{
						type = "CallExpression",
						base = { type = "Identifier", name = "MojibakeDecode", isLocal = true },
						arguments = {
							{ type = "StringLiteral", value = Mojibaked, raw = '"' .. Mojibaked .. '"' },
						},
					},
					{ type = "NumericLiteral", value = Key, raw = tostring(Key) },
				},
			},
			{ type = "NumericLiteral", value = Length, raw = tostring(Length) },
		},
	}
end

local function MakeRngCall(): table
	return {
		type = "CallExpression",
		base = {
			type = "MemberExpression",
			base = { type = "Identifier", name = "math", isLocal = false },
			indexer = ".",
			identifier = { type = "Identifier", name = "random" },
		},
		arguments = {
			{ type = "NumericLiteral", value = 0, raw = "0" },
			{ type = "NumericLiteral", value = 2147483647, raw = "2147483647" },
		},
	}
end

local ExpressionMacros = {
	OBFUSCATED = function(_, _)
		return { type = "BooleanLiteral", value = true, raw = "true" }
	end,
	LINE = function(Node, _)
		local Loc = Node.loc or {}
		local Line = Loc.start and Loc.start.line or 0
		return { type = "NumericLiteral", value = Line, raw = tostring(Line) }
	end,
	CRASH = function(_, _)
		return {
			type = "CallExpression",
			base = { type = "Identifier", name = "error", isLocal = false },
			arguments = { { type = "StringLiteral", value = "CRASH", raw = '"CRASH"' } },
		}
	end,
	ENCSTR = function(Node, Ast, Pipeline)
		local Arguments = Node.arguments
		if not Arguments or not Arguments[1] then
			return nil
		end
		local Arg = Arguments[1]
		if Arg.type ~= "StringLiteral" then
			return Arg
		end
		local Str = Arg.value or ""
		if #Str == 0 then
			return Arg
		end
		EnsureDecoder(Ast, Pipeline)
		local Encoded, Length = require("./EncryptStrings").Encode85(Str)
		return MakeDecodeCall(Encoded, Length)
	end,
	ENCNUM = function(Node, _)
		local Arguments = Node.arguments
		if not Arguments or not Arguments[1] then
			return nil
		end
		local Arg = Arguments[1]
		if Arg.type ~= "NumericLiteral" then
			return nil
		end
		return require("./NumbersToExpressions").GenBitExpr(Arg.value, 2)
	end,
	ENC_STR = function(Node, Ast, Pipeline)
		local Arguments = Node.arguments
		if not Arguments or not Arguments[1] then
			return nil
		end
		local Arg = Arguments[1]
		if Arg.type ~= "StringLiteral" then
			return Arg
		end
		local Str = Arg.value or ""
		if #Str == 0 then
			return Arg
		end
		EnsureDecoder(Ast, Pipeline)
		local Encoded, Length = require("./EncryptStrings").Encode85(Str)
		return MakeDecodeCall(Encoded, Length)
	end,
	COMPRESS = function(Node, Ast, Pipeline)
		local Arguments = Node.arguments
		if not Arguments or not Arguments[1] then
			return nil
		end
		local Arg = Arguments[1]
		if Arg.type ~= "StringLiteral" then
			return Arg
		end
		local Str = Arg.value or ""
		if #Str == 0 then
			return Arg
		end
		EnsureDecoder(Ast, Pipeline)
		local Encoded, Length = require("./EncryptStrings").Encode85(Str)
		return MakeDecodeCall(Encoded, Length)
	end,
	INDEX_TO_NUM = function(Node, _)
		local Arguments = Node.arguments
		if not Arguments or not Arguments[1] then
			return nil
		end
		local TableArg = Arguments[1]
		if TableArg.type ~= "TableConstructorExpression" then
			return TableArg
		end
		local NewFields = {}
		for _, Field in next, TableArg.fields do
			if Field.type == "TableKeyString" and Field.key and Field.key.name then
				local Hash = HashString(Field.key.name)
				NewFields[#NewFields + 1] = {
					type = "TableKey",
					key = { type = "NumericLiteral", value = Hash, raw = "[" .. tostring(Hash) .. "]" },
					value = Field.value,
				}
			else
				NewFields[#NewFields + 1] = Field
			end
		end
		return {
			type = "TableConstructorExpression",
			fields = NewFields,
		}
	end,
	GET_RNG_SEED = function(_, _)
		return MakeRngCall()
	end,
	GET_RNG = function(_, _)
		return MakeRngCall()
	end,
}

-- Expression macros that only work as plain identifiers, not as function calls.
local NonCallableExpressionMacros = {
	OBFUSCATED = true,
	CRASH = true,
}

-- Macros that replace the entire CallStatement rather than just the CallExpression.
local StatementMacros = {
	CRASH = function()
		return {
			type = "WhileStatement",
			condition = { type = "BooleanLiteral", value = true, raw = "true" },
			body = {},
		}
	end,
}

local function IsNode(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function WalkReplace(Node: table, ReplaceFn: (table) -> ())
	if not IsNode(Node) then
		return
	end
	ReplaceFn(Node)

	for Index = 1, #Node do
		local Child = Node[Index]
		if IsNode(Child) then
			WalkReplace(Child, ReplaceFn)
		end
	end

	for Key, Value in next, Node do
		if type(Key) == "string" then
			if IsNode(Value) then
				WalkReplace(Value, ReplaceFn)
			elseif type(Value) == "table" then
				for _, Item in next, Value do
					if IsNode(Item) then
						WalkReplace(Item, ReplaceFn)
					end
				end
			end
		end
	end
end

local function SpliceIntoParent(Node: table, Replacement: table)
	for Key in next, Node do
		Node[Key] = nil
	end
	for Key, Value in next, Replacement do
		Node[Key] = Value
	end
end

local function EvaluateCondition(Node: table): boolean?
	if not IsNode(Node) then
		return nil
	end
	if Node.type == "BooleanLiteral" then
		return Node.value
	end
	if Node.type == "UnaryExpression" and Node.operator == "not" then
		local Inner = EvaluateCondition(Node.argument)
		if Inner ~= nil then
			return not Inner
		end
	end
	if Node.type == "BinaryExpression" and Node.operator == "and" then
		local Left = EvaluateCondition(Node.left)
		local Right = EvaluateCondition(Node.right)
		if Left ~= nil and Right ~= nil then
			return Left and Right
		end
		if Left ~= nil then
			return Left and Right
		end
		if Right ~= nil then
			return Left and Right
		end
	end
	if Node.type == "BinaryExpression" and Node.operator == "or" then
		local Left = EvaluateCondition(Node.left)
		local Right = EvaluateCondition(Node.right)
		if Left ~= nil and Right ~= nil then
			return Left or Right
		end
		if Left ~= nil and Left == true then
			return true
		end
		if Right ~= nil and Right == true then
			return true
		end
	end
	return nil
end

local function DeadCodeElimination(Node: table)
	if not IsNode(Node) then
		return
	end

	if Node.type == "IfStatement" then
		local Clauses = Node.clauses
		if Clauses then
			for ClauseIndex, Clause in next, Clauses do
				if IsNode(Clause) and (Clause.type == "IfClause" or Clause.type == "ElseifClause") then
					local CondValue = EvaluateCondition(Clause.condition)
					if CondValue ~= nil then
						if CondValue then
							local ClauseBody = Clause.body or {}
							for Key in next, Node do Node[Key] = nil end
							Node.type = "DoStatement"
							Node.body = ClauseBody
							DeadCodeElimination(Node)
							return
						else
							local FallbackBody = nil
							for FallbackIndex = ClauseIndex + 1, #Clauses do
								local NextClause = Clauses[FallbackIndex]
								if IsNode(NextClause) then
									if NextClause.type == "ElseClause" then
										FallbackBody = NextClause.body or {}
										break
									elseif NextClause.type == "IfClause" or NextClause.type == "ElseifClause" then
										local NextCond = EvaluateCondition(NextClause.condition)
										if NextCond == nil then
											break
										elseif NextCond then
											FallbackBody = NextClause.body or {}
											break
										end
									end
								end
							end
							for Key in next, Node do Node[Key] = nil end
							Node.type = "DoStatement"
							Node.body = FallbackBody or {}
							DeadCodeElimination(Node)
							return
						end
					end
				end
			end
		end
	end

	for Index = 1, #Node do
		local Child = Node[Index]
		if IsNode(Child) then
			DeadCodeElimination(Child)
		end
	end
	for Key, Value in next, Node do
		if type(Key) == "string" then
			if IsNode(Value) then
				DeadCodeElimination(Value)
			elseif type(Value) == "table" then
				for _, Item in next, Value do
					if IsNode(Item) then
						DeadCodeElimination(Item)
					end
				end
			end
		end
	end
end

function Macros:apply(ast: table, pipeline: table): table
	local MacroList = pipeline.Config.DeveloperSettings and pipeline.Config.DeveloperSettings.Macros
		and pipeline.Config.DeveloperSettings.Macros.MacroList or {}
	local Available = {}
	for Name in next, MacroList do
		Available[Name] = true
	end

	-- Comment-based function macros: `--! @XXX` directly above a function
	-- declaration marks that function. Attach the metadata and strip the marker
	-- comments so they never leak into the obfuscated output.
	local FunctionDeclarations = {}
	local function CollectFunctionDeclarations(Node: table)
		if not IsNode(Node) then
			return
		end
		if Node.type == "FunctionDeclaration" then
			local FunctionLine = Node.loc and Node.loc.start and Node.loc.start.line or 0
			FunctionDeclarations[#FunctionDeclarations + 1] = { Node = Node, Line = FunctionLine }
		end
		for Index = 1, #Node do
			local Child = Node[Index]
			if IsNode(Child) then
				CollectFunctionDeclarations(Child)
			end
		end
		for Key, Value in next, Node do
			if type(Key) == "string" then
				if IsNode(Value) then
					CollectFunctionDeclarations(Value)
				elseif type(Value) == "table" then
					for _, Item in next, Value do
						if IsNode(Item) then
							CollectFunctionDeclarations(Item)
						end
					end
				end
			end
		end
	end
	CollectFunctionDeclarations(ast)

	local ProcessedComments = {}
	for _, Comment in next, ast.comments or {} do
		if Comment.type ~= "Comment" then
			continue
		end
		local CommentLine = Comment.loc and Comment.loc.start and Comment.loc.start.line or 0
		local FoundMacro = false
		for Name in string_gmatch(Comment.value or "", "@([%w_]+)") do
			if not Available[Name] then
				continue
			end
			FoundMacro = true
			if FunctionMacros[Name] then
				local Target = nil
				for _, FunctionDecl in next, FunctionDeclarations do
					if FunctionDecl.Line >= CommentLine then
						Target = FunctionDecl.Node
						break
					end
				end
				if Target then
					Target.MacroMetadata = Target.MacroMetadata or {}
					Target.MacroMetadata[Name] = true
				end
			end
		end
		if FoundMacro then
			ProcessedComments[Comment] = true
		end
	end
	if next(ProcessedComments) then
		local RemainingComments = {}
		for _, Comment in next, ast.comments or {} do
			if not ProcessedComments[Comment] then
				RemainingComments[#RemainingComments + 1] = Comment
			end
		end
		ast.comments = RemainingComments
	end

	local function ReplaceMacro(Node)
		if Node.type == "CallStatement" and Node.expression and Node.expression.type == "CallExpression"
			and Node.expression.base and Node.expression.base.type == "Identifier" then
			local Name = Node.expression.base.name
			if Available[Name] and StatementMacros[Name] then
				SpliceIntoParent(Node, StatementMacros[Name]())
				return
			end
		end

		if Node.type == "CallExpression" and Node.base and Node.base.type == "Identifier" then
			local Name = Node.base.name
			if not Available[Name] then
				return
			end

			if FunctionMacros[Name] then
				if WrapperFunctionMacros[Name] then
					local FnArg = Node.arguments and Node.arguments[1]
					if FnArg and IsNode(FnArg) then
						SpliceIntoParent(Node, WrapperFunctionMacros[Name](FnArg))
					end
				else
					local FnArg = Node.arguments and Node.arguments[1]
					if FnArg and IsNode(FnArg) then
						FnArg.MacroMetadata = FnArg.MacroMetadata or {}
						FnArg.MacroMetadata[Name] = true
						SpliceIntoParent(Node, FnArg)
					end
				end
				return
			end

			if not NonCallableExpressionMacros[Name] then
				local Handler = ExpressionMacros[Name]
				if Handler then
					local Replacement = Handler(Node, ast, pipeline)
					if Replacement then
						SpliceIntoParent(Node, Replacement)
					end
				end
			end
			return
		end

		if Node.type == "Identifier" and Available[Node.name] and ExpressionMacros[Node.name] then
			local Replacement = ExpressionMacros[Node.name](Node, ast, pipeline)
			if Replacement then
				SpliceIntoParent(Node, Replacement)
			end
		end
	end

	for _, Statement in next, ast.body or {} do
		if IsNode(Statement) then
			WalkReplace(Statement, ReplaceMacro)
		end
	end

	DeadCodeElimination(ast)

	pipeline.MacroMetadata = {}
	local function CollectMetadata(Node)
		if not IsNode(Node) then
			return
		end
		if Node.type == "FunctionDeclaration" and Node.MacroMetadata then
			pipeline.MacroMetadata[Node] = Node.MacroMetadata
		end
		for Index = 1, #Node do
			local Child = Node[Index]
			if IsNode(Child) then
				CollectMetadata(Child)
			end
		end
		for Key, Value in next, Node do
			if type(Key) == "string" then
				if IsNode(Value) then
					CollectMetadata(Value)
				elseif type(Value) == "table" then
					for _, Item in next, Value do
						if IsNode(Item) then
							CollectMetadata(Item)
						end
					end
				end
			end
		end
	end
	CollectMetadata(ast)

	return ast
end

return Macros
