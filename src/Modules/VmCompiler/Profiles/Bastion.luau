local ModuleHandler = require("../../ModuleHandler")

local Bastion = {}

local math_random = math.random

Bastion.Name = "Bastion"

-- Resolved lazily so the profile can be required before the modules it points at
-- without depending on require order.
function Bastion.GetRuntime(): table
	return require("../Runtime/Bastion")
end

function Bastion.GetSerializer(): table
	return require("../Serialize/Bastion")
end

-- Every hardening switch Bastion can afford is a number it reads off the security
-- level, so a user who picks a stricter level gets a stricter VM. The profile only
-- decides what those numbers mean; the orchestrator does the work they describe.
function Bastion.Plan(VmSecurity: table): table
	return {
		OpcodeAliasCount = math.clamp(math.floor(tonumber(VmSecurity.OpcodeAliasCount) or 2), 0, 4),
		FakeInstructionCount = math.max(0, math.floor(tonumber(VmSecurity.FakeInstructionCount) or 5)),
		EncryptBytecode = VmSecurity.EncryptBytecode == true,
	}
end

-- Stack mode and bucket dispatch are two build-level coins: which of the two
-- register forms the handlers use, and how many buckets the dispatcher splits the
-- handler table across. Both are decided once, before any handler is generated.
function Bastion.Prepare(CompilerInstance: table): ()
	CompilerInstance.StackMode = math_random(1, 2) == 1
	CompilerInstance.DispatcherBuckets = CompilerInstance.VmSecurity.DispatcherBuckets or 4
end

-- Calls are routed through a chain of jumps, and decoy instructions are woven
-- into straight-line code, both after the bytecode exists.
function Bastion.AfterCompile(CompilerInstance: table): ()
	local ProtoCount = CompilerInstance.NextProto
	if CompilerInstance.VmSecurity.CallJumpRounds > 0 then
		for ProtoIndex = 0, ProtoCount - 1 do
			CompilerInstance:TrampolineCalls(CompilerInstance.Protos[ProtoIndex])
		end
	end
end

function Bastion.InjectNoise(CompilerInstance: table): ()
	for ProtoIndex = 0, CompilerInstance.NextProto - 1 do
		CompilerInstance:InjectFakeInstructions(CompilerInstance.Protos[ProtoIndex])
	end
end

-- The micro opcode stream and the micro stack are Bastion's alternative encodings
-- for an arithmetic expression: the operands travel through the frame instead of
-- through registers, so the operation never appears as a single obvious opcode.
function Bastion.EmitBinary(CompilerInstance: table, Protocol: table, Operator: string, Destination: number, LeftRegister: number, RightRegister: number): number
	local Opcodes = ModuleHandler:GetModule("Opcodes")
	local Roll = math_random(1, 3)
	local MicroOpcode = Opcodes["IMPL_" .. Operator]
	local MicroStackOpcode = Opcodes[Operator == "CONCAT" and "MOS_CAT" or ("MOS_" .. Operator)]
	local MicroStackEnabled = CompilerInstance.VmSecurity.MicroOpcodeStream == true
	if MicroOpcode ~= nil and Roll == 1 then
		Protocol:Emit(Opcodes.LOAD_TMP, 0, LeftRegister)
		Protocol:Emit(MicroOpcode, 0, 0, RightRegister)
		Protocol:Emit(Opcodes.STORE_TMP, Destination)
	elseif MicroStackOpcode ~= nil and MicroStackEnabled and Roll == 2 then
		Protocol:Emit(Opcodes.MOS_LOAD, LeftRegister)
		Protocol:Emit(Opcodes.MOS_LOAD, RightRegister)
		Protocol:Emit(MicroStackOpcode)
		Protocol:Emit(Opcodes.MOS_STORE, Destination)
	else
		Protocol:Emit(Opcodes[Operator], Destination, LeftRegister, RightRegister)
	end
	return Destination
end

function Bastion.EmitUnary(CompilerInstance: table, Protocol: table, Operator: string, Destination: number, ArgumentRegister: number): number
	local Opcodes = ModuleHandler:GetModule("Opcodes")
	local Roll = math_random(1, 3)
	local MicroOpcode = Opcodes["IMPL_" .. Operator]
	local MicroStackOpcode = Opcodes["MOS_" .. Operator]
	local MicroStackEnabled = CompilerInstance.VmSecurity.MicroOpcodeStream == true
	if MicroOpcode ~= nil and Roll == 1 then
		Protocol:Emit(Opcodes.LOAD_TMP, 0, ArgumentRegister)
		Protocol:Emit(MicroOpcode, 0)
		Protocol:Emit(Opcodes.STORE_TMP, Destination)
	elseif MicroStackOpcode ~= nil and MicroStackEnabled and Roll == 2 then
		Protocol:Emit(Opcodes.MOS_LOAD, ArgumentRegister)
		Protocol:Emit(MicroStackOpcode)
		Protocol:Emit(Opcodes.MOS_STORE, Destination)
	else
		Protocol:Emit(Opcodes[Operator], Destination, ArgumentRegister)
	end
	return Destination
end

-- Both ciphers live in Payload because the payload format is shared; which one is
-- used is the profile's choice.
Bastion.PayloadCipher = {
	Protect = function(Plain: string, PayloadKey: number, Parameters: table): string
		return ModuleHandler:GetModule("Payload").Protect(Plain, PayloadKey, Parameters)
	end,
	Integrity = function(Plain: string, Parameters: table): number
		return ModuleHandler:GetModule("Payload").ComputeIntegrityHash(Plain, Parameters)
	end,
}

function Bastion.EnvironmentChecks(): string
	return ModuleHandler:GetModule("VmRuntimeShared").GenerateEnvironmentChecks()
end

return Bastion
