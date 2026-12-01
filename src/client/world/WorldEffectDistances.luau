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
function State.InRange(kind, distance, previous)
    return Policy.InRange(distance, profile[kind], band, previous)
end
return table.freeze(State)
