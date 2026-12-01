-- Read-only shared model and animation catalogs. No instances or state.
local Shared = script.Parent.Parent
local Monster = Shared:WaitForChild("monster")
local Npc = Shared:WaitForChild("npc")
local models = {
    Monster = require(Monster:WaitForChild("MonsterRegistry")).monsters,
    NPC = require(Npc:WaitForChild("NpcRegistry")).npcs,
}
local animations = {
    Monster = require(Monster:WaitForChild("MonsterAnimationRegistry")).profiles,
    NPC = require(Npc:WaitForChild("NpcAnimationRegistry")).profiles,
}
local Compatibility = require(Shared:WaitForChild("animation"):WaitForChild("AnimationCompatibility"))
local Catalog = {}
local proxyProfiles = {}
local byName = {}
for _, candidate in pairs(models.Monster) do
    local name = string.lower(candidate.nameEn or "")
    if name ~= "" then
        if byName[name] ~= nil then byName[name] = false else byName[name] = candidate end
    end
end
function Catalog.Model(kind, slug)
    return models[kind] and models[kind][slug]
end
function Catalog.Profile(kind, slug)
    return animations[kind] and animations[kind][slug]
end
function Catalog.MonsterProfile(kind, slug, weaponSet)
    local profile = Catalog.Profile(kind, slug)
    if kind ~= "NPC" or not profile then return profile end
    local key = slug .. ":" .. weaponSet
    if proxyProfiles[key] then return proxyProfiles[key] end
    local slots = {}
    for slot, rows in pairs(profile.slots or {}) do
        local accepted = {}
        for _, row in ipairs(rows) do
            if Compatibility.Allowed(row, weaponSet) then table.insert(accepted, row) end
        end
        slots[slot] = table.freeze(accepted)
    end
    local result = table.freeze({slots=table.freeze(slots), skeletonSignature=profile.skeletonSignature})
    proxyProfiles[key] = result
    return result
end
function Catalog.MatchMonster(name)
    if type(name) ~= "string" or name == "" then return nil end
    return byName[string.lower(name)] or nil
end
return table.freeze(Catalog)
