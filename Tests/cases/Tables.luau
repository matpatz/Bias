local t = {1, 2, 3, 4, 5}
local sum = 0
for i = 1, #t do
	sum = sum + t[i]
end
print(sum)
local names = {first = "John", last = "Doe"}
print(names.first .. " " .. names.last)
