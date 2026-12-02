-- One client profile from the existing Runtime manifest / Studio preview transport.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Policy = require(Shared:WaitForChild("character"):WaitForChild("CharacterLodPolicy"))
local profile = Policy.Defaults
local State = {}
function State.Configure(data)
    profile = if data and Policy.Valid(data.characters) then data.characters else Policy.Defaults
end
function State.Interval(distance, own)
    return Policy.Interval(profile, distance, own)
end
function State.Hidden(distance, previous, pinned)
    return Policy.Hidden(profile, distance, previous, pinned)
end
return table.freeze(State)
