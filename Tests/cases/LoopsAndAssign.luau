local a = 1
a = a + 2
a = a * 3
print(a)

local sum = 0
local i = 1
while i <= 5 do
	sum = sum + i
	i = i + 1
end
print(sum)

for j = 1, 3 do
	print("loop " .. tostring(j))
end
