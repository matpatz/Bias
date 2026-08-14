local ModuleHandler = require("../ModuleHandler")
local Scope = ModuleHandler:AddModule("Scope")
Scope.__index = Scope

function Scope.New(ParentScope: Scope?, FunctionProto: table?): Scope
	if FunctionProto == nil and ParentScope then
		FunctionProto = ParentScope.Func
	end
	return setmetatable({
		Parent = ParentScope,
		Func  = FunctionProto,       -- proto this scope belongs to
		Locals = {},
		NextSlot = ParentScope and ParentScope.NextSlot or 1,
	}, Scope)
end

function Scope:Allocate(Amount: number): number
	local StatementNode = self.NextSlot
	self.NextSlot = self.NextSlot + Amount
	return StatementNode
end

function Scope:Declare(Name: string): number
	local StatementNode = self:Allocate(1)
	self.Locals[Name] = StatementNode
	return StatementNode
end

-- Walk scopes to locate a local binding. Returns (slot, ownerScope).
function Scope:GetLocal(Name: string): (number?, Scope?)
	local StatementNode = self
	while StatementNode do
		if StatementNode.Locals[Name] then
			return StatementNode.Locals[Name], StatementNode
		end
		StatementNode = StatementNode.Parent
	end
	return nil, nil
end

-- Register an upvalue on the nearest function scope. Returns upval index in that func scope.
function Scope:RegisterUpvalue(Name: string): number
	local FunctionScope = self
	while not FunctionScope.Upvalues do 
		FunctionScope = FunctionScope.Parent 
	end

	if FunctionScope.Upvalues[Name] then 
		return FunctionScope.Upvalues[Name] 
	end

	local ElementIndex = #FunctionScope.UpvalueList + 1
	FunctionScope.Upvalues[Name] = ElementIndex
	FunctionScope.UpvalueList[ElementIndex] = Name

	return ElementIndex
end

return Scope
