-- One session snapshot, supplied by the existing LOD manifest / Studio preview.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Policy = require(Shared:WaitForChild("world"):WaitForChild("WorldEffectDistancePolicy"))
local profile = Policy.Defaults
local band = 10
local State = {}
function State.Configure(data)
    profile = if data and Policy.Valid(data.light) then data.light else Policy.Defaults
    band = if data then data.hysteresis else 10
end
-- Windmill uses the existing 350-stud authored presentation cutoff. It
-- shares hysteresis without adding a required field to old LOD manifests.
local function radiusOf(kind)
    if kind == "windmill" then return 350 end
    return profile[kind]
end
-- Upper bound for broad phase; exact range/hysteresis is still InRange.
function State.SearchRadius(kind)
    local radius = radiusOf(kind)
    return radius + math.min(band, radius * 0.5)
end
function State.InRange(kind, distance, previous, authoredRange)
    local radius = radiusOf(kind)
    if radius > 0 and type(authoredRange) == "number" and authoredRange % 1 == 0
        and authoredRange >= 20 and authoredRange <= 10000 then
        radius = authoredRange
    end
    return Policy.InRange(distance, radius, band, previous)
end
return table.freeze(State)
