local Object = { Value = 2 }
function Object:Increase(Amount)
    self.Value += Amount
    return self.Value
end
print(Object:Increase(3))
print(Object.Value)
