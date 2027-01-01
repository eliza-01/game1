-- Dimensions in the local upright entry frame; only the open passage triggers.
local Policy = {
    SampleSeconds = 0.1,
    CooldownSeconds = 1,
}
function Policy.Contains(localPoint): boolean
    return math.abs(localPoint.X) <= 3.75
        and math.abs(localPoint.Y) <= 3.5
        and math.abs(localPoint.Z) <= 2.5
end
return table.freeze(Policy)
