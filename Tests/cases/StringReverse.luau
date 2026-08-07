local function reverse(str)
	local result = ""
	for i = #str, 1, -1 do
		result = result .. string.sub(str, i, i)
	end
	return result
end
print(reverse("hello"))
print(reverse("abcdef"))
