local ModuleHandler = require("../ModuleHandler")
local Opcodes = ModuleHandler:AddModule("Opcodes")

-- Opcode set. Every instruction is 4 ints: {op, A, B, C}.
-- Operand semantics (matched by runtime below):
--   MOVE A B:         R[A] = R[B]
--   LOADNUM A K:      R[A] = Numbers[K]
--   LOADSTR A K:      R[A] = Strings[K]
--   LOADBOOL A B:     R[A] = (B ~= 0)
--   LOADNIL A:        R[A] = nil
--   GETGLOBAL A K:    R[A] = Env[Strings[K]]
--   SETGLOBAL A K:    Env[Strings[K]] = R[A]
--   GETUPVAL A U:     R[A] = Upvalues[U]
--   SETUPVAL A U:     Upvalues[U][1] = R[A]  (operands: U=B slot, A=A; values are boxed)
--   GETTABLE A B C:   R[A] = R[B][R[C]]
--   SETTABLE A B C:   R[A][R[C]] = R[B]
--   GETFIELD A B K:   R[A] = R[B][Strings[K]]
--   SETFIELD A B K:   R[A][Strings[K]] = R[B]   (B=value register, K=const idx in C)
--   NEWTABLE A:       R[A] = {}
--   FORITER A:        if type(R[A])=="table" and mt.__iter then R[A]=mt.__iter(R[A])
--   CALL A N R_:      callee=R[A]; args=R[A+1..A+N] (N<0 => expand all from A+1 while not nil);
--                     results into R[A..] (C<0 => multi fill; C>0 => C results)
--   RETURN A C:       return R[A..A+C-1] (C<0 => multi: from A while not nil)
--   JUMP T:           pc = T (absolute code index)
--   CJTRUE A T:       pc = T if R[A] truthy
--   CJFALSE A T:      pc = T if R[A] falsy
--   ADD/..LE A B C:   R[A] = R[B] <op> R[C]
--   UNM/NOT/LEN/BNOT A B: R[A] = <op> R[B]
--   CLOSURE A P:      R[A] = closure for sub-proto P
--   VARARG A C:       R[A..] = Varargs (C<0 => all)
--   SELF A B K:       R[A+1] = R[B]; R[A] = R[B][Strings[K]]
Opcodes.Standard = {
	"MOVE", "LOADNUM", "LOADSTR", "LOADBOOL", "LOADNIL",
	"GETGLOBAL", "SETGLOBAL", "GETUPVAL", "SETUPVAL",
	"GETTABLE", "SETTABLE", "GETFIELD", "SETFIELD",
	"NEWTABLE", "LISTFILL", "CALL", "RETURN", "JUMP", "CJTRUE", "CJFALSE",
	"FORITER", "FORNEXT",
	"ADD", "SUB", "MUL", "DIV", "IDIV", "MOD", "POW", "CONCAT",
	"EQ", "NE", "LT", "LE",
	"UNM", "BNOT", "NOT", "LEN",
	"CLOSURE", "CLOSEUPVALUES", "VARARG", "SELF", "CRASH",
	"LOAD_TMP", "STORE_TMP",
	"IMPL_ADD", "IMPL_SUB", "IMPL_MUL", "IMPL_DIV",
	"IMPL_MOD", "IMPL_POW", "IMPL_CONCAT",
	"IMPL_EQ", "IMPL_NE", "IMPL_LT", "IMPL_LE",
	"IMPL_UNM", "IMPL_NOT", "IMPL_BNOT", "IMPL_LEN",
	"FUSE_ADD_CONST", "FUSE_SUB_CONST", "FUSE_MUL_CONST", "FUSE_DIV_CONST",
	"FUSE_NOT_CONST", "FUSE_UNM_CONST",
	"SUPER_GETGLOBAL_CALL", "SUPER_GETFIELD_CALL",
	"MOS_LOAD", "MOS_LOAD_NUM", "MOS_STORE",
	"MOS_ADD", "MOS_SUB", "MOS_MUL", "MOS_DIV", "MOS_MOD", "MOS_POW", "MOS_CAT",
	"MOS_EQ", "MOS_NE", "MOS_LT", "MOS_LE",
	"MOS_UNM", "MOS_NOT", "MOS_BNOT", "MOS_LEN",
}

return Opcodes
