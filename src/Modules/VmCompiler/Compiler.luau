local ModuleHandler = require("../ModuleHandler")
local Scope, Proto, Opcodes = ModuleHandler:GetModule("Scope"), ModuleHandler:GetModule("Proto"), ModuleHandler:GetModule("Opcodes")
local CompilerOptions = require("./Options")

local Compiler = ModuleHandler:AddModule("Compiler")
Compiler.__index = Compiler
local math_floor, math_max, math_random = math.floor, math.max, math.random
local table_create, table_insert, table_remove = table.create, table.insert, table.remove

function Compiler.New(): Compiler
	return setmetatable({
		Protos = {},
		NextProto = 0,
		CodeBlobs = {},
		MacroMetadata = {},
		CompileOptions = CompilerOptions.Normalize(nil),
	}, Compiler)
end

local function FoldExpression(Node: table): table
	local NodeType = Node.type
	if NodeType == "UnaryExpression" then
		local Argument = Node.argument
		if Argument and Argument.type == "NumericLiteral" then
			local Number = tonumber(Argument.value or Argument.raw)
			if Number and Node.operator == "-" then
				return { type = "NumericLiteral", value = -Number, raw = tostring(-Number) }
			end
		elseif Argument and Argument.type == "BooleanLiteral" and Node.operator == "not" then
			return { type = "BooleanLiteral", value = not Argument.value }
		elseif Argument and Argument.type == "NilLiteral" and Node.operator == "not" then
			return { type = "BooleanLiteral", value = true }
		end
	elseif NodeType == "BinaryExpression" then
		local Left, Right = Node.left, Node.right
		local LeftNumber = Left and Left.type == "NumericLiteral" and tonumber(Left.value or Left.raw)
		local RightNumber = Right and Right.type == "NumericLiteral" and tonumber(Right.value or Right.raw)
		if LeftNumber and RightNumber then
			local Operator = Node.operator
			local Value
			if Operator == "+" then Value = LeftNumber + RightNumber
			elseif Operator == "-" then Value = LeftNumber - RightNumber
			elseif Operator == "*" then Value = LeftNumber * RightNumber
			elseif Operator == "/" and RightNumber ~= 0 then Value = LeftNumber / RightNumber
			elseif Operator == "//" and RightNumber ~= 0 then Value = math.floor(LeftNumber / RightNumber)
			elseif Operator == "%" and RightNumber ~= 0 then Value = LeftNumber % RightNumber
			elseif Operator == "^" then Value = LeftNumber ^ RightNumber
			end
			if Value ~= nil then
				return { type = "NumericLiteral", value = Value, raw = tostring(Value) }
			end
		elseif Left and Right and Left.type == "StringLiteral" and Right.type == "StringLiteral" and Node.operator == ".." then
			local Value = Left.value .. Right.value
			return { type = "StringLiteral", value = Value, raw = string.format("%q", Value) }
		end
	end
	return Node
end

function Compiler:GetMacroMeta(FunctionNode: table): table
	return self.MacroMetadata[FunctionNode] or {}
end

function Compiler:NewProtocol(ParentScope: table?): table
	local ProtocolNode = Proto.New(self.NextProto)
	ProtocolNode.Scope = Scope.New(nil, ProtocolNode)
	ProtocolNode.Scope.Upvalues = {}
	ProtocolNode.Scope.UpvalueList = {}
	if ParentScope then
		-- the parent scope of a sub-proto's top scope is the enclosing function's top scope,
		-- enabling upvalue resolution across the boundary.
		ProtocolNode.Scope.Parent = ParentScope.Scope
		table_insert(ParentScope.Subprotos, ProtocolNode)
		ProtocolNode.Parent = ParentScope
	end
	self.Protos[self.NextProto] = ProtocolNode
	self.NextProto = self.NextProto + 1
	return ProtocolNode
end

-- Expression compilation
local MathLib, TableLib, StringLib = math, table, string

local function IsMultiExpression(Amount: table): boolean
	return Amount.type == "CallExpression"
		or Amount.type == "MemberCallExpression"
		or Amount.type == "StringCallExpression"
		or Amount.type == "VarargLiteral"
end

local function NormalizeCall(Amount: table): table
	if Amount.type == "MemberCallExpression" then
		return {
			type = "CallExpression",
			base = { type = "MemberExpression", base = Amount.base, identifier = Amount.method, indexer = ":" },
			arguments = Amount.arguments,
		}
	elseif Amount.type == "StringCallExpression" then
		return {
			type = "CallExpression", base = Amount.base,
			arguments = { { type = "StringLiteral", value = Amount.argument.value, raw = Amount.argument.raw } },
		}
	end
	return Amount
end

local function PatchLoopBreaks(Protocol: table, ...: number): number
	local End = Protocol:GetInstructionCount()
	for _, JumpIdx in next, {...} do
		Protocol:PatchJump(JumpIdx, End)
	end
	for _, br in next, Protocol.Breaks[#Protocol.Breaks] do
		Protocol:PatchJump(br, End)
	end
	table_remove(Protocol.Breaks)
	return End
end

local function PatchLoopContinues(Protocol: table)
	local Continues = Protocol.Continues[#Protocol.Continues]
	if Continues then
		local Target = Protocol:GetInstructionCount()
		for _, JumpIdx in next, Continues do
			Protocol:PatchJump(JumpIdx, Target)
		end
	end
	table_remove(Protocol.Continues)
end

-- Resolve an identifier to a local slot, an upvalue (registering + upref recursively), or a global.
-- Returns ("local"|"upval"|"global", index)
function Compiler:Resolve(Protocol: table, ScopeData: table, Name: string): (string, number?)
	local SlotIndex, Owner = ScopeData:GetLocal(Name)
	if not SlotIndex then
		return "global", nil
	end
	if Owner.Func == Protocol then
		return "local", SlotIndex
	end
	-- belongs to an enclosing function -> upvalue
	local UpvalueIndex = ScopeData:RegisterUpvalue(Name)
	if not Protocol.UpvalueReferences[UpvalueIndex] then
		if Owner.Func == Protocol.Parent then
			-- captured directly from the enclosing function's frame register
			Protocol.UpvalueReferences[UpvalueIndex] = { 0, SlotIndex }
		else
			-- lives in an ancestor: parent must also capture it recursively
			local DiscardedIndex, ParentIndex = self:Resolve(Protocol.Parent, Protocol.Parent.Scope, Name)
			Protocol.UpvalueReferences[UpvalueIndex] = { 1, ParentIndex or 0 }
		end
	end
	return "upval", UpvalueIndex
end

function Compiler:CompileExpression(Protocol: table, ScopeData: table, ExpressionNode: table, Destination: number?): number
	Destination = Destination or ScopeData:Allocate(1)
	if self.CompileOptions.FoldConstants then
		ExpressionNode = FoldExpression(ExpressionNode)
	end
	local NodeType = ExpressionNode.type

	if NodeType == "NumericLiteral" then
		Protocol:Emit(Opcodes.LOADNUM, Destination, Protocol:AddNumber(tonumber(ExpressionNode.value or ExpressionNode.raw)))
		return Destination
	elseif NodeType == "StringLiteral" then
		Protocol:Emit(Opcodes.LOADSTR, Destination, Protocol:AddString(ExpressionNode.value))
		return Destination
	elseif NodeType == "NilLiteral" then
		Protocol:Emit(Opcodes.LOADNIL, Destination)
		return Destination
	elseif NodeType == "BooleanLiteral" then
		Protocol:Emit(Opcodes.LOADBOOL, Destination, ExpressionNode.value and 1 or 0)
		return Destination
	elseif NodeType == "VarargLiteral" then
		Protocol:Emit(Opcodes.VARARG, Destination, 0, -1)
		return Destination
	elseif NodeType == "Identifier" then
		local Kind, ElementIndex = self:Resolve(Protocol, ScopeData, ExpressionNode.name)
		if Kind == "local" then
			if ElementIndex ~= Destination then
				Protocol:Emit(Opcodes.MOVE, Destination, ElementIndex)
			end
		elseif Kind == "upval" then
			Protocol:Emit(Opcodes.GETUPVAL, Destination, ElementIndex)
		else
			Protocol:Emit(Opcodes.GETGLOBAL, Destination, Protocol:AddString(ExpressionNode.name))
		end
		return Destination
	elseif NodeType == "BinaryExpression" then
		return self:CompileBinary(Protocol, ScopeData, ExpressionNode, Destination)
	elseif NodeType == "LogicalExpression" then
		return self:CompileLogical(Protocol, ScopeData, ExpressionNode, Destination)
	elseif NodeType == "IfExpression" then
		local ConditionRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.condition, ScopeData:Allocate(1))
		local JumpFalse = Protocol:Emit(Opcodes.CJFALSE, ConditionRegister, 0, 0)
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.trueExpr, Destination)
		local JumpEnd = Protocol:Emit(Opcodes.JUMP, 0, 0, 0)
		Protocol:PatchJump(JumpFalse, Protocol:GetInstructionCount())
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.falseExpr, Destination)
		Protocol:PatchJump(JumpEnd, Protocol:GetInstructionCount())
		return Destination
	elseif NodeType == "UnaryExpression" then
		return self:CompileUnary(Protocol, ScopeData, ExpressionNode, Destination)
	elseif NodeType == "MemberExpression" then
		local BaseRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.base, ScopeData:Allocate(1))
		if ExpressionNode.indexer == "." then
			Protocol:Emit(Opcodes.GETFIELD, Destination, BaseRegister, Protocol:AddString(ExpressionNode.identifier.name))
		else
			local IndexRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.identifier, ScopeData:Allocate(1))
			Protocol:Emit(Opcodes.GETTABLE, Destination, BaseRegister, IndexRegister)
		end
		return Destination
	elseif NodeType == "IndexExpression" then
		local BaseRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.base, ScopeData:Allocate(1))
		local IndexRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.index, ScopeData:Allocate(1))
		Protocol:Emit(Opcodes.GETTABLE, Destination, BaseRegister, IndexRegister)
		return Destination
	elseif NodeType == "CallExpression" or NodeType == "StringCallExpression" or NodeType == "TableCallExpression" or NodeType == "MemberCallExpression" then
		return self:CompileCall(Protocol, ScopeData, NormalizeCall(ExpressionNode), Destination, 1)
	elseif NodeType == "TableConstructorExpression" then
		return self:CompileTable(Protocol, ScopeData, ExpressionNode, Destination)
	elseif NodeType == "FunctionDeclaration" then
		-- function literal at expression position (e.g. table field is local fn = function() end)
		local SubProtocol = self:NewProtocol(Protocol)
		self:CompileFunctionBody(SubProtocol, ExpressionNode)
		Protocol:Emit(Opcodes.CLOSURE, Destination, SubProtocol.Index)
		return Destination
	else
		error("VmCompiler: unsupported expression: " .. tostring(NodeType))
	end
end

function Compiler:CompileLogical(Protocol: table, ScopeData: table, ExpressionNode: table, Destination: number): number
	local OpcodeIndex = ExpressionNode.operator
	if OpcodeIndex == "and" then
		local LeftReg = self:CompileExpression(Protocol, ScopeData, ExpressionNode.left, Destination)
		local JumpIdx = Protocol:Emit(Opcodes.CJFALSE, LeftReg, 0, 0)
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.right, LeftReg)
		Protocol:PatchJump(JumpIdx, Protocol:GetInstructionCount())
		return Destination
	elseif OpcodeIndex == "or" then
		local LeftReg = self:CompileExpression(Protocol, ScopeData, ExpressionNode.left, Destination)
		local JumpIdx = Protocol:Emit(Opcodes.CJTRUE, LeftReg, 0, 0)
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.right, LeftReg)
		Protocol:PatchJump(JumpIdx, Protocol:GetInstructionCount())
		return Destination
	end
	error("VmCompiler: unsupported logical op: " .. tostring(OpcodeIndex))
end

function Compiler:CompileBinary(Protocol: table, ScopeData: table, ExpressionNode: table, Destination: number): number
	local OpcodeIndex = ExpressionNode.operator
	local OperatorMap = {
		["+"]=Opcodes.ADD, ["-"]=Opcodes.SUB, ["*"]=Opcodes.MUL, ["/"]=Opcodes.DIV, ["//"]=Opcodes.IDIV,
		["%"]=Opcodes.MOD, ["^"]=Opcodes.POW, [".."]=Opcodes.CONCAT,
		["=="]=Opcodes.EQ, ["~="]=Opcodes.NE, ["<"]=Opcodes.LT, ["<="]=Opcodes.LE,
		[">"]=Opcodes.LT, [">="]=Opcodes.LE,
	}
	local MicroOpMap = {
		["+"]="IMPL_ADD", ["-"]="IMPL_SUB", ["*"]="IMPL_MUL", ["/"]="IMPL_DIV",
		["%"]="IMPL_MOD", ["^"]="IMPL_POW", [".."]="IMPL_CONCAT",
		["=="]="IMPL_EQ", ["~="]="IMPL_NE", ["<"]="IMPL_LT", ["<="]="IMPL_LE",
		[">"]="IMPL_LT", [">="]="IMPL_LE",
	}
	local OpcodeMapped = OperatorMap[OpcodeIndex]
	if not OpcodeMapped then
		error("VmCompiler: unsupported binary op: " .. OpcodeIndex)
	end
	local Swapped = (OpcodeIndex == ">" or OpcodeIndex == ">=")
	local LeftRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.left, ScopeData:Allocate(1))
	local RightRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.right, ScopeData:Allocate(1))
	local MosBinOpMap = {
		["+"]="MOS_ADD", ["-"]="MOS_SUB", ["*"]="MOS_MUL", ["/"]="MOS_DIV",
		["%"]="MOS_MOD", ["^"]="MOS_POW", [".."]="MOS_CAT",
		["=="]="MOS_EQ", ["~="]="MOS_NE", ["<"]="MOS_LT", ["<="]="MOS_LE",
		[">"]="MOS_LT", [">="]="MOS_LE",
	}
	local MicroOpName = MicroOpMap[OpcodeIndex]
	local MosOpName = MosBinOpMap[OpcodeIndex]
	local MosEnabled = self.VmSecurity and self.VmSecurity.MicroOpcodeStream and not self.CompileOptions.PerformanceMode
	local Roll = math_random(1, 3)
	if MicroOpName and not self.CompileOptions.PerformanceMode and Roll == 1 then
		local FirstOperand = Swapped and RightRegister or LeftRegister
		local SecondOperand = Swapped and LeftRegister or RightRegister
		Protocol:Emit(Opcodes.LOAD_TMP, 0, FirstOperand)
		Protocol:Emit(Opcodes[MicroOpName], 0, 0, SecondOperand)
		Protocol:Emit(Opcodes.STORE_TMP, Destination)
	elseif MosEnabled and MosOpName and Roll == 2 then
		local FirstOperand = Swapped and RightRegister or LeftRegister
		local SecondOperand = Swapped and LeftRegister or RightRegister
		Protocol:Emit(Opcodes.MOS_LOAD, FirstOperand)
		Protocol:Emit(Opcodes.MOS_LOAD, SecondOperand)
		Protocol:Emit(Opcodes[MosOpName])
		Protocol:Emit(Opcodes.MOS_STORE, Destination)
	else
		if Swapped then
			Protocol:Emit(OpcodeMapped, Destination, RightRegister, LeftRegister)
		else
			Protocol:Emit(OpcodeMapped, Destination, LeftRegister, RightRegister)
		end
	end
	return Destination
end

function Compiler:CompileUnary(Protocol: table, ScopeData: table, ExpressionNode: table, Destination: number): number
	local ArgumentRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.argument, ScopeData:Allocate(1))
	local OpcodeIndex = ExpressionNode.operator
	local UnaryMicroOpMap = {
		["-"]="IMPL_UNM", ["not"]="IMPL_NOT", ["~"]="IMPL_BNOT", ["#"]="IMPL_LEN",
	}
	local UnarySingleOpMap = {
		["-"]=Opcodes.UNM, ["not"]=Opcodes.NOT, ["~"]=Opcodes.BNOT, ["#"]=Opcodes.LEN,
	}
	local MosUnaryOpMap = {
		["-"]="MOS_UNM", ["not"]="MOS_NOT", ["~"]="MOS_BNOT", ["#"]="MOS_LEN",
	}
	local MicroOpName = UnaryMicroOpMap[OpcodeIndex]
	local MosOpName = MosUnaryOpMap[OpcodeIndex]
	local MosEnabled = self.VmSecurity and self.VmSecurity.MicroOpcodeStream and not self.CompileOptions.PerformanceMode
	local Roll = math_random(1, 3)
	if MicroOpName and not self.CompileOptions.PerformanceMode and Roll == 1 then
		Protocol:Emit(Opcodes.LOAD_TMP, 0, ArgumentRegister)
		Protocol:Emit(Opcodes[MicroOpName], 0)
		Protocol:Emit(Opcodes.STORE_TMP, Destination)
	elseif MosEnabled and MosOpName and Roll == 2 then
		Protocol:Emit(Opcodes.MOS_LOAD, ArgumentRegister)
		Protocol:Emit(Opcodes[MosOpName])
		Protocol:Emit(Opcodes.MOS_STORE, Destination)
	elseif UnarySingleOpMap[OpcodeIndex] then
		Protocol:Emit(UnarySingleOpMap[OpcodeIndex], Destination, ArgumentRegister)
	else error("VmCompiler: unsupported unary op: " .. OpcodeIndex) end
	return Destination
end

function Compiler:CompileTable(Protocol: table, ScopeData: table, ExpressionNode: table, Destination: number): number
	Protocol:Emit(Opcodes.NEWTABLE, Destination)
	-- Ensure working registers are allocated above Destination (Destination may
	-- equal NextSlot when the table is a call argument allocated via Allocate)
	if ScopeData.NextSlot <= Destination then
		ScopeData.NextSlot = Destination + 1
	end
	local ArrayKey = ScopeData:Allocate(1)
	Protocol:Emit(Opcodes.LOADNUM, ArrayKey, Protocol:AddNumber(1))
	local OneRegister = ScopeData:Allocate(1)
	Protocol:Emit(Opcodes.LOADNUM, OneRegister, Protocol:AddNumber(1))
	for _, FieldNode in next, ExpressionNode.fields do
		if FieldNode.type == "TableValue" then
			local Value = FieldNode.value
			if IsMultiExpression(Value) then
				-- expand all results (varargs / calls) into consecutive array keys
				local ValueBase = ScopeData:Allocate(1)
				self:CompileMulti(Protocol, ScopeData, NormalizeCall(Value), ValueBase, -1)
				Protocol:Emit(Opcodes.LISTFILL, Destination, ValueBase, ArrayKey)
			else
				local ValueRegister = self:CompileExpression(Protocol, ScopeData, Value, ScopeData:Allocate(1))
				Protocol:Emit(Opcodes.SETTABLE, Destination, ValueRegister, ArrayKey)
				Protocol:Emit(Opcodes.ADD, ArrayKey, ArrayKey, OneRegister)
			end
		elseif FieldNode.type == "TableKeyString" then
			local ValueRegister = self:CompileExpression(Protocol, ScopeData, FieldNode.value, ScopeData:Allocate(1))
			Protocol:Emit(Opcodes.SETFIELD, Destination, ValueRegister, Protocol:AddString(FieldNode.key.name))
		elseif FieldNode.type == "TableKey" then
			local KeyRegister = self:CompileExpression(Protocol, ScopeData, FieldNode.key, ScopeData:Allocate(1))
			local ValueRegister = self:CompileExpression(Protocol, ScopeData, FieldNode.value, ScopeData:Allocate(1))
			Protocol:Emit(Opcodes.SETTABLE, Destination, ValueRegister, KeyRegister)
		end
	end
	return Destination
end

-- nresults: 0 discard, N>0 exact N, -1 multi-fill
function Compiler:CompileCall(Protocol: table, ScopeData: table, ExpressionNode: table, Destination: number?, ResultCount: number): number
	Destination = Destination or ScopeData:Allocate(1)
	local BaseVal = Destination
	local IsSelf = (ExpressionNode.base.type == "MemberExpression" and ExpressionNode.base.indexer == ":")
	local Arguments = ExpressionNode.arguments or {}
	local ArgumentCount = #Arguments + (IsSelf and 1 or 0)
	-- reserve arg region (base+1 .. base+nargs) so nested temps cannot overwrite it.
	-- Ensure the reserved range starts after the function register (BaseVal may equal
	-- NextSlot when called from CallStatement, which would overlap).
	if ScopeData.NextSlot < BaseVal + 1 then
		ScopeData.NextSlot = BaseVal + 1
	end
	ScopeData:Allocate(ArgumentCount)

	if IsSelf then
		-- obj at base+1; SELF op sets R[base+1]=R[obj], R[base]=R[obj][method]
		local ObjectRegister = BaseVal + 1
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.base.base, ObjectRegister)
		Protocol:Emit(Opcodes.SELF, BaseVal, ObjectRegister, Protocol:AddString(ExpressionNode.base.identifier.name))
	else
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.base, BaseVal)
	end

	-- args begin after the obj slot when self-call
	local ArgumentRoot = BaseVal + 1 + (IsSelf and 1 or 0)
	for Index, OperandA in next, Arguments do
		local SlotIndex = ArgumentRoot + (Index - 1)
		if Index == #Arguments and IsMultiExpression(OperandA) then
			self:CompileMulti(Protocol, ScopeData, NormalizeCall(OperandA), SlotIndex, -1)
			ArgumentCount = -1
		else
			self:CompileExpression(Protocol, ScopeData, OperandA, SlotIndex)
		end
	end

	Protocol:Emit(Opcodes.CALL, BaseVal, ArgumentCount, ResultCount)
	return BaseVal
end

function Compiler:CompileMulti(Protocol: table, ScopeData: table, ExpressionNode: table, Destination: number, ResultCount: number): number
	if ExpressionNode.type == "CallExpression" then
		return self:CompileCall(Protocol, ScopeData, ExpressionNode, Destination, ResultCount)
	elseif ExpressionNode.type == "VarargLiteral" then
		Protocol:Emit(Opcodes.VARARG, Destination, 0, ResultCount)
		return Destination
	else
		self:CompileExpression(Protocol, ScopeData, ExpressionNode, Destination)
		return Destination
	end
end

-- Statements
function Compiler:CompileStatements(Protocol: table, ScopeData: table, Body: table)
	for _, StatementNode in next, Body or {} do self:CompileStatement(Protocol, ScopeData, StatementNode) end
end

function Compiler:CompileStatement(Protocol: table, ScopeData: table, ExpressionNode: table)
	local NodeType = ExpressionNode.type
	if NodeType == "LocalStatement" then self:CompileLocal(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "AssignmentStatement" then self:CompileAssignment(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "CallStatement" then
		local BaseVal = ScopeData:Allocate(1)
		self:CompileCall(Protocol, ScopeData, NormalizeCall(ExpressionNode.expression), BaseVal, 0)
	elseif NodeType == "ReturnStatement" then self:CompileReturn(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "IfStatement" then self:CompileIf(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "WhileStatement" then self:CompileWhile(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "RepeatStatement" then self:CompileRepeat(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "NumericForStatement" or NodeType == "ForNumericStatement" then self:CompileForNumeric(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "GenericForStatement" or NodeType == "ForGenericStatement" then self:CompileForGeneric(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "DoStatement" then self:CompileStatements(Protocol, Scope.New(ScopeData), ExpressionNode.body)
	elseif NodeType == "FunctionDeclaration" then self:CompileFunctionDecl(Protocol, ScopeData, ExpressionNode)
	elseif NodeType == "BreakStatement" then
		local BreakTargets = Protocol.Breaks
		if #BreakTargets == 0 then
			error("VmCompiler: break outside loop")
		end
		local JumpIdx = Protocol:Emit(Opcodes.JUMP, 0, 0, 0)
		table_insert(BreakTargets[#BreakTargets], JumpIdx)
	elseif NodeType == "ContinueStatement" then
		local ContinueTargets = Protocol.Continues
		if #ContinueTargets == 0 then
			error("VmCompiler: continue outside loop")
		end
		local JumpIdx = Protocol:Emit(Opcodes.JUMP, 0, 0, 0)
		table_insert(ContinueTargets[#ContinueTargets], JumpIdx)
	else
		error("VmCompiler: unsupported statement: " .. tostring(NodeType))
	end
end

function Compiler:CompileLocal(Protocol: table, ScopeData: table, ExpressionNode: table)
	local Variables = ExpressionNode.variables
	local Initializers = ExpressionNode.init or {}
	local Slots = {}
	for _, Value in next, Variables do table_insert(Slots, ScopeData:Declare(Value.name)) end
	if #Initializers == 0 then
		return
	end
	local Last = Initializers[#Initializers]
	if #Variables > 1 and IsMultiExpression(Last) then
		for Index = 1, #Initializers - 1 do
			self:CompileExpression(Protocol, ScopeData, Initializers[Index], Slots[Index])
		end
		self:CompileMulti(Protocol, ScopeData, NormalizeCall(Last), Slots[#Initializers], #Variables - #Initializers + 1)
	elseif #Variables == 1 and IsMultiExpression(Last) then
		self:CompileMulti(Protocol, ScopeData, NormalizeCall(Last), Slots[1], 1)
	else
		for Index = 1, #Initializers do
			self:CompileExpression(Protocol, ScopeData, Initializers[Index], Slots[Index])
		end
	end
end

function Compiler:CompileAssignment(Protocol: table, ScopeData: table, ExpressionNode: table)
	local Targets = ExpressionNode.variables
	local Initializers = ExpressionNode.init or {}
	if #Targets > 1 and #Initializers > 0 and IsMultiExpression(Initializers[#Initializers]) then
		local TemporaryValues = {}
		for Index = 1, #Initializers - 1 do
			TemporaryValues[Index] = self:CompileExpression(Protocol, ScopeData, Initializers[Index], ScopeData:Allocate(1))
		end
		local MultiBase = ScopeData:Allocate(1)
		self:CompileMulti(Protocol, ScopeData, NormalizeCall(Initializers[#Initializers]), MultiBase, #Targets - #Initializers + 1)
		for Index = 1, #Targets do
			local Value = (Index <= #Initializers - 1) and TemporaryValues[Index] or (MultiBase + (Index - #Initializers))
			self:CompileAssignmentTarget(Protocol, ScopeData, Targets[Index], Value)
		end
		return
	end
	local Values = {}
	for Index = 1, #Initializers do
		Values[Index] = self:CompileExpression(Protocol, ScopeData, Initializers[Index], ScopeData:Allocate(1))
	end
	for Index = 1, #Targets do
		if Index <= #Initializers then
			self:CompileAssignmentTarget(Protocol, ScopeData, Targets[Index], Values[Index])
		else
			self:CompileAssignmentNil(Protocol, ScopeData, Targets[Index])
		end
	end
end

function Compiler:CompileAssignmentTarget(Protocol: table, ScopeData: table, Target: table, ValueRegister: number)
	local NodeType = Target.type
	if NodeType == "Identifier" then
		local Name = Target.name
		local Kind, ElementIndex = self:Resolve(Protocol, ScopeData, Name)
		if Kind == "local" then
			Protocol:Emit(Opcodes.MOVE, ElementIndex, ValueRegister)
		elseif Kind == "upval" then
			Protocol:Emit(Opcodes.SETUPVAL, ValueRegister, ElementIndex)
		else
			Protocol:Emit(Opcodes.SETGLOBAL, ValueRegister, Protocol:AddString(Name))
		end
	elseif NodeType == "MemberExpression" then
		local BaseRegister = self:CompileExpression(Protocol, ScopeData, Target.base, ScopeData:Allocate(1))
		if Target.indexer == "." then
			Protocol:Emit(Opcodes.SETFIELD, BaseRegister, ValueRegister, Protocol:AddString(Target.identifier.name))
		else
			local KeyRegister = self:CompileExpression(Protocol, ScopeData, Target.identifier, ScopeData:Allocate(1))
			Protocol:Emit(Opcodes.SETTABLE, BaseRegister, ValueRegister, KeyRegister)
		end
	elseif NodeType == "IndexExpression" then
		local BaseRegister = self:CompileExpression(Protocol, ScopeData, Target.base, ScopeData:Allocate(1))
		local KeyRegister = self:CompileExpression(Protocol, ScopeData, Target.index, ScopeData:Allocate(1))
		Protocol:Emit(Opcodes.SETTABLE, BaseRegister, ValueRegister, KeyRegister)
	else
		error("VmCompiler: unsupported assignment target: " .. tostring(NodeType))
	end
end

function Compiler:CompileAssignmentTargetNil(Protocol: table, ScopeData: table, Target: table)
	local NodeType = ScopeData:Allocate(1)
	Protocol:Emit(Opcodes.LOADNIL, NodeType)
	self:CompileAssignmentTarget(Protocol, ScopeData, Target, NodeType)
	ScopeData.NextSlot = ScopeData.NextSlot - 1
end

function Compiler:CompileReturn(Protocol: table, ScopeData: table, ExpressionNode: table)
	local Arguments = ExpressionNode.arguments or {}
	if #Arguments == 0 then
		Protocol:Emit(Opcodes.RETURN, 1, 0, 0)
		return
	end
	-- Allocate a contiguous base for the return values.
	local Amount, BaseVal = #Arguments, ScopeData.NextSlot
	ScopeData.NextSlot = BaseVal + Amount
	for Index, OperandA in next, Arguments do
		local SlotIndex = BaseVal + (Index - 1)
		if Index == Amount and IsMultiExpression(OperandA) then
			self:CompileMulti(Protocol, ScopeData, NormalizeCall(OperandA), SlotIndex, -1)
		else
			self:CompileExpression(Protocol, ScopeData, OperandA, SlotIndex)
		end
	end
	Protocol:Emit(Opcodes.RETURN, BaseVal, IsMultiExpression(Arguments[Amount]) and -1 or Amount, 0)
	-- return is terminal; update max slot before freeing temps so NumLocals
	-- accounts for all registers used during return-value compilation.
	if ScopeData.NextSlot > (Protocol.MaxSlot or 0) then
		Protocol.MaxSlot = ScopeData.NextSlot
	end
	ScopeData.NextSlot = BaseVal
end

function Compiler:CompileIf(Protocol: table, ScopeData: table, ExpressionNode: table)
	local endJumps = {}
	for _, clause in next, ExpressionNode.clauses do
		if clause.type == "ElseClause" then
			self:CompileStatements(Protocol, ScopeData, clause.body)
		else
			local ConditionRegister = self:CompileExpression(Protocol, ScopeData, clause.condition, ScopeData:Allocate(1))
			local JumpFalse = Protocol:Emit(Opcodes.CJFALSE, ConditionRegister, 0, 0)
			self:CompileStatements(Protocol, ScopeData, clause.body)
			local JumpEnd = Protocol:Emit(Opcodes.JUMP, 0, 0, 0)
			table_insert(endJumps, JumpEnd)
			Protocol:PatchJump(JumpFalse, Protocol:GetInstructionCount())
		end
	end
	for _, JumpIdx in next, endJumps do
		Protocol:PatchJump(JumpIdx, Protocol:GetInstructionCount())
	end
end

function Compiler:CompileWhile(Protocol: table, ScopeData: table, ExpressionNode: table)
	table_insert(Protocol.Breaks, {})
	table_insert(Protocol.Continues, {})
	local Start = Protocol:GetInstructionCount()
	local ConditionRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.condition, ScopeData:Allocate(1))
	local JumpFalse = Protocol:Emit(Opcodes.CJFALSE, ConditionRegister, 0, 0)
	self:CompileStatements(Protocol, Scope.New(ScopeData), ExpressionNode.body)
	PatchLoopContinues(Protocol)
	Protocol:Emit(Opcodes.JUMP, 0, Start, 0)
	PatchLoopBreaks(Protocol, JumpFalse)
end

function Compiler:CompileRepeat(Protocol: table, ScopeData: table, ExpressionNode: table)
	table_insert(Protocol.Breaks, {})
	table_insert(Protocol.Continues, {})
	local Inner = Scope.New(ScopeData)
	local Start = Protocol:GetInstructionCount()
	self:CompileStatements(Protocol, Inner, ExpressionNode.body)
	PatchLoopContinues(Protocol)
	local ConditionRegister = self:CompileExpression(Protocol, Inner, ExpressionNode.condition, Inner:Allocate(1))
	local JumpIdx = Protocol:Emit(Opcodes.CJFALSE, ConditionRegister, 0, 0)
	Protocol:Emit(Opcodes.JUMP, 0, Start, 0)
	PatchLoopBreaks(Protocol, JumpIdx)
end

function Compiler:CompileForNumeric(Protocol: table, ScopeData: table, ExpressionNode: table)
	table_insert(Protocol.Breaks, {})
	table_insert(Protocol.Continues, {})
	local BaseVal = ScopeData:Allocate(3)
	self:CompileExpression(Protocol, ScopeData, ExpressionNode.start, BaseVal)
	self:CompileExpression(Protocol, ScopeData, ExpressionNode["end"], BaseVal + 1)
	if ExpressionNode.step then
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.step, BaseVal + 2)
	else
		Protocol:Emit(Opcodes.LOADNUM, BaseVal + 2, Protocol:AddNumber(1))
	end

	local VariableSlot = ScopeData:Declare(ExpressionNode.variable.name)
	local ZeroTemporary = ScopeData:Allocate(1)
	Protocol:Emit(Opcodes.LOADNUM, ZeroTemporary, Protocol:AddNumber(0))

	local BodyStart = Protocol:GetInstructionCount()
	local StepNonNeg = ScopeData:Allocate(1)
	Protocol:Emit(Opcodes.LE, StepNonNeg, ZeroTemporary, BaseVal + 2)
	local JumpNegStep = Protocol:Emit(Opcodes.CJFALSE, StepNonNeg, 0, 0)
	local PosBound = ScopeData:Allocate(1)
	Protocol:Emit(Opcodes.LT, PosBound, BaseVal + 1, BaseVal)
	local JumpExit = Protocol:Emit(Opcodes.CJTRUE, PosBound, 0, 0)
	local JumpToBody = Protocol:Emit(Opcodes.JUMP, 0, 0, 0)
	Protocol:PatchJump(JumpNegStep, Protocol:GetInstructionCount())
	local NegBound = ScopeData:Allocate(1)
	Protocol:Emit(Opcodes.LT, NegBound, BaseVal, BaseVal + 1)
	local JumpExit2 = Protocol:Emit(Opcodes.CJTRUE, NegBound, 0, 0)
	Protocol:PatchJump(JumpToBody, Protocol:GetInstructionCount())
	Protocol:Emit(Opcodes.MOVE, VariableSlot, BaseVal)
	self:CompileStatements(Protocol, Scope.New(ScopeData), ExpressionNode.body)
	PatchLoopContinues(Protocol)
	Protocol:Emit(Opcodes.ADD, BaseVal, BaseVal, BaseVal + 2)
	Protocol:Emit(Opcodes.JUMP, 0, BodyStart, 0)
	PatchLoopBreaks(Protocol, JumpExit, JumpExit2)
end

function Compiler:CompileForGeneric(Protocol: table, ScopeData: table, ExpressionNode: table)
	TableLib.insert(Protocol.Breaks, {})
	TableLib.insert(Protocol.Continues, {})
	local VariableCount = #ExpressionNode.variables
	local BaseVal = ScopeData:Allocate(3 + math_max(VariableCount, 3))
	local Iterators = ExpressionNode.iterators
	for Index, IteratorNode in next, Iterators do
		if Index == #Iterators and IsMultiExpression(IteratorNode) then
			self:CompileMulti(Protocol, ScopeData, NormalizeCall(IteratorNode), BaseVal + (Index - 1), -1)
		else
			self:CompileExpression(Protocol, ScopeData, IteratorNode, BaseVal + (Index - 1))
		end
	end
	Protocol:Emit(Opcodes.FORITER, BaseVal)
	local ControlSlots = {}
	for _, Value in next, ExpressionNode.variables do
		table_insert(ControlSlots, ScopeData:Declare(Value.name))
	end

	local CallSite = BaseVal + 3
	local BodyStart = Protocol:GetInstructionCount()
	Protocol:Emit(Opcodes.MOVE, CallSite, BaseVal)
	Protocol:Emit(Opcodes.MOVE, CallSite + 1, BaseVal + 1)
	Protocol:Emit(Opcodes.MOVE, CallSite + 2, BaseVal + 2)
	Protocol:Emit(Opcodes.CALL, CallSite, 2, VariableCount)
	for Index = 1, VariableCount do
		Protocol:Emit(Opcodes.MOVE, ControlSlots[Index], CallSite + Index - 1)
	end
	local JumpExit = Protocol:Emit(Opcodes.CJFALSE, ControlSlots[1], 0, 0)
	Protocol:Emit(Opcodes.MOVE, BaseVal + 2, ControlSlots[1])
	self:CompileStatements(Protocol, Scope.New(ScopeData), ExpressionNode.body)
	PatchLoopContinues(Protocol)
	Protocol:Emit(Opcodes.JUMP, 0, BodyStart, 0)
	PatchLoopBreaks(Protocol, JumpExit)
end

function Compiler:CompileFunctionDecl(Protocol: table, ScopeData: table, ExpressionNode: table)
	local SubProtocol = self:NewProtocol(Protocol)
	if not ExpressionNode.isLocal and ExpressionNode.identifier then
		local IdentType = ExpressionNode.identifier.type
		if IdentType == "MemberExpression" then
			self:CompileFunctionBody(SubProtocol, ExpressionNode)
			local NodeType = ScopeData:Allocate(1)
			Protocol:Emit(Opcodes.CLOSURE, NodeType, SubProtocol.Index)
			local BaseRegister = self:CompileExpression(Protocol, ScopeData, ExpressionNode.identifier.base, ScopeData:Allocate(1))
			-- dot and colon method declarations both register the same string key
			Protocol:Emit(Opcodes.SETFIELD, BaseRegister, NodeType, Protocol:AddString(ExpressionNode.identifier.identifier.name))
			ScopeData.NextSlot = ScopeData.NextSlot - 1
		else
			self:CompileFunctionBody(SubProtocol, ExpressionNode)
			local NodeType = ScopeData:Allocate(1)
			Protocol:Emit(Opcodes.CLOSURE, NodeType, SubProtocol.Index)
			Protocol:Emit(Opcodes.SETGLOBAL, NodeType, Protocol:AddString(ExpressionNode.identifier.name))
			ScopeData.NextSlot = ScopeData.NextSlot - 1
		end
	else
		local Name = ExpressionNode.identifier and ExpressionNode.identifier.name or "_Anonymous"
		local SlotIndex = ScopeData:Declare(Name)
		self:CompileFunctionBody(SubProtocol, ExpressionNode)
		Protocol:Emit(Opcodes.CLOSURE, SlotIndex, SubProtocol.Index)
	end
end

-- Compile a function body into proto. funcNode: a FunctionDeclaration or chunk-like {parameters, body}.
function Compiler:CompileFunctionBody(Protocol: table, FunctionNode: table?)
	Protocol.NumParams = 0
	Protocol.IsVararg = false
	if FunctionNode then
		local Parameters = FunctionNode.parameters or {}
		for _, ParameterNode in next, Parameters do
			if ParameterNode.type == "VarargLiteral" then
				Protocol.IsVararg = true
			else
				Protocol.Scope:Declare(ParameterNode.name)
			end
		end
		Protocol.NumParams = #Parameters - (Protocol.IsVararg and 1 or 0)
	end
	self:CompileStatements(Protocol, Protocol.Scope, (FunctionNode and FunctionNode.body) or {})
	Protocol:Emit(Opcodes.RETURN, 1, 0, 0)
end

function Compiler:InjectFakeInstructions(Protocol: table)
    if self.CompileOptions.PerformanceMode then
		return
    end
    if not self.VmSecurity.InjectFakeInstructions or self.VmSecurity.FakeInstructionCount <= 0 then
    	return
    end

    local Code = Protocol.Code
    local OriginalLen = #Code
	local NewCode = table_create(OriginalLen + math_floor(OriginalLen / 2))
    local OldToNew, FakeOpcodeIds = {}, {}
    for OpcodeId, OpcodeName in next, self.OpcodeIdToName do
        if OpcodeName:sub(1, 5) == "FAKE_" then
        	FakeOpcodeIds[#FakeOpcodeIds + 1] = OpcodeId
        end
    end

    local NewPosition, OldPosition = 0, 0
    while OldPosition < OriginalLen do
        OldPosition = OldPosition + 1
        NewPosition = NewPosition + 1
        OldToNew[OldPosition] = NewPosition
		if #FakeOpcodeIds > 0 and math_random(1, 10) <= 2 then
			local FakeOpcodeId = FakeOpcodeIds[math_random(1, #FakeOpcodeIds)]
			NewCode[NewPosition] = { FakeOpcodeId, math_random(0, 255), math_random(0, 255), math_random(0, 255) }
            NewPosition = NewPosition + 1
        end
        NewCode[NewPosition] = Code[OldPosition]
    end
    OldToNew[OriginalLen + 1] = NewPosition + 1

    for PatchIndex = 1, #NewCode do
        local Instr = NewCode[PatchIndex]
        local OpcodeId = Instr[1]
        if OpcodeId == Opcodes.JUMP or OpcodeId == Opcodes.CJTRUE or OpcodeId == Opcodes.CJFALSE then
            local Target = Instr[3]
            if OldToNew[Target] then
            	Instr[3] = OldToNew[Target]
            end
        end
    end
    Protocol.Code = NewCode
end

function Compiler:FuseInstructions(Protocol: table): number
	local Code = Protocol.Code
	local OriginalLength = #Code
	local NewCode = {}
	local OldToNew, Index = {}, 1
	local FuseCount = 0
	while Index <= OriginalLength do
		local CurrentInstr = Code[Index]
		local CurrentOp = CurrentInstr[1]
		local OperandA = CurrentInstr[2]
		local OperandB = CurrentInstr[3]
		local OperandC = CurrentInstr[4]
		local FusedOpcode = nil
		local FusedInstruction
		if Index + 1 <= OriginalLength and CurrentOp == Opcodes.LOADNUM then
			local NextInstr = Code[Index + 1]
			local NextOp = NextInstr[1]
			local NextA = NextInstr[2]
			local NextB = NextInstr[3]
			local NextC = NextInstr[4]
			if NextC == OperandA and math_random(1, 3) == 1 then
				if NextOp == Opcodes.ADD then FusedOpcode = Opcodes.FUSE_ADD_CONST
				elseif NextOp == Opcodes.SUB then FusedOpcode = Opcodes.FUSE_SUB_CONST
				elseif NextOp == Opcodes.MUL then FusedOpcode = Opcodes.FUSE_MUL_CONST
				elseif NextOp == Opcodes.DIV then FusedOpcode = Opcodes.FUSE_DIV_CONST
				end
			elseif NextB == OperandA and math_random(1, 3) == 1 then
				if NextOp == Opcodes.NOT then FusedOpcode = Opcodes.FUSE_NOT_CONST
				elseif NextOp == Opcodes.UNM then FusedOpcode = Opcodes.FUSE_UNM_CONST
				end
			end
			if FusedOpcode then
				FusedInstruction = { FusedOpcode, NextA, NextB, OperandB }
			end
		elseif Index + 1 <= OriginalLength then
			local NextInstr = Code[Index + 1]
			local NextOp = NextInstr[1]
			local NextA = NextInstr[2]
			local NextB = NextInstr[3]
			local NextC = NextInstr[4]
			if NextOp == Opcodes.CALL and NextA == OperandA and NextB == 0 and NextC == 1 and math_random(1, 3) == 1 then
				if CurrentOp == Opcodes.GETGLOBAL then
					FusedOpcode = Opcodes.SUPER_GETGLOBAL_CALL
				elseif CurrentOp == Opcodes.GETFIELD and NextOp == Opcodes.CALL then
					FusedOpcode = Opcodes.SUPER_GETFIELD_CALL
				end
			end
			if FusedOpcode then
				FusedInstruction = { FusedOpcode, OperandA, OperandB, OperandC }
			end
		end
		if FusedInstruction then
			local NewPos = #NewCode + 1
			OldToNew[Index] = NewPos
			OldToNew[Index + 1] = NewPos
			NewCode[#NewCode + 1] = FusedInstruction
			FuseCount = FuseCount + 1
			Index = Index + 2
		else
			local NewPos = #NewCode + 1
			OldToNew[Index] = NewPos
			NewCode[#NewCode + 1] = CurrentInstr
			Index = Index + 1
		end
	end
	local NewLength = #NewCode
	for PatchIndex = 1, NewLength do
		local Instr = NewCode[PatchIndex]
		local PatchedOp = Instr[1]
		if PatchedOp == Opcodes.JUMP or PatchedOp == Opcodes.CJTRUE or PatchedOp == Opcodes.CJFALSE then
			local OldTarget = Instr[3]
			if OldToNew[OldTarget] then
				Instr[3] = OldToNew[OldTarget]
			end
		end
	end
	Protocol.Code = NewCode
	return FuseCount
end

return Compiler
