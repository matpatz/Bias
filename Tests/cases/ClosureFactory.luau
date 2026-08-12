local function MakeAdder(Base)
    return function(Value)
        return Base + Value
    end
end

local AddSeven = MakeAdder(7)
print(AddSeven(5))
