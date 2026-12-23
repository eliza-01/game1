--!strict
-- Species identity only. A catch's size and quality are independent instance data.
local HttpService = game:GetService("HttpService")
local Palette = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("RarityPalette"))
local data = HttpService:JSONDecode((script.Parent:WaitForChild("FishSpeciesData") :: StringValue).Value)
assert(data.schemaVersion == 1, "Unsupported fish species catalog")
local rows, byId = {}, {}
for _, species in data.species do
    assert(type(species.id) == "string" and not byId[species.id], "Duplicate fish species")
    assert(Palette.Get(species.rarity) and species.model.kind == "stub", "Invalid fish species")
    table.freeze(species.name)
    table.freeze(species.model)
    table.freeze(species)
    byId[species.id] = species
    table.insert(rows, species)
end
table.freeze(rows)
return table.freeze({
    Get=function(id: string) return byId[id] end,
    GetAll=function() return rows end,
})
