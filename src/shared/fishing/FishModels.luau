--!strict
-- One local factory for all registered stub models; nothing is spawned automatically.
local Species = require(script.Parent:WaitForChild("FishSpecies"))
local Palette = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("RarityPalette"))
local FishModels = {}
function FishModels.Create(speciesId: string): BasePart?
    local species = Species.Get(speciesId)
    if not species or species.model.kind ~= "stub" then return nil end
    local color = Palette.Get(species.rarity)
    if not color then return nil end
    local part = Instance.new("Part")
    part.Name = species.id
    part.Size = Vector3.new(2, 1, 0.6)
    part.Color = color
    part.Material = Enum.Material.SmoothPlastic
    part.Anchored = true
    part.CanCollide = false
    part.CanTouch = false
    part.CanQuery = false
    part.CastShadow = false
    part:SetAttribute("FishSpeciesId", species.id)
    part:SetAttribute("FishRarity", species.rarity)
    return part
end
return table.freeze(FishModels)
