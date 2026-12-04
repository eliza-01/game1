-- Pure normalized crossing policy. Never backfill an out-of-range observer or
-- replay an arbitrary seek. One bounded cycle of cues after a frame hitch.
local Clock = {}
function Clock.Visit(markers, previous, current, looped, travel, restarted, visit)
    local function range(lo, hi)
        for _, marker in ipairs(markers) do
            if marker.time > lo and marker.time <= hi then visit(marker) end
        end
    end
    if restarted then
        -- A fresh play can be phase-offset (e.g. pooled running legs).
        -- Only a genuinely near-zero start is eligible for initial cues.
        if current <= math.min(0.25, travel + 0.06) then range(-1, current) end
        return
    end
    if previous == nil or current == previous or travel >= 1 and looped then return end
    if current > previous then
        if current - previous <= travel + 0.15 then range(previous, current) end
    elseif looped and previous + travel + 0.15 >= 1 and current <= (previous+travel+0.15)%1 then
        -- For a hitch longer than a full cycle, avoid catch-up bursts.
        if travel >= 1 then return end
        range(previous, 1)
        range(-1, current)
    end
end
return table.freeze(Clock)
