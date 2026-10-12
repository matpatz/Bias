--!nonstrict
-- Repro hunt for: "attempt to call a table value"
-- Every case should PASS in real Roblox / Luau.
-- Run unobfuscated first (expect 0 failures), then obfuscated.
-- Any case marked "<== attempt to call a table value" is the construct
-- the obfuscator mishandles.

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

-- helper: a table that can be called (via __call), forwarding args without self
local function callable(fn)
	return setmetatable({}, { __call = function(_, ...) return fn(...) end })
end

-- ============================================================
-- A. Callable tables (__call): obfuscators that check type(f) == "function"
--    or call through a raw fast path will fail these
-- ============================================================
case("A1 __call: direct", function()
	local c = callable(function(a, b) return a + b end)
	eq(c(2, 3), 5)
end)

case("A2 __call: varargs forwarded", function()
	local c = callable(function(...) return select("#", ...) end)
	eq(c(nil, nil, nil), 3)
end)

case("A3 __call: class constructor Class(...)", function()
	local Class = {}
	Class.__index = Class
	function Class.new(v) return setmetatable({ v = v }, Class) end
	setmetatable(Class, { __call = function(cls, ...) return cls.new(...) end })
	eq(Class(7).v, 7)
end)

case("A4 __call: stored in field, called as method", function()
	local c = setmetatable({}, { __call = function(_, owner) return owner end })
	local obj = { run = c }
	eq(obj:run(), obj)
end)

case("A5 __call: through pcall / xpcall", function()
	local c = callable(function(x) return x * 2 end)
	local ok, v = pcall(c, 4)
	eq(ok, true); eq(v, 8)
	local ok2, v2 = xpcall(c, print, 5)
	eq(ok2, true); eq(v2, 10)
end)

case("A6 __call: returned then immediately called", function()
	local c = callable(function(x) return x + 1 end)
	local function get() return c end
	eq(get()(3), 4)
end)

case("A7 __call: reached through __index", function()
	local c = callable(function() return "ok" end)
	local o = setmetatable({}, { __index = function() return c end })
	eq(o.anything(), "ok")
	eq(o:anything(), "ok")
end)

case("A8 __call: passed as argument (higher-order)", function()
	local c = callable(function(x) return x end)
	local function apply(f, x) return f(x) end
	eq(apply(c, 4), 4)
	eq(apply(function(x) return x end, 5), 5)
end)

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

case("A10 __call: inside a coroutine", function()
	local c = callable(function() return 5 end)
	eq(coroutine.wrap(function() return c() end)(), 5)
end)

-- ============================================================
-- B. Call syntax sugar: f{...}, f"str", chaining, parenthesized calls
-- ============================================================
case("B1 sugar: f{...} f'x' f\"x\" f[[x]]", function()
	local function count(t) return #t end
	local function len(s) return #s end
	eq(count{ 1, 2, 3 }, 3)
	eq(len"abcd", 4)
	eq(len'abc', 3)
	eq(len[[ab]], 2)
end)

case("B2 sugar: method call with table/string arg", function()
	local o = {}
	function o:n(t) return #t end
	eq(o:n{ 1, 2 }, 2)
	eq(o:n"xyz", 3)
end)

case("B3 sugar: chained calls f'a''b' and f{}{}", function()
	local function curry(a) return function(b) return a .. b end end
	eq(curry"x""y", "xy")
	local function mk(t) return function(u) return #t + #u end end
	eq(mk{ 1, 2 }{ 3 }, 3)
end)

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

case("B5 statement starting with a parenthesis", function()
	local x = 1; (function() x = 2 end)()
	eq(x, 2)
end)

case("B6 multi-value call arguments", function()
	local function two() return 1, 2 end
	local function add(a, b, c) return a + b + (c or 0) end
	eq(add(two()), 3)
	eq(add(two(), 10), 11)
	eq(#{ two(), two() }, 3)
	eq(add(0, two()), 3)
end)

-- ============================================================
-- C. Standard names shadowed by tables in the same scope.
--    If the obfuscator emits code that references select/unpack/next/etc.
--    by name instead of capturing them up front, it will call a table.
--    The workload below uses only syntax, never the shadowed names.
-- ============================================================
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

-- ============================================================
-- D. Register / assignment bugs: a function and a table swapping places
-- ============================================================
case("D1 swap a function and a table", function()
	local fn, tbl = function() return "fn" end, {}
	fn, tbl = tbl, fn
	eq(type(tbl), "function")
	eq(tbl(), "fn")
	fn, tbl = tbl, fn
	eq(fn(), "fn")
end)

case("D2 mixed table/function multiple returns", function()
	local function ret() return {}, function(x) return x end, {} end
	local t, f, u = ret()
	eq(f(5), 5)
	eq(type(t) .. type(u), "tabletable")
end)

case("D3 same local name reused as function, table, function", function()
	do local x = function() return 1 end; eq(x(), 1) end
	do local x = {}; x.a = 1; eq(x.a, 1) end
	do local x = function() return 2 end; eq(x(), 2) end
	for i = 1, 3 do
		local v = i % 2 == 0 and {} or function() return i end
		if type(v) == "function" then eq(v(), i) end
	end
end)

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

case("D5 deeply nested calls and constructors", function()
	local function f(...) return select("#", ...) end
	local function id(x) return x end
	eq(f(id(1), { id(2) }, id(id(id(id(3))))), 3)
	eq(id(id(id(id(id(id(5)))))), 5)
	local function a() return 1 end
	local function b() return 2 end
	eq(a() + b() * a() - b() + a() * (b() + a()), 4)
end)

case("D6 identifiers that look like mangled names", function()
	local l, I, Il, lI, N, O, O0 =
		{}, function() return "I" end, {}, function() return "lI" end, function() return "N" end, {}, {}
	eq(I() .. lI() .. N(), "IlIN")
	l.x, Il.x, O.x, O0.x = 1, 2, 3, 4
	eq(l.x + Il.x + O.x + O0.x, 10)
end)

-- ============================================================
-- E. Roblox-specific (auto-skipped outside Roblox)
-- ============================================================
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

-- ============================================================
-- Report
-- ============================================================
local failed, hits = 0, 0
for _, r in results do
	if not r.ok then
		failed += 1
		if r.hit then hits += 1 end
		print("FAIL: " .. r.name .. " -> " .. r.msg .. (r.hit and "   <== attempt to call a table value" or ""))
	end
end
print("RESULT: " .. (#results - failed) .. " passed, " .. failed .. " failed, " .. hits .. " hit the call-a-table error")
