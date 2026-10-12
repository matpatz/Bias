-- Input coverage tests: src/Input.luau is the scratch program the obfuscator is
-- driven with, and every construct in it has to survive obfuscation unchanged.
-- Each case and feature area is lifted into its own program here, prints the
-- checks it performs, and is compared against its own un-obfuscated run, so a
-- mismatch names the construct that broke. The whole file is then run both ways
-- and its own report has to match.

local frktest = require("@frktest/frktest")
local test = frktest.test
local check = frktest.assert.check

local Fs = require("@lune/fs")
local Config = require("../src/Modules/Config")
local Helpers = require("./helpers")

-- Shared preamble: the section programs below only hold the checks themselves.
-- The comparison walks tables with pairs so the harness itself stays out of the
-- way; a section using next or generalized iteration is still the section's own
-- construct being exercised, not the fixture's.
local Harness = [=[
local Failures = {}

local function deepEq(Left, Right)
	if Left == Right then return true end
	if type(Left) ~= "table" or type(Right) ~= "table" then return false end
	for Key, Value in pairs(Left) do
		if not deepEq(Value, Right[Key]) then return false end
	end
	for Key in pairs(Right) do
		if Left[Key] == nil then return false end
	end
	return true
end

local function eq(Actual, Expected, Label)
	if not deepEq(Actual, Expected) then
		Failures[#Failures + 1] = (Label or "check") .. ": expected " .. tostring(Expected) .. ", got " .. tostring(Actual)
	end
	return Actual
end

local function finish(Section)
	print("section=" .. Section .. " failures=" .. #Failures)
	for Index = 1, #Failures do
		print("  " .. Failures[Index])
	end
end
]=]

local Arithmetic = [=[
eq(2 + 3 * 4 ^ 2 / 8, 8, "precedence")
eq(-2 ^ 2, -4, "unary minus")
eq((2 + 3) * 4, 20, "parentheses")
eq(2 ^ 3 ^ 2, 512, "right associative power")
eq(7 // 2, 3, "floor division")
eq(-7 // 2, -4, "negative floor division")
eq(7 % 3, 1, "modulo")
eq(-7 % 3, 2, "negative modulo")
eq(7.5 % 2, 1.5, "fractional modulo")
local Value = 10
Value += 1
eq(Value, 11, "add assignment")
Value -= 2
eq(Value, 9, "sub assignment")
Value *= 3
eq(Value, 27, "mul assignment")
Value /= 2
eq(Value, 13.5, "div assignment")
Value //= 1
eq(Value, 13, "idiv assignment")
Value %= 5
eq(Value, 3, "mod assignment")
Value ^= 2
eq(Value, 9, "pow assignment")
local Text = "a"
Text ..= "b"
Text ..= "c"
eq(Text, "abc", "concat assignment")
eq(bit32.band(0xF0, 0x3C), 0x30, "band")
eq(bit32.bor(0xF0, 0x0F), 0xFF, "bor")
eq(bit32.bxor(5, 3), 6, "bxor")
eq(bit32.lshift(1, 4), 16, "lshift")
eq(bit32.rshift(256, 4), 16, "rshift")
eq(bit32.bnot(0), 0xFFFFFFFF, "bnot")
eq(math.floor(-3.5), -4, "floor")
eq(math.ceil(3.2), 4, "ceil")
eq(math.clamp(15, 0, 10), 10, "clamp")
eq(math.sign(-3), -1, "sign")
eq(math.round(2.5), 3, "round")
eq(math.fmod(-7, 3), -1, "fmod")
eq(math.max(3, 9, 4), 9, "max")
eq(math.abs(-4), 4, "abs")
eq(0xFF, 255, "hex literal")
eq(1e3, 1000, "exponent literal")
eq(0b1010, 10, "binary literal")
eq(1_000_000, 1000000, "digit separator")
eq(.5, 0.5, "leading dot literal")
eq(0.1 + 0.2 == 0.3, false, "float precision")
eq(tostring(1 / 0), "inf", "infinity")
eq(math.huge > 1e308, true, "math.huge")
eq(-0 == 0, true, "negative zero")
local NotANumber = 0 / 0
eq(NotANumber ~= NotANumber, true, "nan inequality")
finish("arithmetic and operators")
]=]

local Logic = [=[
eq(nil or false, false, "or nil")
eq(false or nil, nil, "or false")
eq(0 and "z", "z", "zero is truthy")
eq("" and 1, 1, "empty string is truthy")
eq(not nil == true, true, "not nil")
local Value = 5
eq(Value > 3 and "big" or "small", "big", "and/or selection")
local Calls = 0
local function True() Calls += 1 return true end
local function False() Calls += 1 return false end
local Discarded = False() and True()
eq(Calls, 1, "and short circuit")
Discarded = True() or False()
eq(Calls, 2, "or short circuit")
eq(if Value > 3 then "big" else "small", "big", "if expression")
eq(if Value > 10 then 1 elseif Value > 5 then 2 else 3, 2, "elseif expression")
eq("10" + 5, 15, "string to number coercion")
eq(1 .. 2, "12", "number to string coercion")
eq("3" * "4", 12, "coerced multiplication")
eq(tonumber("0x1F"), 31, "tonumber hex")
eq(tonumber("  12  "), 12, "tonumber whitespace")
eq(tonumber("abc"), nil, "tonumber failure")
eq(tonumber("ff", 16), 255, "tonumber base")
finish("logic and coercion")
]=]

local Strings = [===[
eq("\x41", "A", "hex escape")
eq("\u{48}", "H", "unicode escape")
eq("\065", "A", "decimal escape")
eq(#"\0\0", 2, "nul length")
eq("tab\there", "tab" .. string.char(9) .. "here", "tab escape")
eq("q\"q", 'q"q', "quoted string")
eq([[abc]], "abc", "long string")
eq([==[a]]b]==], "a]]b", "long string levels")
eq(([[
abc]]), "abc", "long string leading newline")
eq(("abc"):upper(), "ABC", "method call")
eq(string.upper("abc"), "ABC", "library call")
eq(string["up" .. "per"]("abc"), "ABC", "dynamic field call")
eq(("hello"):sub(2, 4), "ell", "sub range")
eq(("hello"):sub(-3), "llo", "negative sub")
eq(("hello"):len(), 5, "len method")
eq(string.reverse("abc"), "cba", "reverse")
eq(string.char(72, 105), "Hi", "char")
eq(string.byte("A"), 65, "byte")
eq(string.format("%5.2f|%d|%s|%x", 3.14159, 42, "hi", 255), " 3.14|42|hi|ff", "format")
eq(string.format("%q", "a\nb"), '"a\\\nb"', "format quote")
eq(string.format("%03d", 7), "007", "format padding")
eq(string.format("%%"), "%", "format percent")
local Key, Field = string.match("key=value", "(%w+)=(%w+)")
eq(Key, "key", "match key")
eq(Field, "value", "match value")
local Replaced, ReplacementCount = ("hello world"):gsub("o", "0")
eq(Replaced, "hell0 w0rld", "gsub result")
eq(ReplacementCount, 2, "gsub count")
eq(("a,b,c"):find(",", 1, true), 2, "plain find")
local Parts = {}
for Word in ("one two three"):gmatch("%a+") do table.insert(Parts, Word) end
eq(Parts, { "one", "two", "three" }, "gmatch")
eq((("abc"):gsub("%w", { a = "1", b = "2" })), "12c", "table gsub")
eq((("abc"):gsub("%w", function(Character) return Character:upper() end)), "ABC", "function gsub")
local Name, Number = "bob", 3
eq(`hi {Name} x{Number + 1}`, "hi bob x4", "interpolation")
eq(`{1}{2}{3}`, "123", "interpolation literals")
eq(utf8.len("h\u{E9}llo"), 5, "utf8 length")
eq(#"h\u{E9}llo", 6, "utf8 byte length")
eq(utf8.char(72, 228), "H\u{E4}", "utf8 char")
local Joined = ""
for Index = 1, 10 do Joined ..= Index end
eq(Joined, "12345678910", "concat in loop")
finish("strings")
]===]

local ControlFlow = [=[
local Collected = {}
for Index = 3, 1, -1 do table.insert(Collected, Index) end
eq(Collected, { 3, 2, 1 }, "descending numeric for")
local Steps = 0
for _ = 1, 2, 0.5 do Steps += 1 end
eq(Steps, 3, "fractional step")
Steps = 0
for _ = 5, 1 do Steps += 1 end
eq(Steps, 0, "empty range")
local Counter = 0
repeat
	local Done = Counter >= 3
	Counter += 1
until Done
eq(Counter, 4, "repeat scope")
local While = 0
while true do
	While += 1
	if While == 5 then break end
end
eq(While, 5, "while break")
local Total = 0
for Index = 1, 10 do
	if Index % 2 == 0 then continue end
	Total += Index
end
eq(Total, 25, "continue")
local PairsFound = 0
for Outer = 1, 5 do
	for Inner = 1, 5 do
		if Inner > Outer then break end
		PairsFound += 1
	end
end
eq(PairsFound, 15, "nested break")
local Sum = 0
for Key, Value in { 10, 20, 30 } do Sum += Key * Value end
eq(Sum, 140, "generalized iteration")
local Keys = 0
for Key in { a = 1, b = 2, c = 3 } do Keys += 1 end
eq(Keys, 3, "generalized iteration table")
local Counted = 0
for Index, Value in next, { 1, 2, 3 } do Counted += Index + Value end
eq(Counted, 12, "explicit next")
local IndexedSum = 0
for Index, Value in ipairs({ 5, 6, nil, 8 }) do IndexedSum += Index * Value end
eq(IndexedSum, 17, "ipairs stops at nil")
local function classify(Value)
	if Value < 0 then return "neg"
	elseif Value == 0 then return "zero"
	elseif Value < 10 then return "small"
	else return "big" end
end
eq(classify(-1) .. classify(0) .. classify(5) .. classify(50), "negzerosmallbig", "elseif chain")
finish("control flow")
]=]

local Functions = [=[
local function MakeCounter()
	local Count = 0
	return function() Count += 1 return Count end, function() return Count end
end
local Increment, Get = MakeCounter()
Increment()
Increment()
Increment()
eq(Get(), 3, "shared upvalue")
local SecondIncrement, SecondGet = MakeCounter()
SecondIncrement()
eq(SecondGet(), 1, "independent closure")
eq(Get(), 3, "closure isolation")
local Functions = {}
for Index = 1, 3 do Functions[Index] = function() return Index end end
eq(Functions[1]() + Functions[2]() + Functions[3](), 6, "loop capture")
local WhileFunctions = {}
local LoopIndex = 0
while LoopIndex < 3 do
	LoopIndex += 1
	local Captured = LoopIndex * 10
	WhileFunctions[LoopIndex] = function() return Captured end
end
eq(WhileFunctions[1]() + WhileFunctions[2]() + WhileFunctions[3](), 60, "while capture")
local function Count(...) return select("#", ...) end
eq(Count(), 0, "empty varargs")
eq(Count(nil, nil, nil), 3, "nil varargs")
local function Pass(...) return ... end
local First, Second, Third = Pass(1, nil, 3)
eq(First, 1, "first return")
eq(Second, nil, "nil return")
eq(Third, 3, "third return")
eq(table.pack(Pass(1, nil, nil)).n, 3, "packed varargs")
eq(select(-1, 1, 2, 3), 3, "negative select")
eq(select(2, "a", "b", "c"), "b", "select offset")
local function Sum(...)
	local Total = 0
	for _, Value in { ... } do Total += Value end
	return Total
end
eq(Sum(1, 2, 3, 4), 10, "vararg table")
local function Three() return 1, 2, 3 end
eq(#{ Three() }, 3, "return count")
eq({ Three(), 10 }, { 1, 10 }, "return adjustment")
eq((Three()), 1, "truncated return")
local Left, Right = Three()
eq(Left + Right, 3, "partial assignment")
local _, _, _, Fourth = Three()
eq(Fourth, nil, "missing return")
eq(select("#", (Three())), 1, "parenthesized return")
local function Fibonacci(Number) if Number < 2 then return Number end return Fibonacci(Number - 1) + Fibonacci(Number - 2) end
eq(Fibonacci(20), 6765, "recursion")
local IsEven, IsOdd
function IsEven(Number) if Number == 0 then return true end return IsOdd(Number - 1) end
function IsOdd(Number) if Number == 0 then return false end return IsEven(Number - 1) end
eq(IsEven(10), true, "mutual recursion even")
eq(IsOdd(7), true, "mutual recursion odd")
local function TailLoop(Number, Accumulator)
	if Number == 0 then return Accumulator end
	return TailLoop(Number - 1, Accumulator + 1)
end
eq(TailLoop(5000, 0), 5000, "deep recursion")
local function Outer(First) return function(Second) return function(Third) return function(Fourth) return function(Fifth)
	return First + Second + Third + Fourth + Fifth
end end end end end
eq(Outer(1)(2)(3)(4)(5), 15, "nested closures")
local function Many(First, Second, Third, Fourth, Fifth, Sixth, Seventh, Eighth, Ninth, Tenth, Eleventh, Twelfth)
	return First + Second + Third + Fourth + Fifth + Sixth + Seventh + Eighth + Ninth + Tenth + Eleventh + Twelfth
end
eq(Many(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12), 78, "many parameters")
local Module = { Sub = {} }
function Module.Sub.Double(Value) return Value * 2 end
function Module.Sub:IsSelf() return self == Module.Sub end
eq(Module.Sub.Double(4), 8, "dotted function")
eq(Module.Sub:IsSelf(), true, "method self")
local Object = { Value = 3 }
function Object:Add(Amount) self.Value += Amount return self end
eq(Object:Add(2):Add(5).Value, 10, "method chaining")
local Operations = {
	Add = function(Left, Right) return Left + Right end,
	Multiply = function(Left, Right) return Left * Right end,
}
eq(Operations.Add(2, 3) + Operations["Multiply"](2, 3), 11, "functions as values")
local Maximum = math.max
eq(Maximum(1, 5, 2), 5, "function reference")
eq(math["m" .. "ax"](1, 9), 9, "dynamic library call")
eq((function(...) return select("#", ...) end)(1, 2), 2, "immediately invoked function")
local Shadowed = 1
do
	local Inner = Shadowed + 1
	eq(Inner, 2, "do block local")
	do
		local Nested = Inner * 10
		eq(Nested, 20, "nested do block")
	end
	eq(Inner, 2, "nested scope restored")
end
eq(Shadowed, 1, "outer scope")
local function Double(Number) local Result = Number * 2 return Result end
eq(Double(4), 8, "parameter copy")
local Total = 0
local function AddToTotal(Amount) Total += Amount end
for Index = 1, 4 do AddToTotal(Index) end
eq(Total, 10, "upvalue mutation")
finish("functions and closures")
]=]

local Tables = [=[
local DynamicKey = "dyn"
local Table = { 1, 2; 3, x = 1, ["y z"] = 2, [DynamicKey] = 3, [10] = "ten", }
eq(#Table, 3, "array length")
eq(Table.x + Table["y z"] + Table.dyn, 6, "hash fields")
eq(Table[10], "ten", "numeric key")
eq(Table[1.0], 1, "float key")
local Nested = { a = { b = { c = { 42 } } } }
eq(Nested.a.b.c[1], 42, "nested table")
local Sortable = { 5, 2, 8, 1 }
table.sort(Sortable)
eq(Sortable, { 1, 2, 5, 8 }, "sort")
table.sort(Sortable, function(Left, Right) return Left > Right end)
eq(Sortable, { 8, 5, 2, 1 }, "sort with comparator")
eq(table.concat({ 1, 2, 3 }, ","), "1,2,3", "concat")
table.insert(Sortable, 1, 99)
eq(Sortable[1], 99, "insert at front")
eq(table.remove(Sortable), 1, "remove last")
eq(table.remove(Sortable, 1), 99, "remove first")
eq(table.find({ "a", "b", "c" }, "b"), 2, "find")
eq(table.move({ 1, 2, 3 }, 1, 3, 2, { 0 }), { 0, 1, 2, 3 }, "move")
eq({ table.unpack({ 1, 2, 3, 4 }, 2, 3) }, { 2, 3 }, "unpack range")
local Frozen = table.freeze({ x = 1 })
eq(table.isfrozen(Frozen), true, "frozen")
eq((pcall(function() Frozen.x = 2 end)), false, "frozen write")
local Clone = table.clone(Frozen)
Clone.x = 5
eq(Clone.x, 5, "clone write")
eq(Frozen.x, 1, "source untouched")
local Sparse = {}
for Index = 1, 100 do Sparse[Index] = Index end
eq(#Sparse, 100, "length")
Sparse[#Sparse + 1] = 101
eq(#Sparse, 101, "append")
Sparse[#Sparse] = nil
eq(#Sparse, 100, "pop")
finish("tables")
]=]

local Metatables = [=[
local Indexed = setmetatable({}, { __index = function(_, Key) return Key .. "!" end })
eq(Indexed.foo, "foo!", "index function")
local Log = {}
local Proxy = setmetatable({}, { __newindex = function(_, Key, Value) Log[#Log + 1] = Key .. "=" .. tostring(Value) end })
Proxy.a = 1
Proxy.b = 2
eq(Log, { "a=1", "b=2" }, "newindex function")
local Base = { inherited = true }
eq(setmetatable({}, { __index = Base }).inherited, true, "index table")
local Vector = {}
Vector.__index = Vector
Vector.__add = function(Left, Right) return setmetatable({ n = Left.n + Right.n }, Vector) end
Vector.__sub = function(Left, Right) return setmetatable({ n = Left.n - Right.n }, Vector) end
Vector.__mul = function(Left, Right) return setmetatable({ n = Left.n * (type(Right) == "number" and Right or Right.n) }, Vector) end
Vector.__unm = function(Value) return setmetatable({ n = -Value.n }, Vector) end
Vector.__div = function(Left, Right) return Left.n / Right.n end
Vector.__idiv = function(Left, Right) return Left.n // Right.n end
Vector.__mod = function(Left, Right) return Left.n % Right.n end
Vector.__pow = function(Left, Right) return Left.n ^ Right end
local function Create(Value) return setmetatable({ n = Value }, Vector) end
eq((Create(2) + Create(3)).n, 5, "add metamethod")
eq((Create(5) - Create(3)).n, 2, "sub metamethod")
eq((Create(4) * 3).n, 12, "mul metamethod")
eq((-Create(4)).n, -4, "unm metamethod")
eq(Create(9) / Create(2), 4.5, "div metamethod")
eq(Create(9) // Create(2), 4, "idiv metamethod")
eq(Create(9) % Create(4), 1, "mod metamethod")
eq(Create(3) ^ 2, 9, "pow metamethod")
local Comparison = {
	__eq = function(Left, Right) return Left.v == Right.v end,
	__lt = function(Left, Right) return Left.v < Right.v end,
	__le = function(Left, Right) return Left.v <= Right.v end,
}
local First, Second, Third = setmetatable({ v = 1 }, Comparison), setmetatable({ v = 1 }, Comparison), setmetatable({ v = 2 }, Comparison)
eq(First == Second, true, "eq metamethod")
eq(First ~= Third, true, "eq metamethod mismatch")
eq(First < Third, true, "lt metamethod")
eq(Third <= First, false, "le metamethod")
eq(First >= Second, true, "ge derived")
local Overloaded = setmetatable({}, {
	__call = function(_, Left, Right) return Left + Right end,
	__concat = function() return "cat" end,
	__len = function() return 42 end,
	__tostring = function() return "OBJ" end,
})
eq(Overloaded(2, 3), 5, "call metamethod")
eq(Overloaded .. "x", "cat", "concat right")
eq("x" .. Overloaded, "cat", "concat left")
eq(#Overloaded, 42, "len metamethod")
eq(tostring(Overloaded), "OBJ", "tostring metamethod")
local Iterable = setmetatable({}, {
	__iter = function()
		return function(_, Index)
			if Index < 3 then return Index + 1, (Index + 1) * 2 end
		end, nil, 0
	end,
})
local IteratedSum = 0
for _, Value in Iterable do IteratedSum += Value end
eq(IteratedSum, 12, "iter metamethod")
local Locked = setmetatable({}, { __metatable = "locked" })
eq(getmetatable(Locked), "locked", "metatable lock")
eq((pcall(setmetatable, Locked, {})), false, "locked setmetatable")
local Guarded = setmetatable({}, { __index = function() return "no" end, __newindex = function() error("no", 0) end })
rawset(Guarded, "k", 1)
eq(rawget(Guarded, "k"), 1, "rawset")
eq(rawget(Guarded, "missing"), nil, "rawget missing")
eq(rawequal(Guarded, Guarded), true, "rawequal")
local Animal = {}
Animal.__index = Animal
function Animal.new(Name) return setmetatable({ Name = Name }, Animal) end
function Animal:Speak() return self.Name .. " makes a sound" end
local Dog = setmetatable({}, { __index = Animal })
Dog.__index = Dog
function Dog.new(Name) return setmetatable(Animal.new(Name), Dog) end
function Dog:Speak() return self.Name .. " barks" end
local Pet = Dog.new("Rex")
eq(Pet:Speak(), "Rex barks", "override")
eq(Animal.Speak(Pet), "Rex makes a sound", "super call")
eq(getmetatable(Pet) == Dog, true, "metatable identity")
finish("metatables and oop")
]=]

local Errors = [=[
local Ok, Error = pcall(error, { code = 7 })
eq(Ok, false, "error table caught")
eq(Error.code, 7, "error table payload")
Ok, Error = pcall(function() error("boom", 0) end)
eq(Error, "boom", "error message")
Ok, Error = pcall(function() local Missing = nil; return Missing.field end)
eq(Ok, false, "index nil")
Ok, Error = pcall(assert, false, "msg")
eq(Error, "msg", "assert message")
eq(select("#", pcall(function() return 1, 2, 3 end)), 4, "pcall return count")
local HandledOk, Message = xpcall(function() error("x", 0) end, function(Value) return "handled:" .. Value end)
eq(HandledOk, false, "xpcall failure")
eq(Message, "handled:x", "xpcall handler")
local FineOk, Value = xpcall(function() return "fine" end, function() end)
eq(FineOk, true, "xpcall success")
eq(Value, "fine", "xpcall value")
local NestedOk, NestedError = pcall(function()
	local InnerOk, InnerError = pcall(error, "inner", 0)
	error("outer(" .. InnerError .. ")", 0)
end)
eq(NestedOk, false, "nested pcall failure")
eq(NestedError, "outer(inner)", "nested rethrow")
eq((pcall(function() return 1 + {} end)), false, "add table")
eq((pcall(function() return #5 end)), false, "length of number")
eq((pcall(function() local Missing = nil; Missing.x = 1 end)), false, "write to nil")
eq((pcall(function() return ("x")() end)), false, "call string")
finish("errors")
]=]

local Coroutines = [=[
local Routine = coroutine.create(function(First)
	local Second = coroutine.yield(First + 1)
	local Third = coroutine.yield(Second * 2)
	return Third .. "done"
end)
local ResumeOk, FirstResult = coroutine.resume(Routine, 1)
eq(ResumeOk, true, "first resume")
local _, SecondResult = coroutine.resume(Routine, 10)
local _, ThirdResult = coroutine.resume(Routine, "x")
eq(FirstResult, 2, "yield value")
eq(SecondResult, 20, "resumed value")
eq(ThirdResult, "xdone", "final value")
eq(coroutine.status(Routine), "dead", "dead status")
eq((coroutine.resume(Routine)), false, "resume dead")
local Generator = coroutine.wrap(function() for Index = 1, 3 do coroutine.yield(Index) end end)
eq(Generator() + Generator() + Generator(), 6, "wrap generator")
local Yielding = coroutine.wrap(function()
	local YieldOk, Value = pcall(function() return coroutine.yield(1) + 1 end)
	return Value
end)
eq(Yielding(), 1, "yield before resume")
eq(Yielding(41), 42, "resume into pcall")
-- A coroutine that raises hands back the message with a traceback attached, and
-- the traceback names frames and line numbers that differ by construction once
-- the program is obfuscated (the VM adds frames of its own). Only the message is
-- compared, which is the part the program controls.
local function firstLine(Value)
	local Text = tostring(Value)
	local Newline = string.find(Text, "\n", 1, true)
	if Newline then
		return string.sub(Text, 1, Newline - 1)
	end
	return Text
end
local Failing = coroutine.create(function() error("bad", 0) end)
local FailedOk, FailedError = coroutine.resume(Failing)
eq(FailedOk, false, "coroutine failure")
eq(firstLine(FailedError), "runtime error: bad", "coroutine error")
local Suspended = coroutine.create(function() coroutine.yield() end)
coroutine.resume(Suspended)
eq(coroutine.status(Suspended), "suspended", "suspended status")
coroutine.close(Suspended)
eq(coroutine.status(Suspended), "dead", "closed status")
eq(coroutine.isyieldable(), coroutine.isyieldable(), "main thread yieldable state")
finish("coroutines")
]=]

local Types = [=[
type Point = { x: number, y: number }
type Binary = (number, number) -> number
type Stack<T> = { items: { T }, push: (self: Stack<T>, Value: T) -> () }

local function Distance(First: Point, Second: Point): number
	return math.sqrt((First.x - Second.x) ^ 2 + (First.y - Second.y) ^ 2)
end
eq(Distance({ x = 0, y = 0 }, { x = 3, y = 4 }), 5, "annotated function")
local function Identity<T>(Value: T): T return Value end
eq(Identity(5), 5, "generic function")
local Add: Binary = function(Left, Right) return Left + Right end
eq(Add(1, 2), 3, "function type")
eq((5 :: any) :: number, 5, "type casts")
local Mapping: { [string]: number } = { a = 1 }
eq(Mapping.a, 1, "typed table")
local Optional: number? = nil
eq(Optional, nil, "optional type")
local function Varargs(...: number): number return select("#", ...) end
eq(Varargs(1, 2, 3), 3, "typed varargs")
eq(typeof(1) .. typeof("") .. typeof(nil) .. typeof({}) .. typeof(print), "numberstringniltablefunction", "typeof")
finish("type annotations")
]=]

local Algorithms = [=[
local Limit, PrimeCount = 50, 0
local Composite = {}
for Index = 2, Limit do
	if not Composite[Index] then
		PrimeCount += 1
		for Multiple = Index * Index, Limit, Index do Composite[Multiple] = true end
	end
end
eq(PrimeCount, 15, "sieve of eratosthenes")
local Hash = 5381
for Index = 1, #"hello" do Hash = (Hash * 33 + string.byte("hello", Index)) % 4294967296 end
eq(Hash, 261238937, "djb2 hash")
local function Serialize(Value)
	if type(Value) == "table" then
		local Keys = {}
		for Key in Value do Keys[#Keys + 1] = tostring(Key) end
		table.sort(Keys)
		local Output = {}
		for _, Key in next, Keys do
			local Entry = Value[Key] ~= nil and Value[Key] or Value[tonumber(Key)]
			Output[#Output + 1] = Key .. ":" .. Serialize(Entry)
		end
		return "{" .. table.concat(Output, ",") .. "}"
	end
	return tostring(Value)
end
eq(Serialize({ a = 1, b = { c = true } }), "{a:1,b:{c:true}}", "serializer round trip")
local Words = {}
for Word in ("the quick brown fox"):gmatch("%S+") do table.insert(Words, 1, Word) end
eq(table.concat(Words, " "), "fox brown quick the", "reverse words")
local Cache, Calls = {}, 0
local function Slow(Value)
	if Cache[Value] then return Cache[Value] end
	Calls += 1
	Cache[Value] = Value * Value
	return Cache[Value]
end
Slow(4)
Slow(4)
Slow(5)
eq(Calls, 2, "memoized function")
local Array = {}
for Index = 1, 100 do Array[Index] = Index * 3 end
local function BinarySearch(Target)
	local Low, High = 1, #Array
	while Low <= High do
		local Middle = (Low + High) // 2
		if Array[Middle] == Target then return Middle
		elseif Array[Middle] < Target then Low = Middle + 1
		else High = Middle - 1 end
	end
	return nil
end
eq(BinarySearch(150), 50, "binary search hit")
eq(BinarySearch(151), nil, "binary search miss")
finish("algorithms")
]=]

local Globals = [=[
_G.__obfuscator_test_value = 5
eq(_G.__obfuscator_test_value, 5, "global write")
_G.__obfuscator_test_value = nil
eq(_G.__obfuscator_test_value, nil, "global clear")
eq(type(print), "function", "print global")
eq(type(_G), "table", "globals table")
eq(_G.__obfuscator_test_second, nil, "unset global stays nil")
finish("globals and environment")
]=]

-- Roblox-only sections of the input file (datatypes, instances, task scheduler,
-- signals) cannot run here, so they are not lifted into this suite.
local Sections = {
	{ Name = "arithmetic and operators", Source = Arithmetic },
	{ Name = "logic and coercion", Source = Logic },
	{ Name = "strings", Source = Strings },
	{ Name = "control flow", Source = ControlFlow },
	{ Name = "functions and closures", Source = Functions },
	{ Name = "tables", Source = Tables },
	{ Name = "metatables and oop", Source = Metatables },
	{ Name = "errors", Source = Errors },
	{ Name = "coroutines", Source = Coroutines },
	{ Name = "type annotations", Source = Types },
	{ Name = "algorithms", Source = Algorithms },
	{ Name = "globals and environment", Source = Globals },
}

-- src/Input.luau is a repro hunt for "attempt to call a table value": callable
-- tables (__call), call sugar, standard names shadowed by tables, and
-- function/table register swaps. Its own preamble and report are reused so a
-- case program fails the same way the whole file does, and the report it prints
-- names the construct that broke.
local CasePreamble = [=[
local results = {}

local function eq(a, b)
	if a ~= b then
		error("expected " .. tostring(b) .. ", got " .. tostring(a), 0)
	end
end

local function case(name, fn)
	local ok, err = pcall(fn)
	if ok then
		table.insert(results, { name = name, ok = true })
	else
		local msg = tostring(err)
		table.insert(results, {
			name = name,
			ok = false,
			msg = msg,
			hit = string.find(msg, "attempt to call a table value", 1, true) ~= nil,
		})
	end
end

local function callable(fn)
	return setmetatable({}, { __call = function(_, ...) return fn(...) end })
end
]=]

-- The file's report, written with a numeric loop: a case failure must never be
-- shadowed by the fixture's own iteration. The file itself keeps the implicit
-- iterator form, and the whole-file tests below drive it verbatim.
local CaseReport = [=[
local failed, hits = 0, 0
for Index = 1, #results do
	local entry = results[Index]
	if not entry.ok then
		failed += 1
		if entry.hit then hits += 1 end
		print("FAIL: " .. entry.name .. " -> " .. entry.msg .. (entry.hit and "   <== attempt to call a table value" or ""))
	end
end
print("RESULT: " .. (#results - failed) .. " passed, " .. failed .. " failed, " .. hits .. " hit the call-a-table error")
]=]

-- E1 and E2 are guarded by a `typeof(game)` early return, so they are no-ops
-- under Lune and the guard itself is what has to survive obfuscation.
local InputCases = {
	{
		Name = "A1 callable table called directly",
		Source = [==[
case("A1 __call: direct", function()
	local c = callable(function(a, b) return a + b end)
	eq(c(2, 3), 5)
end)
]==],
	},
	{
		Name = "A2 callable table forwards varargs",
		Source = [==[
case("A2 __call: varargs forwarded", function()
	local c = callable(function(...) return select("#", ...) end)
	eq(c(nil, nil, nil), 3)
end)
]==],
	},
	{
		Name = "A3 callable class constructor",
		Source = [==[
case("A3 __call: class constructor Class(...)", function()
	local Class = {}
	Class.__index = Class
	function Class.new(v) return setmetatable({ v = v }, Class) end
	setmetatable(Class, { __call = function(cls, ...) return cls.new(...) end })
	eq(Class(7).v, 7)
end)
]==],
	},
	{
		Name = "A4 callable table stored in a field",
		Source = [==[
case("A4 __call: stored in field, called as method", function()
	local c = setmetatable({}, { __call = function(_, owner) return owner end })
	local obj = { run = c }
	eq(obj:run(), obj)
end)
]==],
	},
	{
		Name = "A5 callable table through pcall and xpcall",
		Source = [==[
case("A5 __call: through pcall / xpcall", function()
	local c = callable(function(x) return x * 2 end)
	local ok, v = pcall(c, 4)
	eq(ok, true); eq(v, 8)
	local ok2, v2 = xpcall(c, print, 5)
	eq(ok2, true); eq(v2, 10)
end)
]==],
	},
	{
		Name = "A6 callable table returned then called",
		Source = [==[
case("A6 __call: returned then immediately called", function()
	local c = callable(function(x) return x + 1 end)
	local function get() return c end
	eq(get()(3), 4)
end)
]==],
	},
	{
		Name = "A7 callable table reached through __index",
		Source = [==[
case("A7 __call: reached through __index", function()
	local c = callable(function() return "ok" end)
	local o = setmetatable({}, { __index = function() return c end })
	eq(o.anything(), "ok")
	eq(o:anything(), "ok")
end)
]==],
	},
	{
		Name = "A8 callable table passed to a higher-order function",
		Source = [==[
case("A8 __call: passed as argument (higher-order)", function()
	local c = callable(function(x) return x end)
	local function apply(f, x) return f(x) end
	eq(apply(c, 4), 4)
	eq(apply(function(x) return x end, 5), 5)
end)
]==],
	},
	{
		Name = "A9 callable table in loops, upvalues and tail position",
		Source = [==[
case("A9 __call: in loop, as upvalue, in tail position", function()
	local c = callable(function(x) return x end)
	local sum = 0
	for _, f in { c, c, c } do sum += f(2) end
	eq(sum, 6)
	local function tail(x) return c(x) end
	eq(tail(9), 9)
	local function viaUpvalue() return c(1) + c(2) end
	eq(viaUpvalue(), 3)
end)
]==],
	},
	{
		Name = "A10 callable table inside a coroutine",
		Source = [==[
case("A10 __call: inside a coroutine", function()
	local c = callable(function() return 5 end)
	eq(coroutine.wrap(function() return c() end)(), 5)
end)
]==],
	},
	{
		Name = "B1 call sugar with table and string arguments",
		Source = [==[
case("B1 sugar: f{...} f'x' f\"x\" f[[x]]", function()
	local function count(t) return #t end
	local function len(s) return #s end
	eq(count{ 1, 2, 3 }, 3)
	eq(len"abcd", 4)
	eq(len'abc', 3)
	eq(len[[ab]], 2)
end)
]==],
	},
	{
		Name = "B2 method call sugar with table and string arguments",
		Source = [==[
case("B2 sugar: method call with table/string arg", function()
	local o = {}
	function o:n(t) return #t end
	eq(o:n{ 1, 2 }, 2)
	eq(o:n"xyz", 3)
end)
]==],
	},
	{
		Name = "B3 chained call sugar",
		Source = [==[
case("B3 sugar: chained calls f'a''b' and f{}{}", function()
	local function curry(a) return function(b) return a .. b end end
	eq(curry"x""y", "xy")
	local function mk(t) return function(u) return #t + #u end end
	eq(mk{ 1, 2 }{ 3 }, 3)
end)
]==],
	},
	{
		Name = "B4 call on a call result and on parenthesized expressions",
		Source = [==[
case("B4 call on call result / parenthesized", function()
	local function f() return function() return 7 end end
	eq(f()(), 7)
	eq((f())(), 7)
	eq((function() return 1 end)(), 1)
	local t = { f = f }
	eq(t.f()(), 7)
	eq(({ g = function() return 2 end }).g(), 2)
	eq(({ 10, 20 })[2], 20)
end)
]==],
	},
	{
		Name = "B5 statement starting with a parenthesis",
		Source = [==[
case("B5 statement starting with a parenthesis", function()
	local x = 1; (function() x = 2 end)()
	eq(x, 2)
end)
]==],
	},
	{
		Name = "B6 multi-value call arguments",
		Source = [==[
case("B6 multi-value call arguments", function()
	local function two() return 1, 2 end
	local function add(a, b, c) return a + b + (c or 0) end
	eq(add(two()), 3)
	eq(add(two(), 10), 11)
	eq(#{ two(), two() }, 3)
	eq(add(0, two()), 3)
end)
]==],
	},
	{
		Name = "C1 standard names shadowed by tables",
		Source = [==[
case("C1 shadowed: select unpack next pairs ipairs type tostring tonumber", function()
	local select, unpack, next, pairs, ipairs, type, tostring, tonumber = {}, {}, {}, {}, {}, {}, {}, {}
	local function va(...) return ... end
	local a, b, c = va(1, 2, 3)
	local packed = { va(4, 5, 6) }
	local n = 0
	for i, v in packed do n += i * v end
	for i = 1, 3 do n += i end
	local obj = { v = 1 }
	function obj:inc() self.v += 1 return self end
	obj:inc():inc()
	local s = ("x"):upper() .. 1 .. 2
	eq(a + b + c, 6); eq(n, 38); eq(obj.v, 3); eq(s, "X12"); eq(#packed, 3)
end)
]==],
	},
	{
		Name = "C2 library names shadowed by tables",
		Source = [==[
case("C2 shadowed: string table math bit32 coroutine setmetatable getmetatable rawget rawset pcall error assert", function()
	local string, table, math, bit32, coroutine, setmetatable, getmetatable, rawget, rawset, pcall, error, assert =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	local function va(...) return ... end
	local a, b, c = va(1, 2, 3)
	local packed = { va(4, 5, 6) }
	local n = 0
	for i, v in packed do n += i * v end
	for i = 1, 3 do n += i end
	local obj = { v = 1 }
	function obj:inc() self.v += 1 return self end
	obj:inc():inc()
	local s = ("x"):upper() .. 1 .. 2
	eq(a + b + c, 6); eq(n, 38); eq(obj.v, 3); eq(s, "X12"); eq(#packed, 3)
end)
]==],
	},
	{
		Name = "D1 swap a function and a table",
		Source = [==[
case("D1 swap a function and a table", function()
	local fn, tbl = function() return "fn" end, {}
	fn, tbl = tbl, fn
	eq(type(tbl), "function")
	eq(tbl(), "fn")
	fn, tbl = tbl, fn
	eq(fn(), "fn")
end)
]==],
	},
	{
		Name = "D2 mixed table and function multiple returns",
		Source = [==[
case("D2 mixed table/function multiple returns", function()
	local function ret() return {}, function(x) return x end, {} end
	local t, f, u = ret()
	eq(f(5), 5)
	eq(type(t) .. type(u), "tabletable")
end)
]==],
	},
	{
		Name = "D3 one local name reused as function, table, function",
		Source = [==[
case("D3 same local name reused as function, table, function", function()
	do local x = function() return 1 end; eq(x(), 1) end
	do local x = {}; x.a = 1; eq(x.a, 1) end
	do local x = function() return 2 end; eq(x(), 2) end
	for i = 1, 3 do
		local v = i % 2 == 0 and {} or function() return i end
		if type(v) == "function" then eq(v(), i) end
	end
end)
]==],
	},
	{
		Name = "D4 dispatch table mixing functions and sub-tables",
		Source = [==[
case("D4 dispatch tables mixing functions and sub-tables", function()
	local h = { sub = { fn = function() return "deep" end }, top = function() return "top" end }
	eq(h.sub.fn(), "deep")
	eq(h["top"](), "top")
	local names = { "top" }
	eq(h[names[1]](), "top")
	local items = { function() return 1 end, {}, function() return 3 end }
	local s = 0
	for _, v in items do
		if type(v) == "function" then s += v() end
	end
	eq(s, 4)
end)
]==],
	},
	{
		Name = "D5 deeply nested calls and constructors",
		Source = [==[
case("D5 deeply nested calls and constructors", function()
	local function f(...) return select("#", ...) end
	local function id(x) return x end
	eq(f(id(1), { id(2) }, id(id(id(id(3))))), 3)
	eq(id(id(id(id(id(id(5)))))), 5)
	local function a() return 1 end
	local function b() return 2 end
	eq(a() + b() * a() - b() + a() * (b() + a()), 4)
end)
]==],
	},
	{
		Name = "D6 identifiers that look like mangled names",
		Source = [==[
case("D6 identifiers that look like mangled names", function()
	local l, I, Il, lI, N, O, O0 =
		{}, function() return "I" end, {}, function() return "lI" end, function() return "N" end, {}, {}
	eq(I() .. lI() .. N(), "IlIN")
	l.x, Il.x, O.x, O0.x = 1, 2, 3, 4
	eq(l.x + Il.x + O.x + O0.x, 10)
end)
]==],
	},
	{
		Name = "E1 roblox guard holds for call sugar",
		Source = [==[
case("E1 roblox: call sugar and indirect method calls", function()
	if typeof(game) ~= "Instance" then return end
	local p = Instance.new"Part"
	eq(p.ClassName, "Part")
	p:Destroy()
	local RS = game:GetService"RunService"
	eq(RS.ClassName, "RunService")
	local gs = game.GetService
	eq(gs(game, "RunService"), RS)
	local new = Instance.new
	new("Folder"):Destroy()
end)
]==],
	},
	{
		Name = "E2 roblox guard holds for signal callbacks",
		Source = [==[
case("E2 roblox: signal callbacks", function()
	if typeof(game) ~= "Instance" then return end
	local ev = Instance.new("BindableEvent")
	local got = 0
	local conn = ev.Event:Connect(function(x) got += x end)
	ev:Fire(5)
	task.wait()
	conn:Disconnect()
	ev:Destroy()
	eq(got, 5)
end)
]==],
	},
}

return function()
	test.suite("language feature coverage", function()
		for _, Section in next, Sections do
			test.case(Section.Name, function()
				local Source = Harness .. Section.Source
				local Expected = table.concat(Helpers.RunSource(Source), "\n")
				check.equal(Expected, table.concat(Helpers.ObfuscateAndRun(Source), "\n"))
			end)
		end
	end)

	test.suite("input.luau case coverage", function()
		for _, InputCase in next, InputCases do
			test.case(InputCase.Name, function()
				local Source = CasePreamble .. InputCase.Source .. CaseReport
				local Expected = table.concat(Helpers.RunSource(Source), "\n")
				-- The fixture has to pass on its own, otherwise both runs agree on
				-- nothing and the comparison below proves nothing.
				check.not_nil(Expected:find("RESULT: 1 passed, 0 failed", 1, true))
				check.equal(Expected, table.concat(Helpers.ObfuscateAndRun(Source), "\n"))
			end)
		end
	end)

	test.suite("input.luau report", function()
		-- Helpers.ObfuscateAndRunNative leaves Security.Level on "Fast" when the run
		-- fails, which would make both report tests the same run, so the level is
		-- restored here whether the obfuscation succeeds or not.
		local function RunAtLevel(Level: string, Source: string): (boolean, string)
			local UserConfig = Config:GetConfig("Default")
			local PreviousLevel = UserConfig.Security.Level
			UserConfig.Security.Level = Level
			local Ok, Result = pcall(Helpers.ObfuscateAndRun, Source)
			UserConfig.Security.Level = PreviousLevel
			Config:FixConfig(UserConfig)
			if not Ok then
				return false, tostring(Result)
			end
			return true, table.concat(Result, "\n")
		end

		test.case("the file reports clean before it is obfuscated", function()
			local Native = table.concat(Helpers.RunSource(Fs.readFile("src/Input.luau")), "\n")
			check.not_nil(Native:find("RESULT: ", 1, true))
			check.not_nil(Native:find("0 failed", 1, true))
		end)

		test.case("native obfuscation keeps the file's report", function()
			local Source = Fs.readFile("src/Input.luau")
			local Expected = table.concat(Helpers.RunSource(Source), "\n")
			local Ok, Result = RunAtLevel("Fast", Source)
			if not Ok then
				error(Result, 0)
			end
			check.equal(Expected, Result)
		end)

		test.case("default obfuscation keeps the file's report", function()
			local Source = Fs.readFile("src/Input.luau")
			local Expected = table.concat(Helpers.RunSource(Source), "\n")
			local Ok, Result = RunAtLevel("Balanced", Source)
			if not Ok then
				error(Result, 0)
			end
			check.equal(Expected, Result)
		end)
	end)
end
