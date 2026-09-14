local tests = {}

local function add(name, fn)
    tests[#tests+1] = { name = name, fn = fn }
end

add("interpolation: nesting, calls, escapes", function()
    local function wrap(x) return `[{x}]` end
    local a, b = 2, 3
    local s = `sum={wrap(a+b)} prod={wrap(a*b)} lit=\{escaped}`
    return s == "sum=[5] prod=[6] lit={escaped}"
end)

add("compound assign: index evaluated once", function()
    local calls = 0
    local t = {5, 10, 15}
    local function idx()
        calls = calls + 1
        return 2
    end
    t[idx()] += 100
    return t[2] == 110 and calls == 1
end)

add("closures: fresh binding per for-iteration", function()
    local fns = {}
    for i = 1, 3 do
        fns[i] = function() return i end
    end
    return fns[1]() == 1 and fns[2]() == 2 and fns[3]() == 3
end)

add("generalized iteration: coroutine-backed __iter", function()
    local function range(n)
        return coroutine.wrap(function()
            for i = 1, n do
                coroutine.yield(i, i * i)
            end
        end)
    end
    local obj = setmetatable({}, { __iter = function() return range(4) end })
    local sum = 0
    for k, v in obj do
        sum = sum + k + v
    end
    return sum == (1+1) + (2+4) + (3+9) + (4+16)
end)

add("metatable: __index/__newindex proxy chain", function()
    local log = {}
    local backing = {}
    local proxy = setmetatable({}, {
        __index = function(_, k) return backing[k] end,
        __newindex = function(_, k, v)
            log[#log + 1] = k
            backing[k] = v
        end,
    })
    proxy.x = 1
    proxy.y = 2
    proxy.x = 3
    return proxy.x == 3 and proxy.y == 2 and #log == 3
end)

add("if-elseif expression chain", function()
    local function classify(n)
        return if n < 0 then "neg"
            elseif n == 0 then "zero"
            elseif n < 10 then "small"
            else "big"
    end
    return classify(-5) == "neg" and classify(0) == "zero"
        and classify(5) == "small" and classify(100) == "big"
end)

add("floor division: negative/fractional edge cases", function()
    return 7 // 2 == 3
        and -7 // 2 == -4
        and 7 // -2 == -4
        and -7 // -2 == 3
        and 7.5 // 2 == 3
        and (-7.5) // 2 == -4
end)

add("floor division: __idiv metamethod override", function()
    local mt = { __idiv = function() return "custom" end }
    local t = setmetatable({}, mt)
    return (t // 2) == "custom"
end)

add("table.freeze: rawset blocked, nested tables unaffected", function()
    local inner = {1}
    local outer = table.freeze({ a = inner })
    local rawOk = pcall(rawset, outer, "a", 2)
    inner[1] = 99
    return (not rawOk) and table.isfrozen(outer)
        and not table.isfrozen(inner) and inner[1] == 99
end)

add("buffer: mixed bit-level + byte-level round trip", function()
    local b = buffer.create(8)
    buffer.writeu8(b, 0, 200)
    buffer.writebits(b, 8, 3, 5)
    buffer.writebits(b, 11, 5, 17)
    buffer.writeu16(b, 2, 40000)
    return buffer.readu8(b, 0) == 200
        and buffer.readbits(b, 8, 3) == 5
        and buffer.readbits(b, 11, 5) == 17
        and buffer.readu16(b, 2) == 40000
end)

add("vector: operator chains + dot/cross precision", function()
    local a = vector.create(1, 2, 3)
    local b = vector.create(4, 5, 6)
    local c = (a + b) * 2 - a
    local d = vector.cross(a, b)
    local dp = vector.dot(a, b)
    return c.x == 9 and c.y == 12 and c.z == 15
        and d.x == -3 and d.y == 6 and d.z == -3
        and dp == 32
end)

add("coroutine.close: forces suspended -> dead", function()
    local co = coroutine.create(function()
        coroutine.yield()
    end)
    coroutine.resume(co)
    local before = coroutine.status(co)
    coroutine.close(co)
    return before == "suspended" and coroutine.status(co) == "dead"
end)

local name_w = 4
for i = 1, #tests do
    if #tests[i].name > name_w then name_w = #tests[i].name end
end

local function pad(s, w)
    local l = #s
    if l < w then
        return s .. string.rep(" ", w - l)
    end
    return s
end

print("luau complex functionality test")
print()
print(pad("name", name_w) .. "  result")

local passed = 0
for i = 1, #tests do
    local t = tests[i]
    local ok, result = pcall(t.fn)
    local status
    if ok and result then
        status = "PASS"
        passed = passed + 1
    elseif ok then
        status = "FAIL"
    else
        status = "ERROR: " .. tostring(result)
    end
    print(pad(t.name, name_w) .. "  " .. status)
end

print()
print(passed .. "/" .. #tests .. " passed")
