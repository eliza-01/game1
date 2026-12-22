-- Gameplay item bindings only; the ArrowRegistry remains a visual asset catalog.
local Rules = {}
local byType = table.freeze({
    bow = table.freeze({itemSlug = "arrows", perShot = 1, pocketAttribute = "Game1BowArrows"}),
})
Rules.TestCountAttribute = "Game1TestBowArrows"
Rules.TestStartingCount = 100
Rules.Empty = "no_arrows"
Rules.Unavailable = "arrows_unavailable"
function Rules.ForWeapon(weaponType: string)
    return byType[weaponType]
end
return table.freeze(Rules)
