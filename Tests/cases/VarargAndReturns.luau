local function Collect(...)
    local Values = { ... }
    return Values[1], Values[#Values], #Values
end

local First, Last, Count = Collect("a", "b", "c", "d")
print(First)
print(Last)
print(Count)
