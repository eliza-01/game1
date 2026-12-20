-- Normalize optional authored cast effects independently of gameplay.
local Config = {}
local MAX_ANGLE = 180
local MAX_LINGER_MS = 5000

local function angle(value)
    if value == nil then return 0 end
    if type(value) == "number" and value >= -MAX_ANGLE and value <= MAX_ANGLE then return value end
end

function Config.CastProp(presentation)
    local prop = type(presentation) == "table" and presentation.castProp
    if type(prop) ~= "table" or type(prop.weaponSlug) ~= "string" or #prop.weaponSlug > 96
        or not prop.weaponSlug:match("^[a-z0-9][a-z0-9_%-]*$") then return nil end
    local x, y, z = angle(prop.rotationXDeg), angle(prop.rotationYDeg), angle(prop.rotationZDeg)
    if x == nil or y == nil or z == nil then return nil end
    return {weaponSlug=prop.weaponSlug, rotationXDeg=x, rotationYDeg=y, rotationZDeg=z}
end

function Config.Arrival(presentation)
    local arrival = type(presentation) == "table" and presentation.arrival
    if type(arrival) ~= "table" then return false, 0 end
    local ms = arrival.propLingerMs
    if type(ms) ~= "number" or not (ms >= 0 and ms <= MAX_LINGER_MS and ms % 1 == 0) then ms = 0 end
    return arrival.reverseAnimation == true, ms / 1000
end

return table.freeze(Config)
