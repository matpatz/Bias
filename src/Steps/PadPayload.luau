local ModuleHandler = require("../Modules/ModuleHandler")
local StepHandler = ModuleHandler:GetModule("StepHandler")

local PadPayload = StepHandler:AddStep("PadPayload")
local math_random = math.random
local table_insert = table.insert

local function dummy_if(): table
    local RandomValue = math_random(1, 1000)
    return {
        type = "IfStatement",
        clauses = {
            {
                type = "IfClause",
                condition = {
                    type = "BinaryExpression",
                    operator = "==",
                    left = { type = "Identifier", name = "Globals", isLocal = true },
                    right = { type = "BooleanLiteral", value = true, raw = "true" }
                },
                body = {
                    {
                        type = "LocalStatement",
                        variables = { { type = "Identifier", name = "pad" .. RandomValue, isLocal = true } },
                        init = { { type = "NumericLiteral", value = RandomValue, raw = tostring(RandomValue) } }
                    }
                }
            }
        }
    }
end

local function collect_blocks(Node: any, Blocks: {table})
    if type(Node) ~= "table" then
    	return
    end
    if Node.type == "Chunk" or Node.type == "DoStatement" or Node.type == "WhileStatement" or Node.type == "RepeatStatement" or Node.type == "FunctionDeclaration" then
        if Node.body and type(Node.body) == "table" then
            table_insert(Blocks, Node.body)
        end
    elseif Node.type == "IfStatement" then
        for _, Clause in next, Node.clauses or {} do
            if Clause.body and type(Clause.body) == "table" then
                table_insert(Blocks, Clause.body)
            end
        end
    end
    for Index = 1, #Node do
        local Child = Node[Index]
        if type(Child) == "table" then
            collect_blocks(Child, Blocks)
        end
    end
end

function PadPayload:apply(ast: table, pipeline: table): table
    if pipeline.Config.Steps.PadPayload == nil or not pipeline.Config.Steps.PadPayload.Enabled then
    	return ast
    end

    local Blocks = {}
    collect_blocks(ast, Blocks)
    
    if #Blocks == 0 then
        table_insert(Blocks, ast.body)
    end
    
    local Count = pipeline.Config.Steps.PadPayload.Count or 10
    
    for Index = 1, Count do
        local TargetBlock = Blocks[math_random(1, #Blocks)]
        local InsertIndex = math_random(1, #TargetBlock + 1)
        table_insert(TargetBlock, InsertIndex, dummy_if())
    end

    return ast
end

return PadPayload
