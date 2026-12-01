-- Shared authoring/Runtime distance contract. Zero explicitly disables a domain.
local Policy = {}
Policy.Defaults = table.freeze({light=80, fire=100, sway=70, firefly=70})
function Policy.Valid(value)
    if type(value) ~= "table" then return false end
    for key in pairs(Policy.Defaults) do
        local n = value[key]
        if type(n) ~= "number" or n % 1 ~= 0 or n < 0 or n > 10000 then return false end
    end
    for key in pairs(value) do if Policy.Defaults[key] == nil then return false end end
    return true
end
function Policy.InRange(distance, radius, hysteresis, previous)
    if radius <= 0 then return false end
    local band = math.min(hysteresis, radius * 0.5)
    local threshold = radius
    if previous == true then threshold = radius + band
    elseif previous == false then threshold = radius - band end
    return distance <= threshold
end
return table.freeze(Policy)
