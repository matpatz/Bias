local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local ProxifyLocals = StepHandler:AddStep("ProxifyLocals")
local table_insert = table.insert
local table_remove = table.remove

local function is_node(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function make_identifier(Name: string, IsLocal: boolean): table
	return { type = "Identifier", name = Name, isLocal = IsLocal ~= false }
end

local function make_member_dot(Base: table, MemberName: string): table
	return {
		type = "MemberExpression",
		indexer = ".",
		identifier = make_identifier(MemberName, false),
		base = Base,
	}
end

local function make_map_value(Key: table, Value: table): table
	return { type = "MapValue", key = Key, value = Value }
end

local function wrap_in_proxy(Expr: table): table
	return {
		type = "TableConstructorExpression",
		fields = {
			make_map_value(make_identifier("v", false), Expr),
		},
	}
end

local ScopeStack, ProxifyStack = {}, {}

local function push_scope()
	table_insert(ScopeStack, {})
	table_insert(ProxifyStack, {})
end

local function pop_scope()
	table_remove(ScopeStack)
	table_remove(ProxifyStack)
end

local function declare_local(Name: string, ShouldProxy: boolean)
	ScopeStack[#ScopeStack][Name] = true
	ProxifyStack[#ProxifyStack][Name] = ShouldProxy
end

local function is_proxified_local(Name: string): boolean
	for Index = #ProxifyStack, 1, -1 do
		if ProxifyStack[Index][Name] ~= nil then
			return ProxifyStack[Index][Name]
		end
	end
	return false
end

local function replace_with_dot_v(Node: table, Name: string)
	for Key in next, Node do Node[Key] = nil end
	Node.type = "MemberExpression"
	Node.indexer = "."
	Node.identifier = make_identifier("v", false)
	Node.base = make_identifier(Name, true)
end

local WalkProxify

local function walk_lhs_base(Node: table)
	if Node.type == "Identifier" and Node.isLocal and is_proxified_local(Node.name) then
		replace_with_dot_v(Node, Node.name)
	elseif Node.type == "IndexExpression" or Node.type == "MemberExpression" then
		walk_lhs_base(Node.base)
		if Node.type == "IndexExpression" and Node.index then
			WalkProxify(Node.index)
		end
	end
end

-- VM runtime function names that should not be proxified (their internal
-- locals are already tightly coupled to the generated VM dispatch).
local VmRuntimeFunctions = {
	Decode85 = true, DecodeStrings = true, XorDecode = true, MojibakeDecode = true,
	Call = true, Pack = true, Run = true,
}

local function should_skip_body(Name: string?): boolean
	return Name ~= nil and VmRuntimeFunctions[Name] == true
end

WalkProxify = function(Node: table)
	if type(Node) ~= "table" then
		return
	end

	if Node.__vmRuntime then
		return
	end

	if Node.type == "FunctionDeclaration" or Node.type == "FunctionExpression" then
		push_scope()
		for _, Param in next, Node.parameters or {} do
			if Param.type == "Identifier" then
				declare_local(Param.name, false)
			end
		end
		if not should_skip_body(Node.identifier and Node.identifier.name) then
			for _, Statement in next, Node.body or {} do
				WalkProxify(Statement)
			end
		end
		pop_scope()
		return
	end

	if Node.type == "LocalStatement" then
		local IsMultiReturn = #Node.variables > #Node.init
		if not IsMultiReturn then
			for Index, Variable in next, Node.variables do
				if Variable.type == "Identifier" and Node.init[Index] then
					local InitType = Node.init[Index].type
					local SkipProxy = InitType == "FunctionDeclaration" or InitType == "FunctionExpression"
					if not SkipProxy then
						Node.init[Index] = wrap_in_proxy(Node.init[Index])
					end
				end
			end
		end
		for _, Init in next, Node.init do
			WalkProxify(Init)
		end
		for Index, Variable in next, Node.variables do
			if Variable.type == "Identifier" then
				local InitExpr = Node.init[Index]
				local HasInit = InitExpr ~= nil
				local IsFunction = HasInit and (InitExpr.type == "FunctionDeclaration" or InitExpr.type == "FunctionExpression")
				declare_local(Variable.name, HasInit and not IsFunction and not IsMultiReturn)
			end
		end
		return
	end

	if Node.type == "NumericForStatement" or Node.type == "ForNumericStatement" then
		WalkProxify(Node.start)
		WalkProxify(Node["end"])
		if Node.step then
			WalkProxify(Node.step)
		end
		push_scope()
		if Node.variable and Node.variable.type == "Identifier" then
			declare_local(Node.variable.name, false)
		end
		for _, Statement in next, Node.body or {} do
			WalkProxify(Statement)
		end
		pop_scope()
		return
	end

	if Node.type == "GenericForStatement" or Node.type == "ForGenericStatement" then
		for _, Expr in next, Node.iterators or {} do
			WalkProxify(Expr)
		end
		push_scope()
		for _, Variable in next, Node.variables or {} do
			if Variable.type == "Identifier" then
				declare_local(Variable.name, false)
			end
		end
		for _, Statement in next, Node.body or {} do
			WalkProxify(Statement)
		end
		pop_scope()
		return
	end

	if Node.type == "DoStatement" then
		push_scope()
		for _, Statement in next, Node.body or {} do
			WalkProxify(Statement)
		end
		pop_scope()
		return
	end

	if Node.type == "RepeatStatement" then
		push_scope()
		for _, Statement in next, Node.body or {} do
			WalkProxify(Statement)
		end
		WalkProxify(Node.condition)
		pop_scope()
		return
	end

	if Node.type == "WhileStatement" then
		WalkProxify(Node.condition)
		push_scope()
		for _, Statement in next, Node.body or {} do
			WalkProxify(Statement)
		end
		pop_scope()
		return
	end

	if Node.type == "IfStatement" then
		for _, Clause in next, Node.clauses or {} do
			if Clause.condition then
				WalkProxify(Clause.condition)
			end
			push_scope()
			for _, Statement in next, Clause.body or {} do
				WalkProxify(Statement)
			end
			pop_scope()
		end
		return
	end

	if Node.type == "Identifier" and Node.isLocal and is_proxified_local(Node.name) then
		replace_with_dot_v(Node, Node.name)
		return
	end

	if Node.type == "AssignmentStatement" then
		for Index, Variable in next, Node.variables do
			if Variable.type == "Identifier" and Variable.isLocal and is_proxified_local(Variable.name) then
				replace_with_dot_v(Variable, Variable.name)
			elseif Variable.type == "IndexExpression" or Variable.type == "MemberExpression" then
				walk_lhs_base(Variable)
			else
				WalkProxify(Variable)
			end
		end
		for _, Init in next, Node.init do
			WalkProxify(Init)
		end
		return
	end

	for Index = 1, #Node do
		local Child = Node[Index]
		if is_node(Child) then
			WalkProxify(Child)
		elseif type(Child) == "table" then
			WalkProxify(Child)
		end
	end
	for Field, Value in next, Node do
		if type(Field) == "string" then
			if (Node.type == "MapValue" or Node.type == "TableKeyString") and Field == "key" then
				continue
			end
			if Node.type == "MemberExpression" and Field == "identifier" then
				continue
			end
			if is_node(Value) then
				WalkProxify(Value)
			elseif type(Value) == "table" then
				WalkProxify(Value)
			end
		end
	end
end

function ProxifyLocals:apply(ast: table, pipeline: table): table
	-- After Vmify the entire AST body is VM runtime code (the VM compiler
	-- already obfuscates its own locals).  Wrapping them again in {v=…}
	-- only adds bloat.
	if pipeline and pipeline.__vmRuntimeApplied then
		return ast
	end
	if pipeline.__performanceNative then
		return ast
	end
	push_scope()
	WalkProxify(ast)
	pop_scope()
	return ast
end

return ProxifyLocals
