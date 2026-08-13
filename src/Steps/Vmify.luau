local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler, Parser, Config, Logger, VmCompiler =
	ModuleHandler:GetModule("StepHandler"), ModuleHandler:GetModule("Parser"), ModuleHandler:GetModule("Config"), ModuleHandler:GetModule("Logger"), ModuleHandler:GetModule("VmCompiler")

local Vmify = StepHandler:AddStep("Vmify")
local string_gmatch = string.gmatch
local table_insert = table.insert

local Renderer = require("../Modules/Ast/LuauRenderer")

Vmify.InjectedStatements = {}

local function IsNode(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function BuildMacroRegistry(Pipeline: table): ({[string]: boolean}, {[string]: boolean})
	local MacroList = Pipeline.Config.DeveloperSettings.Macros.MacroList
	local Available = {}

	for Name in next, MacroList do
		Available[Name] = true
	end
	Pipeline.Macros.Available = Available

	local Used = {}

	-- The Macros step (runs before Vmify) has already expanded the `--! @*`
	-- markers and removed them from the comment list, so MacroMetadata is now the
	-- source of truth for which macros are actually used.
	for _Node, Meta in next, Pipeline.MacroMetadata or {} do
		for Name in next, Meta do
			Used[Name] = true
		end
	end

	-- Backward-compat: also scan any remaining comments for @Name markers.
	local Comments = Pipeline.Ast and Pipeline.Ast.comments or {}
	for _, Comment in next, Comments do
		local Text = Comment.value or Comment.raw or ""
		for Name in string_gmatch(Text, "@([%w_]+)") do
			if Available[Name] then
				Used[Name] = true
			end
		end
	end

	Pipeline.Macros.Used = Used
	return Available, Used
end

function Vmify:inject(Code: string, Last: boolean?)
	if Code == nil or Code == "" then
		return
	end

	local Parsed = Parser:Parse(Code)
	local Body = Parsed.body
	local Target = self.InjectedStatements

	if Last then
		for _, Statement in next, Body do
			table_insert(Target, Statement)
		end
	else
		local Offset = 1
		for _, Statement in next, Body do
			table_insert(Target, Offset, Statement)
			Offset = Offset + 1
		end
	end
end

function Vmify:apply(ast: table, Pipeline: table): table
	Pipeline.Ast = ast
	BuildMacroRegistry(Pipeline)

	-- Extract NO_VIRTUALIZE / OMIT_VM functions from the AST before VM compilation.
	-- They will be injected as native Lua after the VM output so they run outside
	-- the VM while remaining callable from within via GETGLOBAL.
	local NativeSources = {}
	local function ExtractNativeFunctions(Node: table, Parent: table?, Key: any)
		if not IsNode(Node) then
			return
		end
		if Node.type == "FunctionDeclaration" and Node.MacroMetadata and (Node.MacroMetadata.NO_VIRTUALIZE or Node.MacroMetadata.OMIT_VM) then
			local Name = Node.identifier and Node.identifier.name
			if Name then
				-- Clone the function node, strip isLocal and identifier so it renders
				-- as an anonymous function expression for the global assignment.
				local ClonedNode = {}
				for K, V in next, Node do
					if K == "isLocal" then
						ClonedNode[K] = false
					elseif K ~= "identifier" then
						ClonedNode[K] = V
					end
				end
				local RenderedSource = Renderer.renderMinified({
					body = { {
						type = "AssignmentStatement",
						variables = { { type = "Identifier", name = Name, isLocal = false } },
						init = { ClonedNode },
					} },
					globals = { { name = Name } },
					comments = {},
				})
				NativeSources[#NativeSources + 1] = RenderedSource
				-- Replace with a no-op stub that just declares the name as nil to satisfy the parser
				if Parent and Key then
					Parent[Key] = {
						type = "DoStatement",
						body = {},
					}
				end
				return
			end
		end
		for Index = 1, #Node do
			local Child = Node[Index]
			if IsNode(Child) then
				ExtractNativeFunctions(Child, Node, Index)
			elseif type(Child) == "table" then
				for SubIndex, SubChild in next, Child do
					if IsNode(SubChild) then
						ExtractNativeFunctions(SubChild, Child, SubIndex)
					end
				end
			end
		end
		for Field, Value in next, Node do
			if type(Field) == "string" then
				if IsNode(Value) then
					ExtractNativeFunctions(Value, Node, Field)
				elseif type(Value) == "table" then
					for SubIndex, SubChild in next, Value do
						if IsNode(SubChild) then
							ExtractNativeFunctions(SubChild, Value, SubIndex)
						end
					end
				end
			end
		end
	end
	for Index, Statement in next, ast.body do
		ExtractNativeFunctions(Statement, ast.body, Index)
	end

	if #self.InjectedStatements > 0 then
		local NewBody = {}

		for _, Statement in next, self.InjectedStatements do
			table_insert(NewBody, Statement)
		end

		for _, Statement in next, ast.body do
			table_insert(NewBody, Statement)
		end

		ast.body = NewBody
		self.InjectedStatements = {}
	end

	if Pipeline.Config.Debug.TempFiles then
		pcall(function()
			local FileSystem, Serde = require("@lune/fs"), require("@lune/serde")
			FileSystem.writeFile("src/Temp/TempVmifyAst.json", Serde.encode("json", ast, true))
		end)
	end

	local OutputSource = VmCompiler.CompileChunk(ast, Pipeline.MacroMetadata, Pipeline.Config.Compiler)

	-- Inject native (non-VM) functions before the VM runtime so they are set as
	-- globals before the VM captures RealEnv and can be called via GETGLOBAL.
	if #NativeSources > 0 then
		OutputSource = table.concat(NativeSources, "\n") .. "\n" .. OutputSource
	end

	if Pipeline.Config.Debug.TempFiles then
		pcall(function()
			require("@lune/fs").writeFile("src/Temp/CrashOutput.luau", OutputSource)
		end)
	end

	local NewAst = Parser:Parse(OutputSource)

	-- Signal that the VM runtime has replaced the AST body so ProxifyLocals
	-- can skip it (its locals are already obfuscated by the VM compiler).
	Pipeline.__vmRuntimeApplied = true

	ast.body = NewAst.body
	ast.globals = NewAst.globals

	if ast.comments then
		for _, Comment in next, NewAst.comments or {} do
			table_insert(ast.comments, Comment)
		end
	else
		ast.comments = NewAst.comments
	end

	return ast
end

return Vmify
