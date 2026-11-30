local ModuleHandler = require("../../ModuleHandler")

local Fox = {}

local Payload = ModuleHandler:GetModule("Payload")

Fox.Name = "Fox"

-- Resolved lazily so the profile can be required before the modules it points at
-- without depending on require order.
function Fox.GetRuntime(): table
	return require("../Runtime/Fox")
end

function Fox.GetSerializer(): table
	return require("../Serialize/Fox")
end

-- Fox pays for none of the hardening: no opcode aliases, no decoy instructions and
-- no bytecode cipher. That is the whole point of the mode, so it is code, not a
-- config value a caller can dial back on.
function Fox.Plan(): table
	return {
		OpcodeAliasCount = 0,
		FakeInstructionCount = 0,
		EncryptBytecode = false,
	}
end

function Fox.Prepare(CompilerInstance: table): ()
	CompilerInstance.StackMode = false
	CompilerInstance.DispatcherBuckets = 0
end

function Fox.AfterCompile(CompilerInstance: table): ()
end

function Fox.InjectNoise(CompilerInstance: table): ()
end

-- Arithmetic is always a single opcode: no micro opcode stream, no micro stack.
function Fox.EmitBinary(CompilerInstance: table, Protocol: table, Operator: string, Destination: number, LeftRegister: number, RightRegister: number): number
	local Opcodes = ModuleHandler:GetModule("Opcodes")
	Protocol:Emit(Opcodes[Operator], Destination, LeftRegister, RightRegister)
	return Destination
end

function Fox.EmitUnary(CompilerInstance: table, Protocol: table, Operator: string, Destination: number, ArgumentRegister: number): number
	local Opcodes = ModuleHandler:GetModule("Opcodes")
	Protocol:Emit(Opcodes[Operator], Destination, ArgumentRegister)
	return Destination
end

-- The payload is masked with the same 4-byte repeating key the constant pools use
-- instead of the per-byte keyed chain, and there is no integrity hash to verify:
-- a corrupted build fails when it decodes, not through a deliberate canary.
Fox.PayloadCipher = {
	Protect = function(Plain: string, PayloadKey: number): string
		return Payload.MaskBytes(Plain, PayloadKey)
	end,
}

return Fox
