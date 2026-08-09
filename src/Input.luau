local cb = NO_VIRTUALIZE(function(a, b)
    print("This is a callback function that adds two numbers.")
	return a + b
end)
print(cb(3, 4))