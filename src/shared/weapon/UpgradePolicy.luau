-- Weapon upgrades belong to a unique owned item, never to its model or balance profile.
local Policy = {}
Policy.MaxStoredRank = 20
function Policy.ValidRank(rank)
    return type(rank)=="number" and rank>=0 and rank<=Policy.MaxStoredRank and rank%1==0
end
function Policy.ScrollSlug(grade)
    if type(grade)~="string" then return nil end
    if not table.find({"D","C","B","A","S","S+","SS","SS+","SSS","SSS+"},grade) then return nil end
    return "upgrade_scroll_"..string.lower(grade:gsub("%+","_plus"))
end
function Policy.GradeForScroll(item)
    if not item or item.retired or item.kind~="material" or item.subtype~="component" then return nil end
    for _,grade in ipairs({"D","C","B","A","S","S+","SS","SS+","SSS","SSS+"}) do
        if Policy.ScrollSlug(grade)==item.slug then return grade end
    end
    return nil
end
function Policy.ForItem(item, catalog, balance)
    if not item or item.kind~="weapon" or item.retired then return nil end
    local profile=balance.Weapon(item.balanceId)
    if not profile then return nil end
    local grade=balance.Grade.ForLevel(profile.level)
    local slug=Policy.ScrollSlug(grade)
    local scroll=slug and catalog.GetBySlug(slug)
    if not scroll or scroll.retired or scroll.kind~="material" or scroll.subtype~="component" then return nil end
    return scroll,profile,grade
end
-- The authored table is indexed by the DESTINATION rank, not the current rank.
function Policy.Chance(data,currentRank)
    if not Policy.ValidRank(currentRank) or currentRank>=Policy.MaxStoredRank then return nil end
    local chance=data.upgrade.successByRank and data.upgrade.successByRank[currentRank+1]
    if type(chance)~="number" or chance<0 or chance>100 or chance~=chance then return nil end
    return chance
end
function Policy.FailureRank(data,currentRank)
    local target=data.upgrade.failureRank
    if not Policy.ValidRank(target) or not Policy.ValidRank(currentRank) then return nil end
    -- A failed attempt can never improve an item, even with custom rules.
    return math.min(currentRank,target)
end
function Policy.Preset(data,slug,rank)
    if not Policy.ValidRank(rank) or rank==0 then return nil end
    local upgrades=data.upgrade
    local bindings=upgrades and upgrades.bindings
    local id=bindings and bindings[slug] and bindings[slug][tostring(rank)]
    if not id then return nil end
    for _,preset in ipairs(data.presets) do if preset.id==id then return preset.settings end end
    return nil
end
return table.freeze(Policy)
