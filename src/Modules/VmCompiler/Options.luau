local CompilerOptions = {}

local DefaultOptions = {
	OptimizationLevel = 2,
	Profile = "Bastion",
	Strict = true,
	DebugLevel = 0,
	TypeInfoLevel = 0,
	FoldConstants = true,
	FuseInstructions = true,
	MaxRegisters = 16384,
	MaxInstructions = 1000000,
}

local SupportedNodeTypes = {
	Chunk = true,
	Identifier = true,
	NumericLiteral = true,
	StringLiteral = true,
	NilLiteral = true,
	BooleanLiteral = true,
	VarargLiteral = true,
	BinaryExpression = true,
	LogicalExpression = true,
	IfExpression = true,
	UnaryExpression = true,
	MemberExpression = true,
	IndexExpression = true,
	CallExpression = true,
	MemberCallExpression = true,
	StringCallExpression = true,
	TableCallExpression = true,
	TableConstructorExpression = true,
	TableValue = true,
	TableKeyString = true,
	TableKey = true,
	FunctionDeclaration = true,
	LocalStatement = true,
	AssignmentStatement = true,
	CallStatement = true,
	ReturnStatement = true,
	IfStatement = true,
	WhileStatement = true,
	RepeatStatement = true,
	NumericForStatement = true,
	ForNumericStatement = true,
	GenericForStatement = true,
	ForGenericStatement = true,
	DoStatement = true,
	BreakStatement = true,
	ContinueStatement = true,
	Comment = true,
	IfClause = true,
	ElseifClause = true,
	ElseClause = true,
}

local function CopyDefaults(): table
	local Result = {}
	for Name, Value in next, DefaultOptions do
		Result[Name] = Value
	end
	return Result
end

function CompilerOptions.Normalize(UserOptions: table?): table
	local Result = CopyDefaults()
	if UserOptions then
		for Name, Value in next, UserOptions do
			if Result[Name] ~= nil then
				Result[Name] = Value
			end
		end
		if UserOptions.Optimize ~= nil and UserOptions.OptimizationLevel == nil then
			Result.OptimizationLevel = UserOptions.Optimize
		end
	end

	Result.OptimizationLevel = math.clamp(tonumber(Result.OptimizationLevel) or 0, 0, 2)
	Result.DebugLevel = math.max(0, math.floor(tonumber(Result.DebugLevel) or 0))
	Result.TypeInfoLevel = math.max(0, math.floor(tonumber(Result.TypeInfoLevel) or 0))
	Result.MaxRegisters = math.max(1, math.floor(tonumber(Result.MaxRegisters) or 16384))
	Result.MaxInstructions = math.max(1, math.floor(tonumber(Result.MaxInstructions) or 1000000))
	Result.Strict = Result.Strict == true
	if type(Result.Profile) ~= "string" then
		Result.Profile = DefaultOptions.Profile
	end
	Result.FoldConstants = Result.FoldConstants ~= false and Result.OptimizationLevel >= 2
	Result.FuseInstructions = Result.FuseInstructions ~= false and Result.OptimizationLevel >= 1
	return Result
end

local function ValidateNode(Node: any, Path: string, Seen: table)
	if type(Node) ~= "table" then
		return
	end
	if Seen[Node] then
		return
	end
	Seen[Node] = true

	if Node.type then
		if not SupportedNodeTypes[Node.type] then
			error("VmCompiler: unsupported AST node at " .. Path .. ": " .. tostring(Node.type))
		end
		Path ..= "." .. Node.type
	end
	for Name, Value in next, Node do
		if type(Value) == "table" then
			ValidateNode(Value, Path .. "." .. tostring(Name), Seen)
		end
	end
end

function CompilerOptions.ValidateAst(Ast: table, Options: table)
	if Options.Strict ~= true then
		return
	end
	ValidateNode(Ast, "Chunk", {})
end

function CompilerOptions.GetDefaults(): table
	return CopyDefaults()
end

return CompilerOptions
