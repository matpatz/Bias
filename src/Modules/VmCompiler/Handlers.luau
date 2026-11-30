local ModuleHandler = require("../ModuleHandler")

local Handlers = ModuleHandler:AddModule("VmHandlers")

local math_random = math.random
local table_concat = table.concat

-- Handler bodies are written against logical names (Registers, InstructionBuffer,
-- StackTop, ...). Each VM profile rewrites them into the form its own dispatcher
-- runs, so no string rewriting happens per obfuscation.
local OpcodeTemplates = {
    MOVE = {
        "local SourceBox = UpvalueBoxes[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = SourceBox and SourceBox[1] or Registers[InstructionBuffer[3]]; local DestinationBox = UpvalueBoxes[InstructionBuffer[2]]; if DestinationBox then DestinationBox[1] = Registers[InstructionBuffer[2]] end",
    },
    LOADNUM = { "Registers[InstructionBuffer[2]] = ProtoNumbers[InstructionBuffer[3]]", "local LoadedNumber = ProtoNumbers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = LoadedNumber", "Registers[InstructionBuffer[2]] = ProtoNumbers[InstructionBuffer[3]]; local DiscardedRead = Registers[InstructionBuffer[2]]", "local _LoadedNumberIndex = InstructionBuffer[3]; Registers[InstructionBuffer[2]] = ProtoNumbers[_LoadedNumberIndex]" },
    LOADSTR = { "Registers[InstructionBuffer[2]] = Strings[InstructionBuffer[3]]", "local LoadedString = Strings[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = LoadedString", "local _LoadedStringIndex = InstructionBuffer[3]; Registers[InstructionBuffer[2]] = Strings[_LoadedStringIndex]" },
    LOADBOOL = { "Registers[InstructionBuffer[2]] = InstructionBuffer[3] ~= 0", "if InstructionBuffer[3] ~= 0 then Registers[InstructionBuffer[2]] = true else Registers[InstructionBuffer[2]] = false end", "local BoolResult = InstructionBuffer[3] ~= 0; Registers[InstructionBuffer[2]] = BoolResult", "Registers[InstructionBuffer[2]] = (InstructionBuffer[3] ~= 0) == true" },
    LOADNIL = { "Registers[InstructionBuffer[2]] = nil", "Registers[InstructionBuffer[2]] = nil; local DiscardedNil = nil", "local _NilTarget = InstructionBuffer[2]; Registers[_NilTarget] = nil" },
    GETGLOBAL = { "Registers[InstructionBuffer[2]] = Env[Strings[InstructionBuffer[3]]]", "local GlobalKey = Strings[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = Env[GlobalKey]", "Registers[InstructionBuffer[2]] = Env[Strings[InstructionBuffer[3]]]; local DiscardedNil = nil", "local EnvironmentRef = Env; local KeyRef = Strings[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = EnvironmentRef[KeyRef]" },
    SUPER_GETGLOBAL_CALL = {
        [=[
            local SuperFunction = Env[Strings[InstructionBuffer[3]]]
            local SuperClosureData = ClosureRegistry[SuperFunction]
            if SuperClosureData then
                Registers[InstructionBuffer[2]] = Call(SuperClosureData.%FIELD_PROTO%, { n = 0 }, SuperClosureData.%FIELD_UPVALUES%, SuperClosureData.%FIELD_ENV%)
            else
                Registers[InstructionBuffer[2]] = SuperFunction()
            end
        ]=],
        "local SuperFunction = Env[Strings[InstructionBuffer[3]]]; local SuperClosureData = ClosureRegistry[SuperFunction]; if SuperClosureData then Registers[InstructionBuffer[2]] = Call(SuperClosureData.%FIELD_PROTO%, { n = 0 }, SuperClosureData.%FIELD_UPVALUES%, SuperClosureData.%FIELD_ENV%) else Registers[InstructionBuffer[2]] = SuperFunction() end",
    },
    SETGLOBAL = { "Env[Strings[InstructionBuffer[3]]] = Registers[InstructionBuffer[2]]", "local GlobalKey = Strings[InstructionBuffer[3]]; Env[GlobalKey] = Registers[InstructionBuffer[2]]", "local EnvironmentRef = Env; local ValueReference = Registers[InstructionBuffer[2]]; EnvironmentRef[Strings[InstructionBuffer[3]]] = ValueReference" },
    GETUPVAL = { "Registers[InstructionBuffer[2]] = UpvaluesList[InstructionBuffer[3]][1]", "local UpvalueBox = UpvaluesList[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = UpvalueBox[1]", "local UpvalueIndex = InstructionBuffer[3]; local UpvalueSource = UpvaluesList[UpvalueIndex]; Registers[InstructionBuffer[2]] = UpvalueSource[1]" },
    SETUPVAL = { "UpvaluesList[InstructionBuffer[3]][1] = Registers[InstructionBuffer[2]]", "local UpvalueBox = UpvaluesList[InstructionBuffer[3]]; UpvalueBox[1] = Registers[InstructionBuffer[2]]", "local _UpvalueTarget = UpvaluesList[InstructionBuffer[3]]; _UpvalueTarget[1] = Registers[InstructionBuffer[2]]" },
    GETTABLE = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]][Registers[InstructionBuffer[4]]]", "local TableRef = Registers[InstructionBuffer[3]]; local KeyRef = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = TableRef[KeyRef]", "local _TableSource = Registers[InstructionBuffer[3]]; local _KeySource = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _TableSource[_KeySource]" },
    SETTABLE = { "Registers[InstructionBuffer[2]][Registers[InstructionBuffer[4]]] = Registers[InstructionBuffer[3]]", "local TableRef = Registers[InstructionBuffer[2]]; local KeyRef = Registers[InstructionBuffer[4]]; TableRef[KeyRef] = Registers[InstructionBuffer[3]]", "local TableDestination = Registers[InstructionBuffer[2]]; local KeyDestination = Registers[InstructionBuffer[4]]; TableDestination[KeyDestination] = Registers[InstructionBuffer[3]]" },
    GETFIELD = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]][Strings[InstructionBuffer[4]]]", "local TableRef = Registers[InstructionBuffer[3]]; local FieldKey = Strings[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = TableRef[FieldKey]", "local _FieldSource = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = _FieldSource[Strings[InstructionBuffer[4]]]" },
    SUPER_GETFIELD_CALL = {
        [=[
            local SuperObject = Registers[InstructionBuffer[3]]
            local SuperFunction = SuperObject[Strings[InstructionBuffer[4]]]
            local SuperClosureData = ClosureRegistry[SuperFunction]
            if SuperClosureData then
                Registers[InstructionBuffer[2]] = Call(SuperClosureData.%FIELD_PROTO%, { n = 0 }, SuperClosureData.%FIELD_UPVALUES%, SuperClosureData.%FIELD_ENV%)
            else
                Registers[InstructionBuffer[2]] = SuperFunction()
            end
        ]=],
        "local SuperObject = Registers[InstructionBuffer[3]]; local SuperFunction = SuperObject[Strings[InstructionBuffer[4]]]; local SuperClosureData = ClosureRegistry[SuperFunction]; if SuperClosureData then Registers[InstructionBuffer[2]] = Call(SuperClosureData.%FIELD_PROTO%, { n = 0 }, SuperClosureData.%FIELD_UPVALUES%, SuperClosureData.%FIELD_ENV%) else Registers[InstructionBuffer[2]] = SuperFunction() end",
    },
    SETFIELD = { "Registers[InstructionBuffer[2]][Strings[InstructionBuffer[4]]] = Registers[InstructionBuffer[3]]", "local TableRef = Registers[InstructionBuffer[2]]; local FieldKey = Strings[InstructionBuffer[4]]; TableRef[FieldKey] = Registers[InstructionBuffer[3]]", "local FieldDestination = Registers[InstructionBuffer[2]]; FieldDestination[Strings[InstructionBuffer[4]]] = Registers[InstructionBuffer[3]]" },
    NEWTABLE = { "Registers[InstructionBuffer[2]] = {}", "Registers[InstructionBuffer[2]] = {}", "local _NewTable = {}; Registers[InstructionBuffer[2]] = _NewTable" },
    LISTFILL = {
        "local ListFillTable = Registers[InstructionBuffer[2]]; local ListFillBase = InstructionBuffer[3]; local ListFillKey = Registers[InstructionBuffer[4]]; for ListFillIndex = ListFillBase, StackTop - 1 do ListFillTable[ListFillKey] = Registers[ListFillIndex]; ListFillKey = ListFillKey + 1 end; Registers[InstructionBuffer[4]] = ListFillKey",
        "local FillTable = Registers[InstructionBuffer[2]]; local FillStart = InstructionBuffer[3]; local FillKey = Registers[InstructionBuffer[4]]; for FillCursor = FillStart, StackTop - 1 do FillTable[FillKey] = Registers[FillCursor]; FillKey = FillKey + 1 end; Registers[InstructionBuffer[4]] = FillKey",
        "local FlushTable = Registers[InstructionBuffer[2]]; local FlushBase = InstructionBuffer[3]; local FlushKey = Registers[InstructionBuffer[4]]; while FlushBase < StackTop do FlushTable[FlushKey] = Registers[FlushBase]; FlushKey = FlushKey + 1; FlushBase = FlushBase + 1 end; Registers[InstructionBuffer[4]] = FlushKey",
    },
    CALL = {
        [=[
            local Func = Registers[InstructionBuffer[2]]
            local ArgCount = InstructionBuffer[3]
            local ResultSlot = InstructionBuffer[4]
            local CallTarget = InstructionBuffer[2]
            local ClosureData = ClosureRegistry[Func]
            if not ClosureData and ResultSlot == 1 and ArgCount >= 0 and ArgCount <= 6 then
                if ArgCount == 0 then
                    Registers[CallTarget] = Func()
                elseif ArgCount == 1 then
                    Registers[CallTarget] = Func(Registers[CallTarget + 1])
                elseif ArgCount == 2 then
                    Registers[CallTarget] = Func(Registers[CallTarget + 1], Registers[CallTarget + 2])
                elseif ArgCount == 3 then
                    Registers[CallTarget] = Func(Registers[CallTarget + 1], Registers[CallTarget + 2], Registers[CallTarget + 3])
                elseif ArgCount == 4 then
                    Registers[CallTarget] = Func(Registers[CallTarget + 1], Registers[CallTarget + 2], Registers[CallTarget + 3], Registers[CallTarget + 4])
                elseif ArgCount == 5 then
                    Registers[CallTarget] = Func(Registers[CallTarget + 1], Registers[CallTarget + 2], Registers[CallTarget + 3], Registers[CallTarget + 4], Registers[CallTarget + 5])
                else
                    Registers[CallTarget] = Func(Registers[CallTarget + 1], Registers[CallTarget + 2], Registers[CallTarget + 3], Registers[CallTarget + 4], Registers[CallTarget + 5], Registers[CallTarget + 6])
                end
                return
            end
            local Results
            if ArgCount < 0 then
                local Index = InstructionBuffer[2] + 1
                local Count = 0
                Results = {}
                while Index < StackTop do
                    Count = Count + 1
                    Results[Count] = Registers[Index]
                    Index = Index + 1
                end
                Results.n = Count
            elseif ArgCount == 0 then
                Results = { n = 0 }
            elseif ArgCount == 1 then
                Results = { n = 1, Registers[CallTarget + 1] }
            elseif ArgCount == 2 then
                Results = { n = 2, Registers[CallTarget + 1], Registers[CallTarget + 2] }
            elseif ArgCount == 3 then
                Results = { n = 3, Registers[CallTarget + 1], Registers[CallTarget + 2], Registers[CallTarget + 3] }
            else
                Results = { n = ArgCount }
                for Index = 1, ArgCount do
                    Results[Index] = Registers[CallTarget + Index]
                end
            end

            if ResultSlot == 1 then
                if ClosureData then
                    Registers[CallTarget] = Call(ClosureData.%FIELD_PROTO%, Results, ClosureData.%FIELD_UPVALUES%, ClosureData.%FIELD_ENV%)
                else
                    Registers[CallTarget] = Func(table.unpack(Results, 1, Results.n))
                end
            else
                local Values
                if ClosureData then
                    Values = Pack(Call(ClosureData.%FIELD_PROTO%, Results, ClosureData.%FIELD_UPVALUES%, ClosureData.%FIELD_ENV%))
                else
                    Values = Pack(Func(table.unpack(Results, 1, Results.n)))
                end

                if ResultSlot < 0 then
                    local Index = InstructionBuffer[2]
                    for Iter = 1, Values.n do
                        Registers[Index] = Values[Iter]
                        Index = Index + 1
                    end
                    StackTop = Index
                else
                    for Index = 1, ResultSlot do
                        Registers[InstructionBuffer[2] + Index - 1] = Values[Index]
                    end
                end
            end
        ]=]
    },
    -- A generalized for (`for Key, Value in Subject do`) hands this opcode one
    -- value, while the classic form (`for Key, Value in Iterator, State do`) hands
    -- it a full iterator triple. A table subject has to be expanded into the
    -- triple the iteration opcode expects: `__iter` wins when it is present, and
    -- otherwise the table is its own state and `next` walks it. Leaving the table
    -- in the function slot made the loop call the table itself.
    FORITER = {
        [=[
            local IterValue = Registers[InstructionBuffer[2]]
            if type(IterValue) == %TABLE_STR% then
                local IterMeta = getmetatable(IterValue)
                local IterHandler = IterMeta and IterMeta.__iter
                if IterHandler then
                    Registers[InstructionBuffer[2]], Registers[InstructionBuffer[2] + 1], Registers[InstructionBuffer[2] + 2] = IterHandler(IterValue)
                else
                    Registers[InstructionBuffer[2]] = next
                    Registers[InstructionBuffer[2] + 1] = IterValue
                    Registers[InstructionBuffer[2] + 2] = nil
                end
            end
        ]=],
        [=[
            local IterRegister = InstructionBuffer[2]
            local IterCandidate = Registers[IterRegister]
            if typeof(IterCandidate) == %TABLE_STR% then
                local IterHandler = getmetatable(IterCandidate)
                local IterAdvance = IterHandler and IterHandler.__iter
                if IterAdvance then
                    Registers[IterRegister], Registers[IterRegister + 1], Registers[IterRegister + 2] = IterAdvance(IterCandidate)
                else
                    Registers[IterRegister] = next
                    Registers[IterRegister + 1] = IterCandidate
                    Registers[IterRegister + 2] = nil
                end
            end
        ]=],
    },
    FORNEXT = {
        [=[
            local IterateFunction = Registers[InstructionBuffer[2]]
            local NextKey, NextValue = IterateFunction(Registers[InstructionBuffer[2] + 1], Registers[InstructionBuffer[2] + 2])
            Registers[InstructionBuffer[2] + 2] = NextKey
            Registers[InstructionBuffer[3]] = NextKey
            Registers[InstructionBuffer[4]] = NextValue
        ]=],
        [=[
            local IterateBase = InstructionBuffer[2]
            local IterateFunction = Registers[IterateBase]
            local NextKey, NextValue = IterateFunction(Registers[IterateBase + 1], Registers[IterateBase + 2])
            Registers[IterateBase + 2] = NextKey
            Registers[InstructionBuffer[3]] = NextKey
            Registers[InstructionBuffer[4]] = NextValue
        ]=],
    },
    RETURN = {
        [=[
            if InstructionBuffer[3] == 1 then
                _ReturnSingle = Registers[InstructionBuffer[2]]
                _HasReturn = true
            elseif InstructionBuffer[3] < 0 then
                local Result = {}
                local ResultCount = 0
                local Index = InstructionBuffer[2]
                while Index < StackTop do
                    ResultCount = ResultCount + 1
                    Result[ResultCount] = Registers[Index]
                    Index = Index + 1
                end
                Result.n = ResultCount
                _ReturnValues = Result
            else
                local Result = {}
                for Index = 1, InstructionBuffer[3] do
                    Result[Index] = Registers[InstructionBuffer[2] + Index - 1]
                end
                Result.n = InstructionBuffer[3]
                _ReturnValues = Result
            end
            InstructionPointer = CodeLength + 1
        ]=]
    },
    JUMP = { "InstructionPointer = InstructionBuffer[3]", "local JumpTarget = InstructionBuffer[3]; InstructionPointer = JumpTarget", "local JumpPosition = InstructionBuffer[3]; InstructionPointer = JumpPosition" },
    CJTRUE = { "if Registers[InstructionBuffer[2]] ~= nil and Registers[InstructionBuffer[2]] ~= false then InstructionPointer = InstructionBuffer[3] end", "local ConditionalValue = Registers[InstructionBuffer[2]]; if ConditionalValue ~= nil and ConditionalValue ~= false then InstructionPointer = InstructionBuffer[3] end", "local ConditionalValue = Registers[InstructionBuffer[2]]; if ConditionalValue ~= nil and ConditionalValue ~= false then local ConditionalTarget = InstructionBuffer[3]; InstructionPointer = ConditionalTarget end" },
    CJFALSE = { "if Registers[InstructionBuffer[2]] == nil or Registers[InstructionBuffer[2]] == false then InstructionPointer = InstructionBuffer[3] end", "local ConditionalValue = Registers[InstructionBuffer[2]]; if not ConditionalValue then InstructionPointer = InstructionBuffer[3] end", "local ConditionalValue = Registers[InstructionBuffer[2]]; if ConditionalValue == nil or ConditionalValue == false then local ConditionalTarget = InstructionBuffer[3]; InstructionPointer = ConditionalTarget end" },
    ADD = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] + Registers[InstructionBuffer[4]]", "local LeftOperand = Registers[InstructionBuffer[3]]; local RightOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftOperand + RightOperand", "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[2]] + Registers[InstructionBuffer[4]]", "local _LeftAddend = Registers[InstructionBuffer[3]]; local _RightAddend = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _LeftAddend + _RightAddend" },
    SUB = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] - Registers[InstructionBuffer[4]]", "local LeftOperand = Registers[InstructionBuffer[3]]; local RightOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftOperand - RightOperand", "local _LeftSubtrahend = Registers[InstructionBuffer[3]]; local _RightSubtrahend = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _LeftSubtrahend - _RightSubtrahend", "local SubLeftOperand = Registers[InstructionBuffer[3]]; local SubRightOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = SubLeftOperand - SubRightOperand" },
    MUL = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] * Registers[InstructionBuffer[4]]", "local LeftOperand = Registers[InstructionBuffer[3]]; local RightOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftOperand * RightOperand", "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[2]] * Registers[InstructionBuffer[4]]", "local _LeftMultiplicand = Registers[InstructionBuffer[3]]; local _RightMultiplicand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _LeftMultiplicand * _RightMultiplicand" },
    DIV = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] / Registers[InstructionBuffer[4]]", "local LeftOperand = Registers[InstructionBuffer[3]]; local RightOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftOperand / RightOperand", "local _LeftDividend = Registers[InstructionBuffer[3]]; local _RightDivisor = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _LeftDividend / _RightDivisor", "local DivLeftOperand = Registers[InstructionBuffer[3]]; local DivRightOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = DivLeftOperand / DivRightOperand" },
    IDIV = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] // Registers[InstructionBuffer[4]]", "local LeftOperand = Registers[InstructionBuffer[3]]; local RightOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftOperand // RightOperand", "local _LeftDividend = Registers[InstructionBuffer[3]]; local _RightDivisor = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _LeftDividend // _RightDivisor" },
    MOD = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] % Registers[InstructionBuffer[4]]", "local DividendValue = Registers[InstructionBuffer[3]]; local DivisorValue = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = DividendValue % DivisorValue", "local ModuloOperand = Registers[InstructionBuffer[3]]; local ModuloDivisor = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = ModuloOperand % ModuloDivisor" },
    POW = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] ^ Registers[InstructionBuffer[4]]", "local BaseValue = Registers[InstructionBuffer[3]]; local ExponentValue = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = BaseValue ^ ExponentValue", "local _BaseOperand = Registers[InstructionBuffer[3]]; local _ExponentOperand = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _BaseOperand ^ _ExponentOperand" },
    CONCAT = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] .. Registers[InstructionBuffer[4]]", "local LeftString = Registers[InstructionBuffer[3]]; local RightString = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftString .. RightString", "local ConcatSource = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = ConcatSource .. Registers[InstructionBuffer[4]]", "_CWrap._v = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = _CWrap .. Registers[InstructionBuffer[4]]" },
    EQ = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] == Registers[InstructionBuffer[4]]", "local LeftComp = Registers[InstructionBuffer[3]]; local RightComp = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftComp == RightComp", "local _EqualityLeft = Registers[InstructionBuffer[3]]; local _EqualityRight = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _EqualityLeft == _EqualityRight" },
    NE = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] ~= Registers[InstructionBuffer[4]]", "local LeftComp = Registers[InstructionBuffer[3]]; local RightComp = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftComp ~= RightComp", "local _InequalityLeft = Registers[InstructionBuffer[3]]; local _InequalityRight = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _InequalityLeft ~= _InequalityRight" },
    LT = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] < Registers[InstructionBuffer[4]]", "local LeftBound = Registers[InstructionBuffer[3]]; local RightBound = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftBound < RightBound", "local _LessThanLeft = Registers[InstructionBuffer[3]]; local _LessThanRight = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _LessThanLeft < _LessThanRight" },
    LE = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] <= Registers[InstructionBuffer[4]]", "local LeftBound = Registers[InstructionBuffer[3]]; local RightBound = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = LeftBound <= RightBound", "local _LessEqualLeft = Registers[InstructionBuffer[3]]; local _LessEqualRight = Registers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _LessEqualLeft <= _LessEqualRight" },
    UNM = { "Registers[InstructionBuffer[2]] = -Registers[InstructionBuffer[3]]", "local SourceValue = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = -SourceValue", "Registers[InstructionBuffer[2]] = -Registers[InstructionBuffer[3]]", "local NegSource = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = -NegSource", "_UWrap._v = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = -_UWrap" },
    BNOT = { "Registers[InstructionBuffer[2]] = bit32.bnot(Registers[InstructionBuffer[3]])", "local SourceBits = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = bit32.bnot(SourceBits)", "local _BitNotSource = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = bit32.bnot(_BitNotSource)", "_BWrap._v = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = ~_BWrap" },
    NOT = { "Registers[InstructionBuffer[2]] = not Registers[InstructionBuffer[3]]", "if Registers[InstructionBuffer[3]] then Registers[InstructionBuffer[2]] = false else Registers[InstructionBuffer[2]] = true end", "Registers[InstructionBuffer[2]] = not Registers[InstructionBuffer[3]] == true", "local _NotSource = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = not _NotSource" },
    LEN = { "Registers[InstructionBuffer[2]] = #Registers[InstructionBuffer[3]]", "local LengthValue = #Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = LengthValue", "local LengthSource = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = #LengthSource", "_LWrap._v = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = #_LWrap" },
    CLOSURE = {
        [=[

            local SubProto = Protos[InstructionBuffer[3]]
            local SubUpvalues = SubProto.%FIELD_UPVALUEREFS%
            local NewUpvalues = {}
            for Index = 1, #SubUpvalues do 
                local UpvalueDefinition = SubUpvalues[Index]
                if UpvalueDefinition[1] == 0 then 
                    local BoxKey = UpvalueDefinition[2]
                    if not UpvalueBoxes[BoxKey] then
                        UpvalueBoxes[BoxKey] = { Registers[BoxKey] }
                    end
                    NewUpvalues[Index] = UpvalueBoxes[BoxKey]
                else 
                    NewUpvalues[Index] = UpvaluesList[UpvalueDefinition[2]]
                end 
            end 
            local ClosureData = { %FIELD_PROTO% = InstructionBuffer[3], %FIELD_UPVALUES% = NewUpvalues, %FIELD_ENV% = Env }
            local VmClosure = function(...)
                return Call(ClosureData.%FIELD_PROTO%, { n = select("#", ...), ... }, ClosureData.%FIELD_UPVALUES%, ClosureData.%FIELD_ENV%)
            end
            ClosureRegistry[VmClosure] = ClosureData
            Registers[InstructionBuffer[2]] = VmClosure
        ]=]
    },
    CLOSEUPVALUES = { "local BoxKey = InstructionBuffer[2]; UpvalueBoxes[BoxKey] = nil" },
    VARARG = {
        [=[

            if InstructionBuffer[4] < 0 then 
                local Index = InstructionBuffer[2]
                local VarargStart = Index
                for Iter = 1, Varargs.n do 
                    Registers[Index] = Varargs[Iter] 
                    Index = Index + 1 
                end 
                StackTop = Index
            else 
                for Index = 1, InstructionBuffer[4] do 
                    Registers[InstructionBuffer[2] + Index - 1] = Varargs[Index] 
                end 
            end 
        ]=]
    },
    SELF = {
        "Registers[InstructionBuffer[2] + 1] = Registers[InstructionBuffer[3]]; Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]][Strings[InstructionBuffer[4]]]",
        "local ObjectRef = Registers[InstructionBuffer[3]]; local MethodKey = Strings[InstructionBuffer[4]]; Registers[InstructionBuffer[2] + 1] = ObjectRef; Registers[InstructionBuffer[2]] = ObjectRef[MethodKey]"
    },
    CRASH = { "local DiscardValue = nil + 1" },
    LOAD_TMP = { "TmpAccumulator = Registers[InstructionBuffer[3]]", "local SourceValue = Registers[InstructionBuffer[3]]; TmpAccumulator = SourceValue" },
    STORE_TMP = { "Registers[InstructionBuffer[2]] = TmpAccumulator", "local ResultValue = TmpAccumulator; Registers[InstructionBuffer[2]] = ResultValue" },
    IMPL_ADD = { "TmpAccumulator = TmpAccumulator + Registers[InstructionBuffer[4]]", "local LeftSide = TmpAccumulator; local RightSide = Registers[InstructionBuffer[4]]; TmpAccumulator = LeftSide + RightSide", "TmpAccumulator = TmpAccumulator + Registers[InstructionBuffer[4]]", "local _ImplAddRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator + _ImplAddRight" },
    IMPL_SUB = { "TmpAccumulator = TmpAccumulator - Registers[InstructionBuffer[4]]", "local LeftSide = TmpAccumulator; local RightSide = Registers[InstructionBuffer[4]]; TmpAccumulator = LeftSide - RightSide", "local _ImplSubRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator - _ImplSubRight" },
    IMPL_MUL = { "TmpAccumulator = TmpAccumulator * Registers[InstructionBuffer[4]]", "local LeftSide = TmpAccumulator; local RightSide = Registers[InstructionBuffer[4]]; TmpAccumulator = LeftSide * RightSide", "local _ImplMulRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator * _ImplMulRight" },
    IMPL_DIV = { "TmpAccumulator = TmpAccumulator / Registers[InstructionBuffer[4]]", "local DividendValue = TmpAccumulator; local DivisorValue = Registers[InstructionBuffer[4]]; TmpAccumulator = DividendValue / DivisorValue", "local DivideRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator / DivideRight" },
    IMPL_MOD = { "TmpAccumulator = TmpAccumulator % Registers[InstructionBuffer[4]]", "local _ImplModRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator % _ImplModRight" },
    IMPL_POW = { "TmpAccumulator = TmpAccumulator ^ Registers[InstructionBuffer[4]]", "local _ImplPowRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator ^ _ImplPowRight" },
    IMPL_CONCAT = { "TmpAccumulator = TmpAccumulator .. Registers[InstructionBuffer[4]]", "local _ImplConcatRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator .. _ImplConcatRight", "_CWrap._v = TmpAccumulator; TmpAccumulator = _CWrap .. Registers[InstructionBuffer[4]]" },
    IMPL_EQ = { "TmpAccumulator = TmpAccumulator == Registers[InstructionBuffer[4]]", "local EqualRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator == EqualRight" },
    IMPL_NE = { "TmpAccumulator = TmpAccumulator ~= Registers[InstructionBuffer[4]]", "local NotEqualRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator ~= NotEqualRight" },
    IMPL_LT = { "TmpAccumulator = TmpAccumulator < Registers[InstructionBuffer[4]]", "local _ImplLessThanRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator < _ImplLessThanRight" },
    IMPL_LE = { "TmpAccumulator = TmpAccumulator <= Registers[InstructionBuffer[4]]", "local LessEqualRight = Registers[InstructionBuffer[4]]; TmpAccumulator = TmpAccumulator <= LessEqualRight" },
    IMPL_UNM = { "TmpAccumulator = -TmpAccumulator", "local _ImplUnaryMinusValue = TmpAccumulator; TmpAccumulator = -_ImplUnaryMinusValue", "_UWrap._v = TmpAccumulator; TmpAccumulator = -_UWrap" },
    IMPL_NOT = { "TmpAccumulator = not TmpAccumulator", "if TmpAccumulator then TmpAccumulator = false else TmpAccumulator = true end", "local _ImplNotValue = TmpAccumulator; TmpAccumulator = not _ImplNotValue" },
    IMPL_BNOT = { "TmpAccumulator = bit32.bnot(TmpAccumulator)", "local BitNotValue = TmpAccumulator; TmpAccumulator = bit32.bnot(BitNotValue)", "_BWrap._v = TmpAccumulator; TmpAccumulator = ~_BWrap" },
    IMPL_LEN = { "TmpAccumulator = #TmpAccumulator", "local _ImplLengthValue = TmpAccumulator; TmpAccumulator = #_ImplLengthValue" },
    FUSE_ADD_CONST = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] + ProtoNumbers[InstructionBuffer[4]]", "local ConstValue = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] + ConstValue", "local _FusedAddBase = Registers[InstructionBuffer[3]]; local _FusedAddConstant = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _FusedAddBase + _FusedAddConstant" },
    FUSE_SUB_CONST = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] - ProtoNumbers[InstructionBuffer[4]]", "local ConstValue = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] - ConstValue", "local _FusedSubBase = Registers[InstructionBuffer[3]]; local _FusedSubConstant = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _FusedSubBase - _FusedSubConstant" },
    FUSE_MUL_CONST = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] * ProtoNumbers[InstructionBuffer[4]]", "local ConstValue = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] * ConstValue", "local FusedMulBase = Registers[InstructionBuffer[3]]; local FusedMulConstant = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = FusedMulBase * FusedMulConstant" },
    FUSE_DIV_CONST = { "Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] / ProtoNumbers[InstructionBuffer[4]]", "local ConstValue = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = Registers[InstructionBuffer[3]] / ConstValue", "local _FusedDivBase = Registers[InstructionBuffer[3]]; local _FusedDivConstant = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = _FusedDivBase / _FusedDivConstant" },
    FUSE_NOT_CONST = { "Registers[InstructionBuffer[2]] = not ProtoNumbers[InstructionBuffer[4]]", "local ConstValue = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = not ConstValue", "local _FusedNotConstant = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = not _FusedNotConstant" },
    FUSE_UNM_CONST = { "Registers[InstructionBuffer[2]] = -ProtoNumbers[InstructionBuffer[4]]", "Registers[InstructionBuffer[2]] = 0 - ProtoNumbers[InstructionBuffer[4]]", "local FusedUnaryMinusConstant = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = -FusedUnaryMinusConstant", "_FWrap._v = ProtoNumbers[InstructionBuffer[4]]; Registers[InstructionBuffer[2]] = -_FWrap" },
    MOS_LOAD = {
        "MicroStackTop = MicroStackTop + 1; MicroStack[MicroStackTop] = Registers[InstructionBuffer[2]]",
        "local MslValue = Registers[InstructionBuffer[2]]; MicroStackTop = MicroStackTop + 1; MicroStack[MicroStackTop] = MslValue",
        "MicroStackTop = MicroStackTop + 1; MicroStack[MicroStackTop] = Registers[InstructionBuffer[2]]",
    },
    MOS_LOAD_NUM = {
        "MicroStackTop = MicroStackTop + 1; MicroStack[MicroStackTop] = ProtoNumbers[InstructionBuffer[2]]",
        "local MsnValue = ProtoNumbers[InstructionBuffer[2]]; MicroStackTop = MicroStackTop + 1; MicroStack[MicroStackTop] = MsnValue",
    },
    MOS_STORE = {
        "Registers[InstructionBuffer[2]] = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1",
        "local MsuResult = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; Registers[InstructionBuffer[2]] = MsuResult",
        "MicroStackTop = MicroStackTop - 1; Registers[InstructionBuffer[2]] = MicroStack[MicroStackTop + 1]",
    },
    MOS_ADD = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; local MosL = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = MosL + MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] + MicroStack[MicroStackTop + 1]",
    },
    MOS_SUB = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; local MosL = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = MosL - MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] - MicroStack[MicroStackTop + 1]",
    },
    MOS_MUL = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; local MosL = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = MosL * MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] * MicroStack[MicroStackTop + 1]",
    },
    MOS_DIV = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; local MosL = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = MosL / MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] / MicroStack[MicroStackTop + 1]",
    },
    MOS_MOD = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; local MosL = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = MosL % MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] % MicroStack[MicroStackTop + 1]",
    },
    MOS_POW = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; local MosL = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = MosL ^ MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] ^ MicroStack[MicroStackTop + 1]",
    },
    MOS_CAT = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; local MosL = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = MosL .. MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] .. MicroStack[MicroStackTop + 1]",
        "_CWrap._v = MicroStack[MicroStackTop - 1]; MicroStack[MicroStackTop - 1] = _CWrap .. MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1",
    },
    MOS_EQ = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] == MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] == MicroStack[MicroStackTop + 1]",
    },
    MOS_NE = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] ~= MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] ~= MicroStack[MicroStackTop + 1]",
    },
    MOS_LT = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] < MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] < MicroStack[MicroStackTop + 1]",
    },
    MOS_LE = {
        "local MosR = MicroStack[MicroStackTop]; MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] <= MosR",
        "MicroStackTop = MicroStackTop - 1; MicroStack[MicroStackTop] = MicroStack[MicroStackTop] <= MicroStack[MicroStackTop + 1]",
    },
    MOS_UNM = {
        "MicroStack[MicroStackTop] = -MicroStack[MicroStackTop]",
        "local MosUVal = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = -MosUVal",
        "_UWrap._v = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = -_UWrap",
    },
    MOS_NOT = {
        "MicroStack[MicroStackTop] = not MicroStack[MicroStackTop]",
        "local MosNVal = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = not MosNVal",
    },
    MOS_BNOT = {
        "MicroStack[MicroStackTop] = bit32.bnot(MicroStack[MicroStackTop])",
        "local MosBVal = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = bit32.bnot(MosBVal)",
        "_BWrap._v = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = ~_BWrap",
    },
    MOS_LEN = {
        "MicroStack[MicroStackTop] = #MicroStack[MicroStackTop]",
        "local MosLenVal = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = #MosLenVal",
        "_LWrap._v = MicroStack[MicroStackTop]; MicroStack[MicroStackTop] = #_LWrap",
    },
}

local FakeTemplates = {
    "local FakeSlot = InstructionBuffer[2] % 4 + 1; local FakeValue = FakeState[FakeSlot]; FakeState[FakeSlot] = (FakeValue + InstructionBuffer[3] + InstructionBuffer[4]) % 2147483647",
    "local FakeSlot = InstructionBuffer[3] % 4 + 1; local FakeValue = FakeState[FakeSlot]; FakeState[FakeSlot] = (FakeValue * 3 + InstructionBuffer[2]) % 2147483647",
    "local FakeFirstSlot = InstructionBuffer[2] % 4 + 1; local FakeSecondSlot = InstructionBuffer[4] % 4 + 1; local FakeFirstValue = FakeState[FakeFirstSlot]; local FakeSecondValue = FakeState[FakeSecondSlot]; FakeState[FakeFirstSlot] = FakeSecondValue; FakeState[FakeSecondSlot] = FakeFirstValue",
    "local FakeFirstSlot = InstructionBuffer[2] % 4 + 1; local FakeSecondSlot = InstructionBuffer[3] % 4 + 1; local FakeFirstValue = FakeState[FakeFirstSlot]; local FakeSecondValue = FakeState[FakeSecondSlot]; FakeState[FakeFirstSlot] = (FakeFirstValue + FakeSecondValue) % 2147483647; FakeState[FakeSecondSlot] = (FakeFirstValue - FakeSecondValue) % 2147483647",
    "local FakeSlot = InstructionBuffer[4] % 4 + 1; local FakeValue = FakeState[FakeSlot]; FakeState[FakeSlot] = (FakeValue + (InstructionBuffer[2] - InstructionBuffer[3]) * (InstructionBuffer[4] + 1)) % 2147483647",
    "local FakeSlot = InstructionBuffer[2] % 4 + 1; local FakeValue = FakeState[FakeSlot]; FakeState[FakeSlot] = (FakeValue * FakeValue + InstructionBuffer[3]) % 2147483647",
}

local OpcodeGroups = {
	{ opcodes = { "ADD", "SUB", "MUL", "DIV", "IDIV", "MOD", "POW", "CONCAT" } },
	{ opcodes = { "EQ", "NE", "LT", "LE" } },
	{ opcodes = { "UNM", "BNOT", "NOT", "LEN" } },
	{ opcodes = { "LOADNUM", "LOADSTR", "LOADBOOL", "LOADNIL" } },
	{ opcodes = { "GETTABLE", "SETTABLE", "GETFIELD", "SETFIELD", "NEWTABLE", "GETGLOBAL", "SETGLOBAL" } },
    { opcodes = { "MOVE", "GETUPVAL", "SETUPVAL", "CLOSEUPVALUES" } },
	{ opcodes = { "JUMP", "CJTRUE", "CJFALSE" } },
	{ opcodes = { "CALL", "RETURN", "CLOSURE", "SELF", "VARARG", "CRASH", "FORITER" } },
	{ opcodes = { "LOAD_TMP", "STORE_TMP", "IMPL_ADD", "IMPL_SUB", "IMPL_MUL", "IMPL_DIV", "IMPL_MOD", "IMPL_POW", "IMPL_CONCAT", "IMPL_EQ", "IMPL_NE", "IMPL_LT", "IMPL_LE", "IMPL_UNM", "IMPL_NOT", "IMPL_BNOT", "IMPL_LEN" } },
	{ opcodes = { "FUSE_ADD_CONST", "FUSE_SUB_CONST", "FUSE_MUL_CONST", "FUSE_DIV_CONST", "FUSE_NOT_CONST", "FUSE_UNM_CONST" } },
	{ opcodes = { "SUPER_GETGLOBAL_CALL", "SUPER_GETFIELD_CALL" } },
	{ opcodes = { "MOS_LOAD", "MOS_LOAD_NUM", "MOS_STORE", "MOS_ADD", "MOS_SUB", "MOS_MUL", "MOS_DIV", "MOS_MOD", "MOS_POW", "MOS_CAT", "MOS_EQ", "MOS_NE", "MOS_LT", "MOS_LE", "MOS_UNM", "MOS_NOT", "MOS_BNOT", "MOS_LEN" } },
}

local NeutralNoise = {
    function() return "local NeutralUnused" .. math_random(10000, 99999) .. " = nil" end,
	function() return "if Registers[" .. math_random(1000000, 999999999) .. "] then error(" .. math_random(10000, 99999) .. ") end" end,
	function() return "if " .. ({ "Registers", "Frame.StackBase", "WorkingSet.MicroStackTop" })[math_random(1, 3)] .. " == true then error(" .. math_random(10000, 99999) .. ") end" end,
	function() return "local DiscardRegister = " .. math_random(1, 100) .. " + " .. math_random(1, 100) .. " - " .. math_random(1, 100) end,
	function() return "if typeof(" .. ({ "Registers", "WorkingSet.MicroStackTop", "OpcodeKey" })[math_random(1, 3)] .. ") ~= " .. ({ "true", "false", "Registers", "WorkingSet.MicroStackTop", "OpcodeKey", "\"\"" })[math_random(1, 6)] .. " then end" end,
	function() return "if " .. ({ "WorkingSet.InstructionPointer", "Frame.StackBase", "CodeLength" })[math_random(1, 3)] .. " == " .. math_random(10000, 99999) .. " then return end" end,
    function() return "do local DiscardRegister" .. math_random(10000, 99999) .. " = nil end" end,
    function() return "local NeutralUnused" .. math_random(10000, 99999) .. " = " .. math_random(0, 255) end,
	function() return "if " .. ({ "Registers", "WorkingSet.MicroStackTop", "OpcodeKey" })[math_random(1, 3)] .. " == true then return " .. math_random(10000, 99999) .. " end" end,
}

local function GenerateNeutralNoise(): string
	local Count = 1
	local Lines = {}
	local Used = {}
	for _ = 1, Count do
		local Idx
		repeat
			Idx = math_random(1, #NeutralNoise)
		until not Used[Idx]
		Used[Idx] = true
		Lines[#Lines + 1] = NeutralNoise[Idx]()
	end
	return table_concat(Lines, "\n				")
end

-- Handler bodies are written against logical names (Registers, InstructionBuffer,
-- StackTop, ...). They are rewritten once at module load into the two final forms
-- the runtime dispatcher uses, so no string rewriting happens per obfuscation.
local function TransformToStackMode(Code: string): string
	Code = Code:gsub("Registers%[InstructionBuffer%[2%]%s*%+%s*(%d+)%]", "Registers[StackRegisterA + %1]")
	Code = Code:gsub("Registers%[InstructionBuffer%[3%]%s*%+%s*(%d+)%]", "Registers[StackRegisterB + %1]")
	Code = Code:gsub("Registers%[InstructionBuffer%[4%]%s*%+%s*(%d+)%]", "Registers[StackRegisterC + %1]")
	Code = Code:gsub("Registers%[InstructionBuffer%[2%]%]", "Registers[StackRegisterA]")
	Code = Code:gsub("Registers%[InstructionBuffer%[3%]%]", "Registers[StackRegisterB]")
	Code = Code:gsub("Registers%[InstructionBuffer%[4%]%]", "Registers[StackRegisterC]")
	Code = Code:gsub("UpvalueBoxes%[InstructionBuffer%[2%]%]", "Frame.UpvalueBoxes[StackRegisterA]")
	Code = Code:gsub("UpvalueBoxes%[InstructionBuffer%[3%]%]", "Frame.UpvalueBoxes[StackRegisterB]")
	Code = Code:gsub("UpvalueBoxes%[InstructionBuffer%[4%]%]", "Frame.UpvalueBoxes[StackRegisterC]")
	return Code
end

local HandlerAccessRewrites = {
	InstructionPointer = "WorkingSet.InstructionPointer",
	StackTop = "WorkingSet.StackTop",
	_ReturnSingle = "WorkingSet._ReturnSingle",
	_ReturnValues = "WorkingSet._ReturnValues",
	_HasReturn = "WorkingSet._HasReturn",
	Varargs = "Frame.Varargs",
	UpvaluesList = "Frame.UpvaluesList",
	MicroStackTop = "WorkingSet.MicroStackTop",
	TmpAccumulator = "WorkingSet.TmpAccumulator",
	StackBase = "Frame.StackBase",
	FakeState = "Frame.FakeState",
	Env = "Frame.Env",
}


local function ObscureHandlerAccess(Code: string): string
	Code = Code:gsub("([^%.%w_])UpvalueBoxes%f[^%w_]", "%1Frame.UpvalueBoxes")
	Code = Code:gsub("%f[%a_][%a_]+%f[^%w_]", function(Word)
		return HandlerAccessRewrites[Word] or Word
	end)
	return Code
end

local ObscuredOpcodeTemplates = {}
local StackModeOpcodeTemplates = {}
for OpcodeName, Variants in next, OpcodeTemplates do
	local ObscuredVariants = {}
	local StackModeVariants = {}
	for VariantIndex, Variant in next, Variants do
		ObscuredVariants[VariantIndex] = ObscureHandlerAccess(Variant)
		StackModeVariants[VariantIndex] = ObscureHandlerAccess(TransformToStackMode(Variant))
	end
	ObscuredOpcodeTemplates[OpcodeName] = ObscuredVariants
	StackModeOpcodeTemplates[OpcodeName] = StackModeVariants
end

local ObscuredFakeTemplates = {}
for TemplateIndex, Template in next, FakeTemplates do
	ObscuredFakeTemplates[TemplateIndex] = ObscureHandlerAccess(Template)
end

-- Operator groups: the opcode families the handler bodies fall into. Kept here so
-- a profile can reason about a family instead of naming every opcode.
Handlers.OpcodeGroups = OpcodeGroups
Handlers.Raw = OpcodeTemplates
Handlers.RawFake = FakeTemplates
Handlers.GenerateNeutralNoise = GenerateNeutralNoise
Handlers.Bastion = {
	Obscured = ObscuredOpcodeTemplates,
	StackMode = StackModeOpcodeTemplates,
	Fake = ObscuredFakeTemplates,
}

-- Fox's dispatcher hands its handlers a numeric-slot frame and three operand
-- locals, so a handler body reads `Frame[3]` and `OperandA` instead of
-- `Frame._ReturnSingle` and `InstructionBuffer[2]`.
local FoxFrameNames = {
	InstructionPointer = "Frame[1]",
	StackTop = "Frame[2]",
	_ReturnSingle = "Frame[3]",
	_ReturnValues = "Frame[4]",
	_HasReturn = "Frame[5]",
	Varargs = "Frame[6]",
	UpvaluesList = "Frame[7]",
	UpvalueBoxes = "Frame[8]",
	TmpAccumulator = "Frame[9]",
	StackBase = "Frame[10]",
	FakeState = "Frame[11]",
	Env = "Frame[12]",
}

-- Bastion-only emission strategies: the micro opcode stream and its micro stack.
local FoxExcludedOpcodes = {
	LOAD_TMP = true, STORE_TMP = true,
	IMPL_ADD = true, IMPL_SUB = true, IMPL_MUL = true, IMPL_DIV = true, IMPL_MOD = true,
	IMPL_POW = true, IMPL_CONCAT = true, IMPL_EQ = true, IMPL_NE = true, IMPL_LT = true,
	IMPL_LE = true, IMPL_UNM = true, IMPL_NOT = true, IMPL_BNOT = true, IMPL_LEN = true,
	MOS_LOAD = true, MOS_LOAD_NUM = true, MOS_STORE = true, MOS_ADD = true, MOS_SUB = true,
	MOS_MUL = true, MOS_DIV = true, MOS_MOD = true, MOS_POW = true, MOS_CAT = true,
	MOS_EQ = true, MOS_NE = true, MOS_LT = true, MOS_LE = true, MOS_UNM = true,
	MOS_NOT = true, MOS_BNOT = true, MOS_LEN = true,
}

local function RewriteFoxHandler(Code: string): string
	Code = Code:gsub("InstructionBuffer%[2%]", "OperandA")
	Code = Code:gsub("InstructionBuffer%[3%]", "OperandB")
	Code = Code:gsub("InstructionBuffer%[4%]", "OperandC")
	Code = Code:gsub("%f[%a_][%a_]+%f[^%w_]", function(Word)
		return FoxFrameNames[Word] or Word
	end)
	return Code
end

local FoxOpcodeTemplates = {}
for OpcodeName, Variants in next, OpcodeTemplates do
	if not FoxExcludedOpcodes[OpcodeName] then
		local RewrittenVariants = {}
		for _, Variant in next, Variants do
			-- The wrapper variants (`_LWrap._v = x; y = #_LWrap`) exist to keep the
			-- operator out of the source. Each one costs a table write and a
			-- metamethod call at run time, which is exactly what Fox will not pay.
			if not Variant:find("Wrap._v", 1, true) then
				RewrittenVariants[#RewrittenVariants + 1] = RewriteFoxHandler(Variant)
			end
		end
		if #RewrittenVariants == 0 then
			RewrittenVariants[1] = RewriteFoxHandler(Variants[1])
		end
		FoxOpcodeTemplates[OpcodeName] = RewrittenVariants
	end
end

-- Fox injects no decoy instructions, so it has no fake handler bodies.
Handlers.Fox = {
	Opcode = FoxOpcodeTemplates,
}

return Handlers