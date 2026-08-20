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

local omitFn = OMIT(function()
	print("omit works")
end)
omitFn()

local vmFn = VM(function()
	print("vm works")
end)
vmFn()

local cffFn = CFF(function()
	print("cff works")
end)
cffFn()

local omitCffFn = OMIT_CFF(function()
	print("omit cff works")
end)
omitCffFn()

local noVirtFn = NO_VIRTUALIZE(function()
	print("no virt works")
end)
noVirtFn()

print(ENCSTR("encstr works"))
print(ENC_STR("encstr works"))
print(ENCNUM(12345))
print(COMPRESS("compress works"))
