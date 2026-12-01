-- Visual asset identity is independent from gameplay actor kind.
local Identity = {}
function Identity.Kind(model)
    local override = model:GetAttribute("Game1MnpcVisualKind")
    if override == "NPC" or override == "Monster" then return override end
    return model:GetAttribute("Game1MnpcKind") or (model:GetAttribute("NpcSlug") and "NPC" or "Monster")
end
function Identity.Slug(model)
    return model:GetAttribute("Game1MnpcVisualSlug") or model:GetAttribute("MonsterSlug") or model:GetAttribute("NpcSlug")
end
return table.freeze(Identity)
