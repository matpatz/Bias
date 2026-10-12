local ModuleHandler = require("../ModuleHandler")
local Proto = ModuleHandler:AddModule("Proto")
Proto.__index = Proto
local math_random = math.random

function Proto.New(Index: number): Proto
	local self = setmetatable({
		Index = Index,
		Subprotos = {},
		Code = {},
		Numbers = {},
		NumberIndex = {},
		Strings = {},
		StringIndex = {},
		UpvalueReferences = {},     -- {Kind, Idx}, one per upvalue (1..N)
		BoxedSlots = {},            -- frame slots whose upvalue box must be closed
		NumParams = 0,
		IsVararg = false,
		Scope = nil,    -- top scope of this function, set after creation
		Breaks = {},
		Continues = {},
		-- The low byte is the string-pool XOR key. Generating it non-zero keeps the
		-- encoder and both runtimes in agreement: a zero low byte used to make the
		-- encoder splice in 1 while the performance runtime decoded with no XOR at
		-- all, which corrupted every string in that proto's pool.
		StringKey = math_random(1, 8388607) * 256 + math_random(1, 255),
		OpcodeKey = math_random(1, 2147483647),
	}, Proto)
	return self
end

function Proto:AddNumber(Value: number): number
	local Existing = self.NumberIndex[Value]
	if Existing then
		return Existing
	end
	local Index = #self.Numbers + 1
	self.Numbers[Index] = Value
	self.NumberIndex[Value] = Index
	return Index
end

function Proto:AddString(Value: string): number
	local Existing = self.StringIndex[Value]
	if Existing then
		return Existing
	end
	local Index = #self.Strings + 1
	self.Strings[Index] = Value
	self.StringIndex[Value] = Index
	return Index
end

-- Emit instruction; return its instruction-index (for backpatch).
function Proto:Emit(OpcodeIndex: number, OperandA: number?, OperandB: number?, OperandC: number?): number
	local Amount = #self.Code
	self.Code[Amount + 1] = { OpcodeIndex, OperandA or 0, OperandB or 0, OperandC or 0 }
	return Amount + 1
end

-- Patch the jump target (stored in operand B, field 3).
function Proto:PatchJump(At: number, Target: number)
	self.Code[At][3] = Target
end

function Proto:GetInstructionCount()
	return #self.Code + 1
end

-- Highest register used (for VM register table sizing; informational).
function Proto:GetLocalCount()
	return self.Scope.NextSlot - 1
end

return Proto
