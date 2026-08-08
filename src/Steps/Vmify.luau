local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler, Parser, Config, Logger, VmCompiler =
	ModuleHandler:GetModule("StepHandler"), ModuleHandler:GetModule("Parser"), ModuleHandler:GetModule("Config"), ModuleHandler:GetModule("Logger"), ModuleHandler:GetModule("VmCompiler")

local Vmify = StepHandler:AddStep("Vmify")

Vmify.InjectedStatements = {}

local function BuildMacroRegistry(Pipeline: table): ({[string]: boolean}, {[string]: boolean})
	local MacroList = Pipeline.Config.DeveloperSettings.Macros.MacroList
	local Available = {}

	for Name in next, MacroList do
		Available[Name] = true
	end
	Pipeline.Macros.Available = Available

	local Used = {}

	-- The Macros step (runs before Vmify) has already expanded the `--! @VTX_*`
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
		for Name in string.gmatch(Text, "@([%w_]+)") do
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
			table.insert(Target, Statement)
		end
	else
		local Offset = 1
		for _, Statement in next, Body do
			table.insert(Target, Offset, Statement)
			Offset = Offset + 1
		end
	end
end

function Vmify:apply(ast: table, Pipeline: table): table
	Pipeline.Ast = ast
	BuildMacroRegistry(Pipeline)

	if #self.InjectedStatements > 0 then
		local NewBody = {}

		for _, Statement in next, self.InjectedStatements do
			table.insert(NewBody, Statement)
		end

		for _, Statement in next, ast.body do
			table.insert(NewBody, Statement)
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

	local OutputSource = VmCompiler.CompileChunk(ast)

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
			table.insert(ast.comments, Comment)
		end
	else
		ast.comments = NewAst.comments
	end

	return ast
end

return Vmify
