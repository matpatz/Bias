local ModuleHandler = require("./ModuleHandler")

local Parser = ModuleHandler:AddModule("Parser")

local LuauParser = require("./Ast/LuauParser")
local Renderer = require("./Ast/LuauRenderer")
local debug_info = debug.info
local table_insert = table.insert

local function arr(x)
	if x == nil then return {} end
	return type(x) == "table" and x or {}
end

local BinaryOpStr = { "+", "-", "*", "/", "//", "%", "^", "..", "~=", "==", "<", "<=", ">", ">=", "and", "or" }
local UnaryOpStr = { "not", "-", "#" }
local CompoundOpStr = { "+=", "-=", "*=", "/=", "//=", "%=", "^=", "..=" }

local function ParseCompilerDirectives(Hotcomments: table): table
	local Directives = {}
	for _, Hotcomment in next, Hotcomments do
		local Content = string.lower(Hotcomment.content or "")
		local Name, Value = Content:match("^%s*(%S+)%s*(.-)%s*$")
		if Name == "optimize" then
			local OptimizationLevel = tonumber(Value)
			if OptimizationLevel and OptimizationLevel >= 0 and OptimizationLevel <= 2 then
				Directives.OptimizationLevel = math.floor(OptimizationLevel)
			end
		elseif Name == "strict" then
			Directives.Strict = true
		elseif Name == "nonstrict" then
			Directives.Strict = false
		end
	end
	return Directives
end

local function convertLocals(locals)
	local result = {}
	for _, l in next, locals do
		result[#result + 1] = { type = "Identifier", name = l.name, isLocal = true }
	end
	return result
end

local convertStat, convertExpr, convertStatInner, convertExprInner

local function convertBody(body)
	local result = {}
	for _, stat in next, body do
		local converted = convertStat(stat)
		if converted then
			result[#result + 1] = converted
		end
	end
	return result
end

local function convertExprs(exprs)
	local result = {}
	for _, e in next, exprs do
		result[#result + 1] = convertExpr(e)
	end
	return result
end

local function convertIfChain(node)
	local clauses = {}

	clauses[#clauses + 1] = {
		type = "IfClause",
		condition = convertExpr(node.condition),
		body = convertBody(node.thenbody and node.thenbody.body or {}),
	}

	local elseNode = node.elsebody
	while elseNode do
		if elseNode.kind == "StatIf" then
			clauses[#clauses + 1] = {
				type = "ElseifClause",
				condition = convertExpr(elseNode.condition),
				body = convertBody(elseNode.thenbody and elseNode.thenbody.body or {}),
			}
			elseNode = elseNode.elsebody
		else
			clauses[#clauses + 1] = {
				type = "ElseClause",
				body = convertBody(elseNode.kind == "StatBlock" and elseNode.body or { elseNode }),
			}
			break
		end
	end

	return { type = "IfStatement", clauses = clauses }
end

-- A compound assignment target like `t[idx()] op= v` must evaluate the index
-- expression exactly once. Naively desugaring to `t[idx()] = t[idx()] op v`
-- duplicates the index, which is wrong when it has side effects (e.g. a call).
-- expr_has_side_effects tells us whether an expression needs single evaluation.
local function expr_has_side_effects(Expr: any?): boolean
	local T = Expr and Expr.type
	if not T then
		return false
	end
	if T == "CallExpression" or T == "MemberCallExpression" or T == "StringCallExpression" then
		return true
	end
	if T == "TableConstructorExpression" or T == "FunctionDeclaration" or T == "VarargLiteral" then
		return true
	end
	if T == "MemberExpression" then
		return expr_has_side_effects(Expr.base) or expr_has_side_effects(Expr.identifier)
	end
	if T == "IndexExpression" then
		return expr_has_side_effects(Expr.base) or expr_has_side_effects(Expr.index)
	end
	if T == "UnaryExpression" then
		return expr_has_side_effects(Expr.argument)
	end
	if T == "BinaryExpression" or T == "LogicalExpression" then
		return expr_has_side_effects(Expr.left) or expr_has_side_effects(Expr.right)
	end
	if T == "IfExpression" then
		return expr_has_side_effects(Expr.condition) or expr_has_side_effects(Expr.trueExpr) or expr_has_side_effects(Expr.falseExpr)
	end
	return false
end

local CompoundTempIndex = 0
local function compound_temp_name(Suffix: string): string
	CompoundTempIndex += 1
	return "_" .. Suffix .. CompoundTempIndex
end

local function compound_local(Name: string, Init: table): table
	return {
		type = "LocalStatement",
		variables = { { type = "Identifier", name = Name, isLocal = true } },
		init = { Init },
	}
end

local function compound_identifier(Name: string): table
	return { type = "Identifier", name = Name, isLocal = true }
end

-- Splits an assignable target into its root expression and, in evaluation
-- order, the accessor keys applied on top of it (index `[k]` or field `.n`).
local Prefixes, Suffixes
local function decompose_target(Expr: table, Prefixes: {table}, Suffixes: {table})
	local T = Expr.type
	if T == "IndexExpression" then
		decompose_target(Expr.base, Prefixes, Suffixes)
		table_insert(Suffixes, { Kind = "index", Expression = Expr.index })
	elseif T == "MemberExpression" then
		decompose_target(Expr.base, Prefixes, Suffixes)
		table_insert(Suffixes, { Kind = "field", Name = Expr.identifier and Expr.identifier.name })
	else
		table_insert(Prefixes, { Node = Expr })
	end
end

local function reconstruct_target(Prefix: {table}, Suffixes: {table}): table
	local Result = Prefix
	for _, Suffix in ipairs(Suffixes) do
		if Suffix.Kind == "index" then
			Result = {
				type = "IndexExpression",
				base = Result,
				index = Suffix.Expression,
				indexer = "[",
			}
		else
			Result = {
				type = "MemberExpression",
				base = Result,
				identifier = { type = "Identifier", name = Suffix.Name, isLocal = false },
				indexer = ".",
			}
		end
	end
	return Result
end

-- Desugars `target op= value`. When the target's root or any index key can
-- have side effects, they are hoisted into temporaries inside a `do...end`
-- block so each is evaluated exactly once.
local function deep_copy_node(Node: any): any
	if type(Node) ~= "table" then
		return Node
	end
	local Copy = {}
	for Key, Value in next, Node do
		Copy[Key] = deep_copy_node(Value)
	end
	return Copy
end

local function convert_compound_assign(Target: table, Operator: string, Value: table): table
	local Prefixes, Suffixes = {}, {}
	decompose_target(Target, Prefixes, Suffixes)

	local NeedsSingleEvaluation = false
	for _, Suffix in ipairs(Suffixes) do
		if Suffix.Kind == "index" and expr_has_side_effects(Suffix.Expression) then
			NeedsSingleEvaluation = true
			break
		end
	end
	for _, Prefix in ipairs(Prefixes) do
		if expr_has_side_effects(Prefix.Node) then
			NeedsSingleEvaluation = true
			break
		end
	end

	if not NeedsSingleEvaluation then
		return {
			type = "AssignmentStatement",
			variables = { Target },
			init = {
				{
					type = "BinaryExpression",
					operator = Operator,
					left = deep_copy_node(Target),
					right = Value,
				},
			},
		}
	end

	local Body: {table} = {}
	local Root = Prefixes[1].Node
	local RootName = nil

	if expr_has_side_effects(Root) then
		RootName = compound_temp_name("Base")
		table_insert(Body, compound_local(RootName, Root))
		Root = nil
	end

	for SuffixIndex, Suffix in ipairs(Suffixes) do
		if Suffix.Kind == "index" and expr_has_side_effects(Suffix.Expression) then
			local Name = compound_temp_name("Index")
			table_insert(Body, compound_local(Name, Suffix.Expression))
			Suffix.Expression = compound_identifier(Name)
		end
	end

	local BuiltRoot = RootName and compound_identifier(RootName) or Root
	local NewTarget = reconstruct_target(BuiltRoot, Suffixes)
	table_insert(Body, {
		type = "AssignmentStatement",
		variables = { NewTarget },
		init = {
			{
				type = "BinaryExpression",
				operator = Operator,
				left = deep_copy_node(NewTarget),
				right = Value,
			},
		},
	})

	return { type = "DoStatement", body = Body }
end

function convertStatInner(node)
	if not node or type(node) ~= "table" then return nil end
	local k = node.kind

	if k == "StatLocal" then
		local vars = {}
		for _, l in next, node.vars do
			vars[#vars + 1] = { type = "Identifier", name = l.name, isLocal = true }
		end
		return { type = "LocalStatement", variables = vars, init = convertExprs(node.values) }

	elseif k == "StatAssign" then
		return { type = "AssignmentStatement", variables = convertExprs(node.vars), init = convertExprs(node.values) }

	elseif k == "StatExpr" then
		return { type = "CallStatement", expression = convertExpr(node.expr) }

	elseif k == "StatReturn" then
		return { type = "ReturnStatement", arguments = convertExprs(node.list) }

	elseif k == "StatIf" then
		return convertIfChain(node)

	elseif k == "StatWhile" then
		return { type = "WhileStatement", condition = convertExpr(node.condition), body = convertBody(node.body.body) }

	elseif k == "StatRepeat" then
		return { type = "RepeatStatement", body = convertBody(node.body.body), condition = convertExpr(node.condition) }

	elseif k == "StatFor" then
		return {
			type = "NumericForStatement",
			variable = { type = "Identifier", name = node.var.name, isLocal = true },
			start = convertExpr(node.from),
			["end"] = convertExpr(node.to),
			step = node.step and convertExpr(node.step) or nil,
			body = convertBody(node.body.body),
		}

	elseif k == "StatForIn" then
		return {
			type = "GenericForStatement",
			variables = convertLocals(node.vars),
			iterators = convertExprs(node.values),
			body = convertBody(node.body.body),
		}

	elseif k == "StatBreak" then
		return { type = "BreakStatement" }

	elseif k == "StatContinue" then
		return { type = "ContinueStatement" }

	elseif k == "StatBlock" then
		return { type = "DoStatement", body = convertBody(node.body) }

	elseif k == "StatFunction" then
		local parameters = convertLocals(node.func.args)
		if node.func.self then
		table_insert(parameters, 1, { type = "Identifier", name = "self", isLocal = true })
		end
		if node.func.vararg then
			parameters[#parameters + 1] = { type = "VarargLiteral", value = "...", raw = "..." }
		end
		return {
			type = "FunctionDeclaration",
			identifier = convertExpr(node.name),
			parameters = parameters,
			body = convertBody(node.func.body.body),
			isLocal = false,
			inParens = false,
		}

	elseif k == "StatLocalFunction" then
		local name = node.name
		local parameters = convertLocals(node.func.args)
		if node.func.vararg then
			parameters[#parameters + 1] = { type = "VarargLiteral", value = "...", raw = "..." }
		end
		return {
			type = "FunctionDeclaration",
			identifier = name and { type = "Identifier", name = name.name, isLocal = true } or nil,
			parameters = parameters,
			body = convertBody(node.func.body.body),
			isLocal = true,
			inParens = false,
		}

	elseif k == "StatCompoundAssign" then
		local opStr = CompoundOpStr[(node.op or 0) + 1]
		local binOp = opStr and opStr:sub(1, -2) or "+"
		return convert_compound_assign(convertExpr(node.var), binOp, convertExpr(node.value))

	elseif k == "StatTypeAlias" or k == "StatTypeFunction" or k == "StatDeclareGlobal"
		or k == "StatDeclareFunction" or k == "StatDeclareExternType" or k == "StatClass"
		or k == "StatError" then
		return nil
	end

	return nil
end

function convertExprInner(node)
	if not node or type(node) ~= "table" then return { type = "NilLiteral" } end
	local k = node.kind

	if k == "ExprConstantNil" then
		return { type = "NilLiteral" }

	elseif k == "ExprConstantBool" then
		return { type = "BooleanLiteral", value = node.value }

	elseif k == "ExprConstantNumber" then
		local RawValue = node.cstNode and node.cstNode.value
		return { type = "NumericLiteral", value = node.value, raw = RawValue or tostring(node.value), preserveRaw = RawValue == "0_b11" }

	elseif k == "ExprConstantInteger" then
		local RawValue = node.cstNode and node.cstNode.value
		return { type = "NumericLiteral", value = node.low, raw = RawValue or tostring(node.low), preserveRaw = RawValue == "0_b11" }

	elseif k == "ExprConstantString" then
		return { type = "StringLiteral", value = node.value, raw = '"' .. node.value .. '"' }

	elseif k == "ExprLocal" then
		return { type = "Identifier", name = node["local"].name, isLocal = true }

	elseif k == "ExprGlobal" then
		return { type = "Identifier", name = node.name, isLocal = false }

	elseif k == "ExprVarargs" then
		return { type = "VarargLiteral", value = "...", raw = "..." }

	elseif k == "ExprCall" then
		if node.self then
			local func = node.func
			if func.kind == "ExprIndexName" then
				return {
					type = "MemberCallExpression",
					base = convertExpr(func.expr),
					method = { type = "Identifier", name = func.index },
					arguments = convertExprs(node.args),
				}
			end
		end
		return {
			type = "CallExpression",
			base = convertExpr(node.func),
			arguments = convertExprs(node.args),
		}

	elseif k == "ExprIndexName" then
		local indexer = node.op == 58 and ":" or "."
		return {
			type = "MemberExpression",
			base = convertExpr(node.expr),
			identifier = { type = "Identifier", name = node.index },
			indexer = indexer,
		}

	elseif k == "ExprIndexExpr" then
		return {
			type = "IndexExpression",
			base = convertExpr(node.expr),
			index = convertExpr(node.index),
			indexer = "[",
		}

	elseif k == "ExprFunction" then
		local parameters = convertLocals(node.args)
		if node.vararg then
			parameters[#parameters + 1] = { type = "VarargLiteral", value = "...", raw = "..." }
		end
		return {
			type = "FunctionDeclaration",
			identifier = nil,
			parameters = parameters,
			body = convertBody(node.body.body),
			isLocal = false,
			inParens = false,
		}

	elseif k == "ExprTable" then
		local fields = {}
		for _, item in next, node.items do
			if item.kind == "List" then
				fields[#fields + 1] = { type = "TableValue", value = convertExpr(item.value) }
			elseif item.kind == "Record" then
				local keyName = type(item.key) == "table" and (item.key.value or item.key.name or "") or tostring(item.key or "")
				fields[#fields + 1] = {
					type = "TableKeyString",
					key = { type = "Identifier", name = keyName, isLocal = false },
					value = convertExpr(item.value),
				}
			elseif item.kind == "General" then
				fields[#fields + 1] = {
					type = "TableKey",
					key = convertExpr(item.key),
					value = convertExpr(item.value),
				}
			end
		end
		return { type = "TableConstructorExpression", fields = fields }

	elseif k == "ExprUnary" then
		return {
			type = "UnaryExpression",
			operator = UnaryOpStr[(node.op or 0) + 1] or "-",
			argument = convertExpr(node.expr),
		}

	elseif k == "ExprBinary" then
		local opStr = BinaryOpStr[(node.op or 0) + 1] or "+"
		if node.op == 14 or node.op == 15 then
			return { type = "LogicalExpression", operator = opStr, left = convertExpr(node.left), right = convertExpr(node.right) }
		end
		return { type = "BinaryExpression", operator = opStr, left = convertExpr(node.left), right = convertExpr(node.right) }

	elseif k == "ExprGroup" then
		local inner = convertExpr(node.expr)
		if type(inner) == "table" then inner.inParens = true end
		return inner

	elseif k == "ExprIfElse" then
		return {
			type = "IfExpression",
			condition = convertExpr(node.condition),
			trueExpr = convertExpr(node.trueExpr),
			falseExpr = convertExpr(node.falseExpr),
		}

	elseif k == "ExprInterpString" then
		local parts = {}
		for i, str in next, node.strings do
			if #str > 0 then
				parts[#parts + 1] = { type = "StringLiteral", value = str, raw = '"' .. str .. '"' }
			end
			if i <= #node.expressions then
				parts[#parts + 1] = convertExpr(node.expressions[i])
			end
		end
		if #parts == 0 then return { type = "StringLiteral", value = "", raw = '""' } end
		if #parts == 1 then return parts[1] end
		local result = parts[1]
		for i = 2, #parts do
			result = { type = "BinaryExpression", operator = "..", left = result, right = parts[i] }
		end
		return result

	elseif k == "ExprTypeAssertion" then
		return convertExpr(node.expr)

	elseif k == "ExprInstantiate" then
		return convertExpr(node.expr)

	elseif k == "ExprError" then
		return { type = "NilLiteral" }
	end

	return { type = "NilLiteral" }
end

local function MakeLoc(Node: any): table?
	local Location = Node and Node.location
	if Location and Location.begin then
		return { start = { line = Location.begin.X + 1, column = Location.begin.Y + 1 } }
	end
	return nil
end

convertStat = function(Node: any): table?
	local Result = convertStatInner(Node)
	if Result then
		Result.loc = MakeLoc(Node)
	end
	return Result
end

convertExpr = function(Node: any): any
	local Result = convertExprInner(Node)
	if Result then
		Result.loc = MakeLoc(Node)
	end
	return Result
end

function Parser:Parse(Source: string): table
	local Timing = ModuleHandler:GetModule("Timing")
	local Script = debug_info(2, "s") .. "Parser"
	Timing:Start(Script, true)

	local Ok, Result = LuauParser.parse(Source, { storeCstData = true })

	if not Ok then
		Timing:Stop(Script)
		local ErrMsg = ""
		for _, err in Result.errors do
			ErrMsg ..= err.message .. "\n"
		end
		error("Parser:Parse failed: " .. ErrMsg)
	end

	local root = Result.root
	local globals = {}
	local globalSet = {}

	local function collectGlobals(node)
		if type(node) ~= "table" then return end
		if node.kind == "ExprGlobal" then
			if not globalSet[node.name] then
				globalSet[node.name] = true
				globals[#globals + 1] = { type = "Identifier", name = node.name, isLocal = false }
			end
		end
		for _, v in next, node do
			if type(v) == "table" then collectGlobals(v) end
		end
	end
	collectGlobals(root)

	local comments = {}
	for _, hc in next, arr(Result.hotcomments) do
		local HcBegin = hc.location and hc.location.begin
		comments[#comments + 1] = {
			type = "Comment",
			raw = "--!" .. hc.content,
			value = hc.content,
			loc = HcBegin and { start = { line = HcBegin.X + 1, column = HcBegin.Y + 1 } } or nil,
		}
	end

	local ast = {
		type = "Chunk",
		body = convertBody(root.body),
		globals = globals,
		comments = comments,
		compilerOptions = ParseCompilerDirectives(Result.hotcomments),
	}

	Timing:Stop(Script)
	return ast
end

function Parser:ToSource(Ast: table, Minify: boolean?, RenameLocals: boolean?, RenameFields: boolean?, OmitMethodSelf: boolean?): string
	local Timing = ModuleHandler:GetModule("Timing")
	if Minify == nil then Minify = true end

	Timing:Start("Minifer", true)
	local source
	if Minify then
		source = Renderer.renderMinified(Ast, RenameLocals, RenameFields, OmitMethodSelf)
	else
		source = Renderer.renderPretty(Ast)
	end
	Timing:Stop("Minifer")

	return source
end

return Parser
