local ModuleHandler = require("./ModuleHandler")

local Timing = ModuleHandler:AddModule("Timing")
local math_floor = math.floor
local os_clock = os.clock
local table_clear = table.clear

local function FormatTime(ElapsedSeconds: number): (number, string)
    if ElapsedSeconds >= 1 then
        return ElapsedSeconds, "s"
    elseif ElapsedSeconds >= 0.001 then
        return math_floor(ElapsedSeconds * 1000 + 0.5), "ms"
    else
        return math_floor(ElapsedSeconds * 1000000000 + 0.5), "ns"
    end
end

local Timers = {}

function Timing:Start(Name: string, ShouldLog: boolean?): string
    local StartTime = os_clock()
    Timers[Name] = { StartTime = StartTime, ShouldLog = ShouldLog }
    return Name
end

function Timing:Stop(Name: string): number
    local TimerData = Timers[Name]
    if not TimerData then
        return -1
    end
    Timers[Name] = nil

    local ElapsedSeconds = os_clock() - TimerData.StartTime

    if TimerData.ShouldLog then
        local Value, Unit = FormatTime(ElapsedSeconds)
        local Logger = ModuleHandler:GetModule("Logger")
        Logger:Timer(Name .. " took " .. Value .. Unit)
    end

    return math_floor(ElapsedSeconds * 1000 + 0.5)
end

function Timing:Get(Name: string): number
    local TimerData = Timers[Name]
    if not TimerData then
        return -1
    end
    return math_floor((os_clock() - TimerData.StartTime) * 1000 + 0.5)
end

function Timing:Reset(Name: string)
    local TimerData = Timers[Name]
    if TimerData then
        TimerData.StartTime = os_clock()
    else
        Timers[Name] = { StartTime = os_clock() }
    end
end

function Timing:ResetAll()
    table_clear(Timers)
end

return Timing
