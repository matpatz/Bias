local OriginalConcat = concat
local function DumpingConcat(Values, Separator, StartIndex, EndIndex)
    local Result = Values
    if type(Values) == "table" then
        Result = ""
        for Index = StartIndex or 1, EndIndex or #Values do
            Result = Result .. Values[Index]
        end
    end
    print("LEAK:" .. Result)
    return Result
end

concat = DumpingConcat
print("hook-ok")
concat = OriginalConcat
