-- Held-item capabilities are independent of animation and visual model classification.
local Policy = {}
local nonCombat = table.freeze({
    fishing_rod = table.freeze({animationSet = "1hs", locomotionMode = "Run", runSpeedMultiplier = 1}),
})
function Policy.NonCombat(kind)
    return nonCombat[kind]
end
function Policy.CanAttack(character): boolean
    return character ~= nil and nonCombat[character:GetAttribute("EquippedWeaponType")] == nil
        and character:GetAttribute("Game1FishingPhase") == nil
end
return table.freeze(Policy)
