-- Pure normalized crossing policy. Phase is measured from the actual track;
-- travel is only a plausibility bound, not a second playback clock.
local Clock = {}
function Clock.Visit(markers, previous, current, looped, travel, restarted, visit, tolerance)
    local bound = math.abs(travel) + (tolerance or 0.0001)
    local function forward(lo, hi)
        for _, marker in ipairs(markers) do
            if marker.time > lo and marker.time <= hi then visit(marker) end
        end
    end
    local function backward(lo, hi)
        for i = #markers, 1, -1 do
            local marker = markers[i]
            if marker.time >= lo and marker.time < hi then visit(marker) end
        end
    end
    -- An entire unobserved loop cannot be reconstructed from a phase sample.
    if looped and bound >= 1 then return end
    if restarted then
        -- Only a physically reachable start may include the time-zero cue.
        if travel >= 0 and current <= bound then forward(-1, current) end
        return
    end
    if previous == nil or current == previous then return end
    if travel >= 0 then
        if current > previous then
            if current - previous <= bound then forward(previous, current) end
        elseif looped and 1 - previous + current <= bound then
            forward(previous, 1)
            forward(-1, current)
        end
    elseif current < previous then
        if previous - current <= bound then backward(current, previous) end
    elseif looped and previous + 1 - current <= bound then
        backward(0, previous)
        backward(current, 1)
    end
end
return table.freeze(Clock)
