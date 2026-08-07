local x, y = 2, 4

x *= 2
print(x == y)

local a, b = 5, 8
a += 3
print(a == b)

local c, d = 10, 7
c -= 3
print(c == d)

local e, f = 6, 2
e /= 3
print(e == f)

local g, h = 5, 2
g %= 3
print(g == h)

local i, j = 2, 8
i ^= 3
print(i == j)

local k, l = "hello", "hello world"
k ..= " world"
print(k == l)
