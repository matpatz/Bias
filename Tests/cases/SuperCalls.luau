function SuperGlobal()
    return "global"
end

local SuperObject = {}
function SuperObject.SuperField()
    return "field"
end

print(SuperGlobal())
print(SuperObject.SuperField())
