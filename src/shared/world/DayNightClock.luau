-- Pure clock shared by the client and any authoritative gameplay consumers.
-- Unix epoch phase + a generated smooth, duration-preserving day: no drift.
local Data=require(script.Parent:WaitForChild("DayNightData"))
local Clock={}
-- Integral of smoothstep velocity interpolation. This makes both the
-- clock's position and its rate continuous across unequal-speed periods.
local function rampIntegral(t,w,a,b)
    local x=t/w
    return a*t+(b-a)*w*(x*x*x-.5*x*x*x*x)
end
local function advanced(row,t)
    local w=row.rampSeconds or 0
    if w<=0 then return (row.endMinute-row.startMinute)*t/row.seconds end
    local a,b,c=row.startRate,row.midRate,row.endRate
    if t<=w then return rampIntegral(t,w,a,b) end
    local left=.5*w*(a+b)
    local plateau=row.seconds-2*w
    if t<=row.seconds-w then return left+(t-w)*b end
    return left+plateau*b+rampIntegral(t-(row.seconds-w),w,b,c)
end
function Clock.MinuteAt(schedule,serverTime)
    if not schedule.enabled then return nil end
    local elapsed=serverTime%schedule.cycleSeconds
    local lo,hi=1,#schedule.segments
    while lo<hi do
        local mid=math.floor((lo+hi)/2)
        if elapsed<schedule.segments[mid].endSeconds then hi=mid else lo=mid+1 end
    end
    local row=schedule.segments[lo]
    return (row.startMinute+math.clamp(advanced(row,elapsed-row.startSeconds),0,row.endMinute-row.startMinute))%1440
end
function Clock.Now()
    return Clock.MinuteAt(Data,workspace:GetServerTimeNow())
end
function Clock.Enabled() return Data.enabled end
function Clock.VisualInterval() return 1/(Data.visualUpdateHz or 20) end
function Clock.IsDay(minute)
    return minute~=nil and minute>=360 and minute<1080
end
return table.freeze(Clock)
