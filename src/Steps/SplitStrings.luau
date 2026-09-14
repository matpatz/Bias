local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")
local Parser = ModuleHandler:GetModule("Parser")

local SplitStrings = StepHandler:AddStep("SplitStrings")

local math_floor = math.floor
local math_random = math.random
local math_max = math.max
local string_sub = string.sub
local table_insert = table.insert

local Alphabet = _G.ALPHABET

local MinChunkLength = 2
local MinChunkPercentage = 10
local MaxChunkPercentage = 20

local function is_node(Value: any): boolean
	return type(Value) == "table" and type(Value.type) == "string"
end

local function walk_collect(Node: table, Collector: {table}, Parent: table?, ParentKey: any)
	if type(Node) ~= "table" then
		return
	end

	for Index = 1, #Node do
		local Child = Node[Index]
		if is_node(Child) then
			if Child.type == "StringLiteral" then
				Collector[#Collector + 1] = { Node = Child, Key = Index, Parent = Node }
			end
			walk_collect(Child, Collector, Node, Index)
		elseif type(Child) == "table" then
			walk_collect(Child, Collector, Node, Index)
		end
	end

	for Field, Value in next, Node do
		if type(Field) == "string" then
			if is_node(Value) then
				if Value.type == "StringLiteral" then
					Collector[#Collector + 1] = { Node = Value, Key = Field, Parent = Node }
				end
				walk_collect(Value, Collector, Node, Field)
			elseif type(Value) == "table" then
				walk_collect(Value, Collector, Node, Field)
			end
		end
	end
end

local DecoderNames = {
	Decode85 = true,
	DecodeStrings = true,
	DecodeCode = true,
	DecodeNumbers = true,
}

local function is_protected(Entry: table): boolean
	local Parent = Entry.Parent
	if not Parent then
		return false
	end

	if Parent.type == "MapValue" and Entry.Key == "key" then
		return true
	end

	if Parent.type == "CallExpression" then
		local Base = Parent.base
		if Base and Base.type == "Identifier" then
			if DecoderNames[Base.name] then
				return true
			end
		end
		if Base and Base.type == "MemberExpression" then
			return true
		end
	end

	if Parent.type == "StringCallExpression" or Parent.type == "MemberCallExpression" then
		return true
	end

	return false
end

local function make_decode_call(ShuffledChunks: {string}, ShuffleOrder: {number}): table
	local Fields = {}
	local Count = #ShuffleOrder

	for Index = 1, Count do
		Fields[Index] = {
			type = "TableValue",
			value = {
				type = "NumericLiteral",
				value = ShuffleOrder[Index],
				raw = tostring(ShuffleOrder[Index]),
			},
		}
	end

	for Index = 1, Count do
		Fields[Count + Index] = {
			type = "TableValue",
			value = {
				type = "StringLiteral",
				value = ShuffledChunks[Index],
				raw = '"' .. ShuffledChunks[Index] .. '"',
			},
		}
	end

	return {
		type = "CallExpression",
		base = { type = "Identifier", name = "DecodeChunked", isLocal = true },
		arguments = {
			{
				type = "TableConstructorExpression",
				fields = Fields,
			},
		},
	}
end

local DecoderSource = [=[
local function DecodeChunked(T)
	local Half = #T / 2
	local Result = {}
	for Index = 1, Half do
		Result[Index] = T[Half + T[Index]]
	end
	return table.concat(Result)
end
]=]

function SplitStrings:apply(ast: table, pipeline: table): table
	local Collected = {}
	walk_collect(ast, Collected, nil, nil)

	local Eligible = {}
	for _, Entry in next, Collected do
		local Value = Entry.Node.value
		if Value and #Value >= 3 and Value ~= Alphabet and not is_protected(Entry) then
			Eligible[#Eligible + 1] = Entry
		end
	end

	if #Eligible == 0 then
		return ast
	end

	for _, Entry in next, Eligible do
		local Value = Entry.Node.value

		local Chunks = {}
		local StringLength = #Value
		local Position = 1
		while Position <= StringLength do
			local Remaining = StringLength - Position + 1
			local ChunkLength = math_max(MinChunkLength, math_floor(StringLength * math_random(MinChunkPercentage, MaxChunkPercentage) / 100))
			if Remaining <= ChunkLength then
				Chunks[#Chunks + 1] = string_sub(Value, Position)
				break
			end
			Chunks[#Chunks + 1] = string_sub(Value, Position, Position + ChunkLength - 1)
			Position = Position + ChunkLength
		end

		if #Chunks < 2 then
			continue
		end

		local ShuffleOrder = {}
		for Index = 1, #Chunks do
			ShuffleOrder[Index] = Index
		end

		for Index = #Chunks, 2, -1 do
			local SwapWith = math_random(1, Index)
			ShuffleOrder[Index], ShuffleOrder[SwapWith] = ShuffleOrder[SwapWith], ShuffleOrder[Index]
		end

		local ShuffledChunks = {}
		for Index = 1, #Chunks do
			ShuffledChunks[ShuffleOrder[Index]] = Chunks[Index]
		end

		local Replacement = make_decode_call(ShuffledChunks, ShuffleOrder)
		for Key in next, Entry.Node do
			Entry.Node[Key] = nil
		end
		for Key, Value in next, Replacement do
			Entry.Node[Key] = Value
		end
	end

	local DecoderAst = Parser:Parse(DecoderSource)

	for _, Global in next, DecoderAst.globals do
		local Found = false
		for _, Existing in next, ast.globals do
			if Existing.name == Global.name then
				Found = true
				break
			end
		end
		if not Found then
			table_insert(ast.globals, Global)
		end
	end

	for Index = #DecoderAst.body, 1, -1 do
		table_insert(ast.body, 1, DecoderAst.body[Index])
	end

	return ast
end

return SplitStrings
