local a = LINE()
local b = OBFUSCATED
print(a)
print(b)

if OBFUSCATED then -- function + bool
	print("dead code elim works")
else
	print("this should never run")
end

if not OBFUSCATED then
	print("this should never run either")
end

--! @OMIT
local function omitFn()
	print("omit works")
end
omitFn()

--! @VM
local function vmFn()
	print("vm works")
end
vmFn()

--! @CFF
local function cffFn()
	print("cff works")
end
cffFn()

--! @OMIT_CFF
local function omitCffFn()
	print("omit cff works")
end
omitCffFn()

--! @NO_VIRTUALIZE
local function noVirtFn()
	print("no virt works")
end
noVirtFn()

print(ENCSTR("encstr works"))
print(ENC_STR("encstr works"))
print(ENCNUM(12345))
print(COMPRESS("compress works"))
