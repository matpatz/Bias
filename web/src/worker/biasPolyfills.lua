-- Luau stdlib + lune shims for Lua 5.4 (wasmoon) so the bundled Bias obfuscator can run
-- bit32 polyfill (wasmoon's Lua 5.4 may not ship it; built on native bitwise ops).
-- Operands are coerced into the SIGNED 32-bit range first because fengari
-- (Lua 5.3) refuses to convert integer-valued floats >= 2^31 to integers in
-- bitwise ops; wrapping results back to unsigned keeps values identical to
-- what wasmoon (5.4) produced, so client output is unchanged.
if not bit32 then
	local function toSigned(N)
		N = N % 4294967296
		if N >= 2147483648 then N = N - 4294967296 end
		return N
	end
	local function toUnsigned(N) return N % 4294967296 end
	bit32 = {}
	bit32.band = function(A, B) return toUnsigned(toSigned(A) & toSigned(B)) end
	bit32.bor = function(A, B) return toUnsigned(toSigned(A) | toSigned(B)) end
	bit32.bxor = function(A, B) return toUnsigned(toSigned(A) ~ toSigned(B)) end
	bit32.bnot = function(A) return toUnsigned(~toSigned(A)) end
	bit32.btest = function(A, B) return (toSigned(A) & toSigned(B)) ~= 0 end
	bit32.lshift = function(A, N) return toUnsigned(toSigned(A) << N) end
	-- Luau's rshift is logical; Lua 5.4's >> sign-extends negative integers.
	bit32.rshift = function(A, N) return math.floor(toUnsigned(A) / (2 ^ N)) end
	bit32.arshift = function(A, N) return toUnsigned(toSigned(A) >> N) end
	bit32.lrotate = function(A, N)
		N = N % 32
		return toUnsigned((toSigned(A) << N) | (toSigned(A) >> (32 - N)))
	end
	bit32.rrotate = function(A, N)
		N = N % 32
		return toUnsigned((toSigned(A) >> N) | (toSigned(A) << (32 - N)))
	end
	bit32.extract = function(A, Field, Width)
		Width = Width or 1
		return (toSigned(A) >> Field) % (2 ^ Width)
	end
end

if not table.create then
	table.create = function(Count, Value)
		local Result = {}
		for Index = 1, Count do Result[Index] = Value end
		return Result
	end
end
if not table.clear then
	table.clear = function(T)
		for Key in pairs(T) do T[Key] = nil end
	end
end
if not table.find then
	table.find = function(T, Value)
		for Index, Item in ipairs(T) do
			if Item == Value then return Index end
		end
		return nil
	end
end
if not table.freeze then
	table.freeze = function(T) return T end
	table.isfrozen = function() return false end
end
if not table.clone then
	table.clone = function(T)
		local Result = {}
		for Key, Value in next, T do Result[Key] = Value end
		return Result
	end
end
if not math.clamp then
	math.clamp = function(Value, Lower, Upper)
		if Value < Lower then return Lower end
		if Value > Upper then return Upper end
		return Value
	end
end
if not string.split then
	string.split = function(Input, Separator)
		local Result = {}
		local Start = 1
		while true do
			local Pos = string.find(Input, Separator, Start, true)
			if not Pos then
				Result[#Result + 1] = string.sub(Input, Start)
				break
			end
			Result[#Result + 1] = string.sub(Input, Start, Pos - 1)
			Start = Pos + #Separator
		end
		return Result
	end
end

-- buffer polyfill (0-indexed byte tables, like Luau's buffer)
if not buffer then
	local BufferStorage = {}
	local function GetStorage(Value) return BufferStorage[Value] or Value end
	buffer = {}
	buffer.create = function(Size)
		local Storage = {}
		for Index = 1, Size do Storage[Index] = 0 end
		BufferStorage[Storage] = Storage
		return Storage
	end
	buffer.fromstring = function(Input)
		local Storage = {}
		for Index = 1, #Input do Storage[Index] = string.byte(Input, Index) end
		BufferStorage[Storage] = Storage
		return Storage
	end
	buffer.tostring = function(Value)
		local Storage = GetStorage(Value)
		return string.char(table.unpack(Storage, 1, #Storage))
	end
	buffer.len = function(Value) return #GetStorage(Value) end
	buffer.readu8 = function(Value, Offset)
		local Storage = GetStorage(Value)
		return Storage[Offset + 1] or 0
	end
	buffer.writeu8 = function(Value, Offset, Byte)
		local Storage = GetStorage(Value)
		Storage[Offset + 1] = Byte % 256
	end
	local function ReadLE(Value, Offset, Count)
		local Storage = GetStorage(Value)
		local Result = 0
		local Multiplier = 1
		for Index = 0, Count - 1 do
			local Byte = Storage[Offset + Index + 1] or 0
			Result = Result + Byte * Multiplier
			Multiplier = Multiplier * 256
		end
		return Result
	end
	local function WriteLE(Value, Offset, Number, Count)
		local Storage = GetStorage(Value)
		for Index = 0, Count - 1 do
			Storage[Offset + Index + 1] = math.floor(Number / (256 ^ Index)) % 256
		end
	end
	buffer.readu16 = function(Value, Offset) return ReadLE(Value, Offset, 2) end
	buffer.writeu16 = function(Value, Offset, Number) WriteLE(Value, Offset, Number, 2) end
	buffer.readu32 = function(Value, Offset) return ReadLE(Value, Offset, 4) end
	buffer.writeu32 = function(Value, Offset, Number) WriteLE(Value, Offset, Number, 4) end
	buffer.readstring = function(Value, Offset, Length)
		local Storage = GetStorage(Value)
		local Chars = {}
		for Index = 0, Length - 1 do
			Chars[Index + 1] = string.char(Storage[Offset + Index + 1] or 0)
		end
		return table.concat(Chars)
	end
end

-- debug.info (Luau-only): used only to build display names like "<src>Parser".
if not debug.info then
	debug.info = function(Level, Options)
		if type(Options) == "string" and Options:find("s") then
			return "@bias"
		end
		return nil
	end
end

-- vector (Luau-only): the parser uses vector.create(x, y) for source positions
-- read back via .x/.y/.X/.Y (Luau components are case-insensitive).
if not vector then
	vector = {}
	vector.create = function(X, Y, Z, W)
		return { X = X, Y = Y, Z = Z, W = W, x = X, y = Y, z = Z, w = W }
	end
end

-- Pure-Lua JSON (used by the @lune/serde shim). Must return real Lua tables so
-- the pipeline can iterate them (wasmoon's JS bridge returns opaque js_proxies).
local jsonEncode, jsonDecode
do
	local function escapeString(Str)
		return Str:gsub('[%c"\\]', function(Ch)
			local Map = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t", ["\b"] = "\\b", ["\f"] = "\\f" }
			return Map[Ch] or string.format("\\u%04x", string.byte(Ch))
		end)
	end
	local function encodeValue(Value)
		local T = type(Value)
		if T == "nil" then
			return "null"
		elseif T == "boolean" then
			return tostring(Value)
		elseif T == "number" then
			if Value ~= Value then return "null" end
			return string.format("%.17g", Value)
		elseif T == "string" then
			return '"' .. escapeString(Value) .. '"'
		elseif T == "table" then
			local IsArray = true
			local MaxN = 0
			local Count = 0
			for Key in pairs(Value) do
				Count = Count + 1
				if type(Key) ~= "number" or Key < 1 or Key % 1 ~= 0 then
					IsArray = false
				elseif Key > MaxN then
					MaxN = Key
				end
			end
			if IsArray and MaxN == Count then
				local Parts = {}
				for Index = 1, MaxN do Parts[Index] = encodeValue(Value[Index]) end
				return "[" .. table.concat(Parts, ",") .. "]"
			else
				local Parts = {}
				local N = 0
				for Key, Val in pairs(Value) do
					N = N + 1
					Parts[N] = '"' .. escapeString(tostring(Key)) .. '":' .. encodeValue(Val)
				end
				return "{" .. table.concat(Parts, ",") .. "}"
			end
		else
			return "null"
		end
	end
	jsonEncode = encodeValue

	local function jsonDecodeImpl(Text)
		local Pos = 1
		local function SkipWs()
			while Pos <= #Text do
				local C = Text:sub(Pos, Pos)
				if C == " " or C == "\t" or C == "\n" or C == "\r" then Pos = Pos + 1 else break end
			end
		end
		local function ParseString()
			Pos = Pos + 1
			local Out = {}
			while true do
				local Ch = Text:sub(Pos, Pos)
				if Ch == '"' then Pos = Pos + 1 break end
				if Ch == "\\" then
					local E = Text:sub(Pos + 1, Pos + 1)
					Pos = Pos + 2
					local Esc = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", ["b"] = "\b", ["f"] = "\f", ["n"] = "\n", ["r"] = "\r", ["t"] = "\t" }
					if Esc[E] then
						Out[#Out + 1] = Esc[E]
					elseif E == "u" then
						local Code = tonumber(Text:sub(Pos, Pos + 3), 16)
						Pos = Pos + 4
						if Code and Code >= 0xd800 and Code <= 0xdbff and Text:sub(Pos, Pos + 1) == "\\u" then
							local Low = tonumber(Text:sub(Pos + 2, Pos + 5), 16)
							if Low and Low >= 0xdc00 and Low <= 0xdfff then
								Code = 0x10000 + (Code - 0xd800) * 0x400 + (Low - 0xdc00)
								Pos = Pos + 6
							end
						end
						Out[#Out + 1] = Code and utf8.char(Code) or "?"
					else
						Out[#Out + 1] = E
					end
				else
					Out[#Out + 1] = Ch
					Pos = Pos + 1
				end
			end
			return table.concat(Out)
		end
		local ParseValue
		local function ParseArray()
			Pos = Pos + 1
			local Arr = {}
			local N = 0
			SkipWs()
			if Text:sub(Pos, Pos) == "]" then Pos = Pos + 1 return Arr end
			while true do
				N = N + 1
				Arr[N] = ParseValue()
				SkipWs()
				local Sep = Text:sub(Pos, Pos)
				Pos = Pos + 1
				if Sep == "]" then break end
			end
			return Arr
		end
		local function ParseObject()
			Pos = Pos + 1
			local Obj = {}
			SkipWs()
			if Text:sub(Pos, Pos) == "}" then Pos = Pos + 1 return Obj end
			while true do
				SkipWs()
				local Key = ParseValue()
				SkipWs()
				Pos = Pos + 1 -- ':'
				Obj[Key] = ParseValue()
				SkipWs()
				local Sep = Text:sub(Pos, Pos)
				Pos = Pos + 1
				if Sep == "}" then break end
			end
			return Obj
		end
		ParseValue = function()
			SkipWs()
			local C = Text:sub(Pos, Pos)
			if C == '"' then
				return ParseString()
			elseif C == "{" then
				return ParseObject()
			elseif C == "[" then
				return ParseArray()
			elseif C == "t" then
				Pos = Pos + 4
				return true
			elseif C == "f" then
				Pos = Pos + 5
				return false
			elseif C == "n" then
				Pos = Pos + 4
				return nil
			else
				local Start = Pos
				while true do
					local Ch = Text:sub(Pos, Pos)
					if Ch == "" or Ch == "," or Ch == "}" or Ch == "]" or Ch == " " or Ch == "\t" or Ch == "\n" or Ch == "\r" then break end
					Pos = Pos + 1
				end
				local Str = Text:sub(Start, Pos - 1)
				local Num = tonumber(Str)
				return Num
			end
		end
		return ParseValue()
	end
	jsonDecode = jsonDecodeImpl
end

-- @lune/* shims (in-memory / no-op; the obfuscation path only probes config files)
package.preload["@lune/fs"] = function()
	return {
		isFile = function() return false end,
		isDir = function() return false end,
		exists = function() return false end,
		readFile = function() error("fs shim: readFile unavailable") end,
		readDir = function() return {} end,
		writeFile = function() end,
		remove = function() end,
		mkdir = function() end,
	}
end
package.preload["@lune/serde"] = function()
	return {
		encode = function(Format, Value)
			if Format ~= "json" then error("serde: unsupported format " .. tostring(Format)) end
			return jsonEncode(Value)
		end,
		decode = function(Format, Content)
			if Format ~= "json" then error("serde: unsupported format " .. tostring(Format)) end
			return jsonDecode(Content)
		end,
	}
end
package.preload["@lune/luau"] = function()
	return {
		load = function(Source, Name) return load(Source, Name, "t") end,
		compile = function() error("lune luau compile unavailable in browser") end,
	}
end
