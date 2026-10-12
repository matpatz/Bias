local ModuleHandler = require("../ModuleHandler")
local Scope = ModuleHandler:GetModule("Scope")
local Proto = ModuleHandler:GetModule("Proto")
local Opcodes = ModuleHandler:GetModule("Opcodes")
local CompilerOptions = require("./Options")

local Compiler = ModuleHandler:AddModule("Compiler")
Compiler.__index = Compiler
local math_floor = math.floor
local math_max = math.max
local math_random = math.random
local table_create = table.create
local table_insert = table.insert
local table_remove = table.remove

function Compiler.New(): Compiler
	return setmetatable({
		Protos = {},
		NextProto = 0,
		CodeBlobs = {},
		CodeMetadata = {},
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

-- `ParentProtocol` is the proto the new one is nested in; `DefinitionScope` is the
-- lexical scope the function is written in. The scope chain has to start at the
-- definition site rather than at the enclosing function's top scope, or a
-- function written inside a block cannot see that block's locals: they would
-- resolve as globals and read nil.
function Compiler:NewProtocol(ParentProtocol: table?, DefinitionScope: table?): table
	local ProtocolNode = Proto.New(self.NextProto)
	ProtocolNode.Scope = Scope.New(nil, ProtocolNode)
	ProtocolNode.Scope.Upvalues = {}
	ProtocolNode.Scope.UpvalueList = {}
	if ParentProtocol then
		ProtocolNode.Scope.Parent = DefinitionScope or ParentProtocol.Scope
		table_insert(ParentProtocol.Subprotos, ProtocolNode)
		ProtocolNode.Parent = ParentProtocol
	end
	self.Protos[self.NextProto] = ProtocolNode
	self.NextProto = self.NextProto + 1
	return ProtocolNode
end

-- Expression compilation
local MathLib, TableLib, StringLib = math, table, string

local function IsMultiExpression(Amount: table): boolean
	-- `(f())` and `(...)` truncate to a single value, so a parenthesized
	-- expression never expands even when the expression inside it would.
	if Amount.inParens then
		return false
	end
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
			Protocol.Parent.BoxedSlots[SlotIndex] = true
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
		local SubProtocol = self:NewProtocol(Protocol, ScopeData)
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

-- A binary or unary operand that is a plain local variable already lives in a
-- register, so it can be read from there instead of being copied into a scratch
-- slot first. Expressions cannot write a local's register from inside the same
-- proto (assignments are statements, and nested functions get their own register
-- file), so reading the slot at operation time is equivalent to copying it up
-- front - it just removes the copy.
local function CompileOperandIntoPlace(self: table, Protocol: table, ScopeData: table, OperandNode: table): number
	if type(OperandNode) == "table" and OperandNode.type == "Identifier" and OperandNode.isLocal then
		local Slot, OwnerScope = ScopeData:GetLocal(OperandNode.name)
		-- A name can also resolve to an enclosing function. That binding lives in
		-- another proto's register file (it is reached through GETUPVAL), so the
		-- slot is only reusable when the binding belongs to the current proto.
		if Slot ~= nil and OwnerScope ~= nil and OwnerScope.Func == ScopeData.Func then
			return Slot
		end
	end
	return self:CompileExpression(Protocol, ScopeData, OperandNode, ScopeData:Allocate(1))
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
	local UseMicroStream = MicroOpName ~= nil and not self.CompileOptions.PerformanceMode and Roll == 1
	local UseMicroStack = (not UseMicroStream) and MosEnabled and MosOpName ~= nil and Roll == 2
	local LeftRegister = CompileOperandIntoPlace(self, Protocol, ScopeData, ExpressionNode.left)
	local RightRegister = CompileOperandIntoPlace(self, Protocol, ScopeData, ExpressionNode.right)
	if UseMicroStream then
		local FirstOperand = Swapped and RightRegister or LeftRegister
		local SecondOperand = Swapped and LeftRegister or RightRegister
		Protocol:Emit(Opcodes.LOAD_TMP, 0, FirstOperand)
		Protocol:Emit(Opcodes[MicroOpName], 0, 0, SecondOperand)
		Protocol:Emit(Opcodes.STORE_TMP, Destination)
	elseif UseMicroStack then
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
	local UseMicroStream = MicroOpName ~= nil and not self.CompileOptions.PerformanceMode and Roll == 1
	local UseMicroStack = (not UseMicroStream) and MosEnabled and MosOpName ~= nil and Roll == 2
	local ArgumentRegister = CompileOperandIntoPlace(self, Protocol, ScopeData, ExpressionNode.argument)
	if UseMicroStream then
		Protocol:Emit(Opcodes.LOAD_TMP, 0, ArgumentRegister)
		Protocol:Emit(Opcodes[MicroOpName], 0)
		Protocol:Emit(Opcodes.STORE_TMP, Destination)
	elseif UseMicroStack then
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
	local Fields = ExpressionNode.fields
	local LastFieldIndex = #Fields
	for FieldIndex, FieldNode in next, Fields do
		if FieldNode.type == "TableValue" then
			local Value = FieldNode.value
			-- Only the final field expands to every value it returns: an earlier
			-- call or vararg contributes its first value only, so expanding those
			-- as well would put extra elements in the table.
			if FieldIndex == LastFieldIndex and IsMultiExpression(Value) then
				-- expand all results (varargs / calls) into consecutive array keys
				local ValueBase = ScopeData:Allocate(1)
				self:CompileCall(Protocol, ScopeData, NormalizeCall(Value), ValueBase, -1)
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
	if ExpressionNode.type == "CallExpression" then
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
				self:CompileCall(Protocol, ScopeData, NormalizeCall(OperandA), SlotIndex, -1)
				ArgumentCount = -1
			else
				self:CompileExpression(Protocol, ScopeData, OperandA, SlotIndex)
			end
		end

		Protocol:Emit(Opcodes.CALL, BaseVal, ArgumentCount, ResultCount)
		return BaseVal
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

-- Opens a nested block scope, returning it with the first slot it will hand out.
local function OpenScope(ParentScope: table): (table, number)
	local ChildScope = Scope.New(ParentScope)
	return ChildScope, ChildScope.NextSlot
end

-- An upvalue box aliases the register that held the captured local, and the
-- register proxy mirrors every later write to that register into the box. Once
-- the block that declared the local ends, the slot is free for the enclosing
-- block to reuse, so the box has to be detached or the closure would see the
-- reuse. In a loop the same close is what gives every iteration a fresh box, so
-- each iteration's closure keeps the value it captured.
local function CloseScope(Protocol: table, ChildScope: table, FirstSlot: number)
	local BoxedSlots = ChildScope.Func.BoxedSlots
	for Slot = FirstSlot, ChildScope.NextSlot - 1 do
		if BoxedSlots[Slot] then
			Protocol:Emit(Opcodes.CLOSEUPVALUES, Slot)
			BoxedSlots[Slot] = nil
		end
	end
end

-- Compiles a block in its own scope and closes the captured slots when it ends.
function Compiler:CompileBlock(Protocol: table, ScopeData: table, Body: table)
	local ChildScope, FirstSlot = OpenScope(ScopeData)
	self:CompileStatements(Protocol, ChildScope, Body)
	CloseScope(Protocol, ChildScope, FirstSlot)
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
	elseif NodeType == "DoStatement" then self:CompileBlock(Protocol, ScopeData, ExpressionNode.body)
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
		self:CompileCall(Protocol, ScopeData, NormalizeCall(Last), Slots[#Initializers], #Variables - #Initializers + 1)
	elseif #Variables == 1 and IsMultiExpression(Last) then
		self:CompileCall(Protocol, ScopeData, NormalizeCall(Last), Slots[1], 1)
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
		self:CompileCall(Protocol, ScopeData, NormalizeCall(Initializers[#Initializers]), MultiBase, #Targets - #Initializers + 1)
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
			self:CompileAssignmentTargetNil(Protocol, ScopeData, Targets[Index])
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
			self:CompileCall(Protocol, ScopeData, NormalizeCall(OperandA), SlotIndex, -1)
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
			self:CompileBlock(Protocol, ScopeData, clause.body)
		else
			local ConditionRegister = self:CompileExpression(Protocol, ScopeData, clause.condition, ScopeData:Allocate(1))
			local JumpFalse = Protocol:Emit(Opcodes.CJFALSE, ConditionRegister, 0, 0)
			self:CompileBlock(Protocol, ScopeData, clause.body)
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
	local BodyScope, FirstSlot = OpenScope(ScopeData)
	self:CompileStatements(Protocol, BodyScope, ExpressionNode.body)
	PatchLoopContinues(Protocol)
	CloseScope(Protocol, BodyScope, FirstSlot)
	Protocol:Emit(Opcodes.JUMP, 0, Start, 0)
	PatchLoopBreaks(Protocol, JumpFalse)
end

function Compiler:CompileRepeat(Protocol: table, ScopeData: table, ExpressionNode: table)
	table_insert(Protocol.Breaks, {})
	table_insert(Protocol.Continues, {})
	local Inner, FirstSlot = OpenScope(ScopeData)
	local Start = Protocol:GetInstructionCount()
	self:CompileStatements(Protocol, Inner, ExpressionNode.body)
	-- Both the normal path and `continue` land here, so closing the iteration's
	-- captured slots before the condition keeps every iteration's box detached.
	PatchLoopContinues(Protocol)
	CloseScope(Protocol, Inner, FirstSlot)
	local ConditionRegister = self:CompileExpression(Protocol, Inner, ExpressionNode.condition, Inner:Allocate(1))
	-- `repeat ... until Condition` leaves the loop once the condition holds, so the
	-- true branch is the one that jumps out; falling through runs the next
	-- iteration.
	local JumpExit = Protocol:Emit(Opcodes.CJTRUE, ConditionRegister, 0, 0)
	Protocol:Emit(Opcodes.JUMP, 0, Start, 0)
	PatchLoopBreaks(Protocol, JumpExit)
end

local function ReferencesLocalName(Node: any, Name: string): boolean
	if type(Node) ~= "table" then
		return false
	end
	if Node.type == "Identifier" and Node.isLocal and Node.name == Name then
		return true
	end
	for Key, Value in next, Node do
		if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" then
			if ReferencesLocalName(Value, Name) then
				return true
			end
		end
	end
	return false
end

-- The loop variable only needs its own register (plus a per-iteration copy and a
-- CLOSEUPVALUES so closures capture a fresh value) when something actually
-- observes it. Closures and writes are the two cases that do.
local function InnermostFunctionCapturesName(Body: any, Name: string): boolean
	local Captured = false
	local function Visit(Node: any)
		if Captured or type(Node) ~= "table" then
			return
		end
		if Node.type == "FunctionDeclaration" or Node.type == "FunctionExpression" then
			if ReferencesLocalName(Node.body, Name) then
				Captured = true
			end
			return
		end
		for Key, Value in next, Node do
			if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" then
				Visit(Value)
			end
		end
	end
	for _, Statement in next, Body or {} do
		Visit(Statement)
	end
	return Captured
end

local function BodyAssignsName(Body: any, Name: string): boolean
	local Assigned = false
	local function Visit(Node: any)
		if Assigned or type(Node) ~= "table" then
			return
		end
		if Node.type == "AssignmentStatement" then
			for _, Variable in next, Node.variables or {} do
				if type(Variable) == "table" and Variable.type == "Identifier" and Variable.isLocal and Variable.name == Name then
					Assigned = true
					return
				end
			end
		end
		if Node.type == "FunctionDeclaration" or Node.type == "FunctionExpression" then
			return
		end
		for Key, Value in next, Node do
			if Key ~= "globals" and Key ~= "comments" and Key ~= "loc" then
				Visit(Value)
			end
		end
	end
	for _, Statement in next, Body or {} do
		Visit(Statement)
	end
	return Assigned
end

local function ConstantLoopStep(StepNode: any): number?
	if type(StepNode) ~= "table" or StepNode.type ~= "NumericLiteral" then
		return nil
	end
	local StepValue = tonumber(StepNode.value)
	if StepValue == nil or StepValue ~= StepValue or StepValue % 1 ~= 0 or StepValue == 0 then
		return nil
	end
	return StepValue
end

function Compiler:CompileForNumeric(Protocol: table, ScopeData: table, ExpressionNode: table)
	table_insert(Protocol.Breaks, {})
	table_insert(Protocol.Continues, {})
	local BaseVal = ScopeData:Allocate(3)
	self:CompileExpression(Protocol, ScopeData, ExpressionNode.start, BaseVal)
	self:CompileExpression(Protocol, ScopeData, ExpressionNode["end"], BaseVal + 1)

	-- A constant step makes the sign test loop invariant, so the loop keeps a
	-- single bound check per iteration instead of testing the step every pass.
	local ConstantStep = nil
	if ExpressionNode.step then
		ConstantStep = ConstantLoopStep(ExpressionNode.step)
		self:CompileExpression(Protocol, ScopeData, ExpressionNode.step, BaseVal + 2)
	else
		Protocol:Emit(Opcodes.LOADNUM, BaseVal + 2, Protocol:AddNumber(1))
		ConstantStep = 1
	end

	local LoopName = ExpressionNode.variable.name
	local NeedsOwnSlot = InnermostFunctionCapturesName(ExpressionNode.body, LoopName) or BodyAssignsName(ExpressionNode.body, LoopName)
	local VariableSlot
	if NeedsOwnSlot then
		VariableSlot = ScopeData:Declare(LoopName)
	else
		VariableSlot = BaseVal
		ScopeData.Locals[LoopName] = BaseVal
	end

	local BodyStart = Protocol:GetInstructionCount()
	local JumpExit, JumpExit2

	if ConstantStep then
		local Bound = ScopeData:Allocate(1)
		if ConstantStep > 0 then
			Protocol:Emit(Opcodes.LT, Bound, BaseVal + 1, BaseVal)
		else
			Protocol:Emit(Opcodes.LT, Bound, BaseVal, BaseVal + 1)
		end
		JumpExit = Protocol:Emit(Opcodes.CJTRUE, Bound, 0, 0)
	else
		local ZeroTemporary = ScopeData:Allocate(1)
		Protocol:Emit(Opcodes.LOADNUM, ZeroTemporary, Protocol:AddNumber(0))

		local StepNonNeg = ScopeData:Allocate(1)
		Protocol:Emit(Opcodes.LE, StepNonNeg, ZeroTemporary, BaseVal + 2)
		local JumpNegStep = Protocol:Emit(Opcodes.CJFALSE, StepNonNeg, 0, 0)
		local PosBound = ScopeData:Allocate(1)
		Protocol:Emit(Opcodes.LT, PosBound, BaseVal + 1, BaseVal)
		JumpExit = Protocol:Emit(Opcodes.CJTRUE, PosBound, 0, 0)
		local JumpToBody = Protocol:Emit(Opcodes.JUMP, 0, 0, 0)
		Protocol:PatchJump(JumpNegStep, Protocol:GetInstructionCount())
		local NegBound = ScopeData:Allocate(1)
		Protocol:Emit(Opcodes.LT, NegBound, BaseVal, BaseVal + 1)
		JumpExit2 = Protocol:Emit(Opcodes.CJTRUE, NegBound, 0, 0)
		Protocol:PatchJump(JumpToBody, Protocol:GetInstructionCount())
	end

	if NeedsOwnSlot then
		Protocol:Emit(Opcodes.MOVE, VariableSlot, BaseVal)
	end
	local BodyScope, FirstSlot = OpenScope(ScopeData)
	self:CompileStatements(Protocol, BodyScope, ExpressionNode.body)
	PatchLoopContinues(Protocol)
	if NeedsOwnSlot then
		Protocol:Emit(Opcodes.CLOSEUPVALUES, VariableSlot)
	end
	CloseScope(Protocol, BodyScope, FirstSlot)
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
			self:CompileCall(Protocol, ScopeData, NormalizeCall(IteratorNode), BaseVal + (Index - 1), -1)
		else
			self:CompileExpression(Protocol, ScopeData, IteratorNode, BaseVal + (Index - 1))
		end
	end
	Protocol:Emit(Opcodes.FORITER, BaseVal)
	local ControlSlots = {}
	for _, Value in next, ExpressionNode.variables do
		table_insert(ControlSlots, ScopeData:Declare(Value.name))
	end

	local BodyStart
	local JumpExit
	if VariableCount <= 2 then
		-- Advancing a generic for used to cost a full VM call per iteration: the
		-- loop head moved the iterator triple into a call window and CALLed it,
		-- which builds a whole frame - registers, boxes, varargs, micro stack,
		-- working set - for every key visited. Calling the iterator directly from
		-- the loop head keeps the same register layout without the frame, and the
		-- existing CJFALSE still tests the key, so no new jump target exists for
		-- the instruction shufflers to miss. The control handed to the next
		-- iteration is the key the iterator returned, not the loop variable, so the
		-- body cannot steer the iteration by assigning to it.
		-- The loop variables are written by the opcode itself rather than copied
		-- out of a result window afterwards, which takes two instructions per
		-- iteration out of every pairs/ipairs loop.
		BodyStart = Protocol:GetInstructionCount()
		Protocol:Emit(Opcodes.FORNEXT, BaseVal, ControlSlots[1], ControlSlots[2] or BaseVal + 4)
		JumpExit = Protocol:Emit(Opcodes.CJFALSE, BaseVal + 2, 0, 0)
	else
		local CallSite = BaseVal + 3
		BodyStart = Protocol:GetInstructionCount()
		Protocol:Emit(Opcodes.MOVE, CallSite, BaseVal)
		Protocol:Emit(Opcodes.MOVE, CallSite + 1, BaseVal + 1)
		Protocol:Emit(Opcodes.MOVE, CallSite + 2, BaseVal + 2)
		Protocol:Emit(Opcodes.CALL, CallSite, 2, VariableCount)
		for Index = 1, VariableCount do
			Protocol:Emit(Opcodes.MOVE, ControlSlots[Index], CallSite + Index - 1)
		end
		JumpExit = Protocol:Emit(Opcodes.CJFALSE, ControlSlots[1], 0, 0)
		Protocol:Emit(Opcodes.MOVE, BaseVal + 2, ControlSlots[1])
	end
	local BodyScope, FirstSlot = OpenScope(ScopeData)
	self:CompileStatements(Protocol, BodyScope, ExpressionNode.body)
	PatchLoopContinues(Protocol)
	CloseScope(Protocol, BodyScope, FirstSlot)
	Protocol:Emit(Opcodes.JUMP, 0, BodyStart, 0)
	PatchLoopBreaks(Protocol, JumpExit)
end

function Compiler:CompileFunctionDecl(Protocol: table, ScopeData: table, ExpressionNode: table)
	local SubProtocol = self:NewProtocol(Protocol, ScopeData)
	local Identifier = ExpressionNode.identifier
	if not ExpressionNode.isLocal and Identifier then
		if Identifier.type == "MemberExpression" then
			self:CompileFunctionBody(SubProtocol, ExpressionNode)
			local NodeType = ScopeData:Allocate(1)
			Protocol:Emit(Opcodes.CLOSURE, NodeType, SubProtocol.Index)
			local BaseRegister = self:CompileExpression(Protocol, ScopeData, Identifier.base, ScopeData:Allocate(1))
			-- dot and colon method declarations both register the same string key
			Protocol:Emit(Opcodes.SETFIELD, BaseRegister, NodeType, Protocol:AddString(Identifier.identifier.name))
			ScopeData.NextSlot = ScopeData.NextSlot - 1
		elseif Identifier.isLocal then
			-- A forward declaration such as `local Name` followed by
			-- `function Name()` is an assignment to that local: declaring a second
			-- binding here would leave the forward-declared name nil, and the body
			-- that captured it would call nil.
			local TargetKind, ElementIndex = self:Resolve(Protocol, ScopeData, Identifier.name)
			self:CompileFunctionBody(SubProtocol, ExpressionNode)
			if TargetKind == "local" then
				Protocol:Emit(Opcodes.CLOSURE, ElementIndex, SubProtocol.Index)
			elseif TargetKind == "upval" then
				local NodeType = ScopeData:Allocate(1)
				Protocol:Emit(Opcodes.CLOSURE, NodeType, SubProtocol.Index)
				Protocol:Emit(Opcodes.SETUPVAL, NodeType, ElementIndex)
				ScopeData.NextSlot = ScopeData.NextSlot - 1
			else
				local NodeType = ScopeData:Allocate(1)
				Protocol:Emit(Opcodes.CLOSURE, NodeType, SubProtocol.Index)
				Protocol:Emit(Opcodes.SETGLOBAL, NodeType, Protocol:AddString(Identifier.name))
				ScopeData.NextSlot = ScopeData.NextSlot - 1
			end
		else
			self:CompileFunctionBody(SubProtocol, ExpressionNode)
			local NodeType = ScopeData:Allocate(1)
			Protocol:Emit(Opcodes.CLOSURE, NodeType, SubProtocol.Index)
			Protocol:Emit(Opcodes.SETGLOBAL, NodeType, Protocol:AddString(Identifier.name))
			ScopeData.NextSlot = ScopeData.NextSlot - 1
		end
	else
		local Name = Identifier and Identifier.name or "_Anonymous"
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

    -- A fake instruction costs a full dispatch every time it is reached, so in a
    -- loop body it is charged once per iteration. Mark the ranges covered by
    -- backward jumps (every loop body) and concentrate the noise in the
    -- straight-line code instead, which is also where a decompiler reads it.
    local LoopDepthDelta = {}
    for InstructionIndex = 1, OriginalLen do
        local Instruction = Code[InstructionIndex]
        local OpcodeId = Instruction[1]
        if OpcodeId == Opcodes.JUMP or OpcodeId == Opcodes.CJTRUE or OpcodeId == Opcodes.CJFALSE then
            local Target = Instruction[3]
            if Target >= 1 and Target <= InstructionIndex then
                LoopDepthDelta[Target] = (LoopDepthDelta[Target] or 0) + 1
                LoopDepthDelta[InstructionIndex + 1] = (LoopDepthDelta[InstructionIndex + 1] or 0) - 1
            end
        end
    end
    local LoopDepth, InsideLoop = 0, {}
    for InstructionIndex = 1, OriginalLen do
        LoopDepth = LoopDepth + (LoopDepthDelta[InstructionIndex] or 0)
        if LoopDepth > 0 then
            InsideLoop[InstructionIndex] = true
        end
    end

    local ColdInjectionChance = (self.VmSecurity.ScaleTemplate or 2) * 2
    if ColdInjectionChance > 10 then
        ColdInjectionChance = 10
    end

    local NewPosition, OldPosition = 0, 0
    while OldPosition < OriginalLen do
        OldPosition = OldPosition + 1
        NewPosition = NewPosition + 1
        OldToNew[OldPosition] = NewPosition
		local InjectionChance = InsideLoop[OldPosition] and 0 or ColdInjectionChance
		if #FakeOpcodeIds > 0 and InjectionChance > 0 and math_random(1, 10) <= InjectionChance then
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

-- Route every call opcode through a chain of CallJumpRounds JUMP instructions before it
-- executes: the call site is replaced in place by a JUMP into a trampoline chain appended
-- past the final RETURN, which hops through the remaining jumps, runs the call, then jumps
-- back to the instruction after the original site. Original instruction positions are kept
-- 1:1 so existing jump targets stay valid.
function Compiler:TrampolineCalls(Protocol: table)
	if self.CompileOptions.PerformanceMode then
		return
	end
	local JumpRounds = self.VmSecurity and self.VmSecurity.CallJumpRounds or 0
	if JumpRounds <= 0 then
		return
	end
	local CallOpcodeIds = {
		[Opcodes.CALL] = true,
		[Opcodes.SUPER_GETGLOBAL_CALL] = true,
		[Opcodes.SUPER_GETFIELD_CALL] = true,
	}
	local Code = Protocol.Code
	local OriginalLength = #Code
	local CallSites = {}
	for InstructionIndex = 1, OriginalLength do
		if CallOpcodeIds[Code[InstructionIndex][1]] then
			table_insert(CallSites, InstructionIndex)
		end
	end
	if #CallSites == 0 then
		return
	end
	local NewCode = table_create(OriginalLength + #CallSites * (JumpRounds + 1))
	for InstructionIndex = 1, OriginalLength do
		NewCode[InstructionIndex] = Code[InstructionIndex]
	end
	local TrampolinePosition = OriginalLength
	for _, CallSite in next, CallSites do
		local CallInstruction = NewCode[CallSite]
		local FirstTrampoline = TrampolinePosition + 1
		NewCode[CallSite] = { Opcodes.JUMP, 0, FirstTrampoline, 0 }
		for _ = 2, JumpRounds do
			TrampolinePosition = TrampolinePosition + 1
			NewCode[TrampolinePosition] = { Opcodes.JUMP, 0, TrampolinePosition + 1, 0 }
		end
		TrampolinePosition = TrampolinePosition + 1
		NewCode[TrampolinePosition] = CallInstruction
		TrampolinePosition = TrampolinePosition + 1
		NewCode[TrampolinePosition] = { Opcodes.JUMP, 0, CallSite + 1, 0 }
	end
	Protocol.Code = NewCode
end

return Compiler
