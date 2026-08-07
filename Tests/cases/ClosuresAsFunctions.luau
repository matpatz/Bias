local function apply(fn, a, b)
	return fn(a, b)
end

local function add(x, y)
	return x + y
end

local function mul(x, y)
	return x * y
end

print(apply(add, 3, 4))
print(apply(mul, 3, 4))

local function makeCounter()
	local count = 0
	return function()
		count = count + 1
		return count
	end
end

local c1 = makeCounter()
local c2 = makeCounter()
print(c1())
print(c1())
print(c1())
print(c2())
print(c2())

local function makeAdder(n)
	return function(x)
		return x + n
	end
end

local add5 = makeAdder(5)
local add10 = makeAdder(10)
print(add5(3))
print(add10(3))

local function compose(f, g)
	return function(x)
		return f(g(x))
	end
end

local function double(x) return x * 2 end
local function inc(x) return x + 1 end
local doubleThenInc = compose(inc, double)
print(doubleThenInc(5))

local closures = {}
for i = 1, 3 do
	closures[i] = function() return i * 10 end
end
print(closures[1]())
print(closures[2]())
print(closures[3]())
