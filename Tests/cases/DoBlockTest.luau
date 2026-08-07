local x = 1
do
	local y = x + 2
	print(y)
	do
		local z = y * 3
		print(z)
	end
end
print(x)
