-- Item rarity comes from the authoritative domain, never the chosen visual model.
local Shared=script.Parent.Parent
local Balance=require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Palette=require(Shared:WaitForChild("balance"):WaitForChild("RarityPalette"))
local Fish=require(Shared:WaitForChild("fishing"):WaitForChild("FishSpecies"))
local Rarity={}
function Rarity.DefinedTier(item): string?
    if type(item)=="table" then
        local species=Fish.Get(item.slug)
        if species then return species.rarity end
        if item.kind=="armor" then
            local profile=Balance.Armor(item.balanceId)
            if profile and Palette.Get(profile.rarity) then return profile.rarity end
        end
        if item.kind=="weapon" or item.kind=="tool" then
            local profile=Balance.Weapon(item.balanceId)
            if profile and Palette.Get(profile.rarity) then return profile.rarity end
        end
    end
    return nil
end
function Rarity.DefinedColor(item): Color3?
    return Palette.Get(Rarity.DefinedTier(item))
end
function Rarity.Tier(item): string
    return Rarity.DefinedTier(item) or "common"
end
function Rarity.Color(item): Color3
    return Palette.Get(Rarity.Tier(item))
end
return table.freeze(Rarity)
