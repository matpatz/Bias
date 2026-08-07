local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local AddVararg = StepHandler:AddStep("AddVararg")

local function IsFunctionNode(Node: table): boolean
	return Node.type == "FunctionDeclaration" or Node.type == "FunctionExpression"
end

local function HasVararg(Parameters: table): boolean
	if #Parameters == 0 then
		return false
	end
	return Parameters[#Parameters].type == "VarargLiteral"
end

local function WalkAndInject(Node: table)
	if type(Node) ~= "table" then
		return
	end

	if IsFunctionNode(Node) and not HasVararg(Node.parameters) then
		Node.parameters[#Node.parameters + 1] = {
			type = "VarargLiteral",
			value = "...",
			raw = "...",
		}
	end

	for _, Child in next, Node do
		if type(Child) == "table" then
			WalkAndInject(Child)
		end
	end
end

function AddVararg:apply(ast: table): table
	WalkAndInject(ast)
	return ast
end

return AddVararg
