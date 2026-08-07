local counter = 0
local function increment()
	counter = counter + 1
end
local function getCounter()
	return counter
end
increment()
increment()
increment()
print(getCounter())
