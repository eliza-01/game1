-- Pure observer presentation policy. No server/gameplay decisions.
local Policy = {}
Policy.Defaults = table.freeze({faceFull=15, faceMedium=35, faceFar=60, hide=200, hysteresis=10})
function Policy.Valid(profile)
    if type(profile) ~= "table" then return false end
    for key in pairs(Policy.Defaults) do
        local value = profile[key]
        local lo, hi = 1, 10000
        if key == "hysteresis" then lo, hi = 0, 100 end
        if type(value) ~= "number" or value % 1 ~= 0 or value < lo or value > hi then return false end
    end
    for key in pairs(profile) do if Policy.Defaults[key] == nil then return false end end
    return profile.faceFull < profile.faceMedium and profile.faceMedium < profile.faceFar
        and profile.faceFar + profile.hysteresis < profile.hide
end
function Policy.Interval(profile, distance, own)
    if own or distance == nil or distance <= profile.faceFull then return 0 end
    if distance <= profile.faceMedium then return 1/15 end
    if distance <= profile.faceFar then return 1/5 end
    return math.huge
end
-- Distances are conservative: nearest camera/body wins, and both weapons pin
-- visibility independently of the cosmetic threshold. Unknown roots fail open.
function Policy.Hidden(profile, distance, previous, pinned)
    if distance == nil or pinned then return false end
    if previous then return distance > profile.hide - profile.hysteresis end
    return distance >= profile.hide + profile.hysteresis
end
return table.freeze(Policy)
