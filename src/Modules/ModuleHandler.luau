local ModuleHandler = {}

local Modules = {}

function ModuleHandler:AddModule(Name: string): {Name: string}
	local Module = { Name = Name }
	Modules[Name] = Module
	return Module
end

function ModuleHandler:GetModule(Name: string): table
	return Modules[Name]
end

function ModuleHandler:GetModules(): table
	return Modules
end

return ModuleHandler
