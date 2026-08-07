local a = VTX_LINE()
local b = VTX_OBFUSCATED()
print(a)
print(b)

if VTX_OBFUSCATED then -- function + bool
	print("dead code elim works")
else
	print("this should never run")
end

if not VTX_OBFUSCATED then
	print("this should never run either")
end

--! @VTX_OMIT
local function omitFn()
	print("omit works")
end
omitFn()

--! @VTX_VM
local function vmFn()
	print("vm works")
end
vmFn()

--! @VTX_CFF
local function cffFn()
	print("cff works")
end
cffFn()

--! @VTX_OMIT_CFF
local function omitCffFn()
	print("omit cff works")
end
omitCffFn()

--! @VTX_NO_VIRTUALIZE
local function noVirtFn()
	print("no virt works")
end
noVirtFn()

print(VTX_ENCSTR("encstr works"))
print(VTX_ENC_STR("encstr works"))
print(VTX_ENCNUM(12345))
print(VTX_COMPRESS("compress works"))
