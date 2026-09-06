local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local AddVararg = StepHandler:AddStep("AddVararg")

local function is_function_node(Node: table): boolean
	return Node.type == "FunctionDeclaration" or Node.type == "FunctionExpression"
end

local function has_vararg(Parameters: table): boolean
	if #Parameters == 0 then
		return false
	end
	return Parameters[#Parameters].type == "VarargLiteral"
end

local function apply(Node: table)
	if type(Node) ~= "table" then
		return
	end

	if is_function_node(Node) and not has_vararg(Node.parameters) then
		Node.parameters[#Node.parameters + 1] = {
			type = "VarargLiteral",
			value = "...",
			raw = "...",
		}
	end

	for _, Child in next, Node do
		if type(Child) == "table" then
			apply(Child)
		end
	end
end

function AddVararg:apply(ast: table): table
	apply(ast)
	return ast
end

return AddVararg
