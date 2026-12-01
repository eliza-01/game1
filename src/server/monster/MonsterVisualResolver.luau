-- Select a usable visual for a Database row; never substitute its balance identity.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local ServerStorage = game:GetService("ServerStorage")
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Catalog = require(Shared:WaitForChild("world"):WaitForChild("MnpcVisualCatalog"))
local Equipment = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcEquipmentService"))
local Resolver = {}
local required = {"walk", "run", "combat_idle", "attack", "death"}
local function templateOf(definition)
    local path = string.split(tostring(definition.serverStoragePath or ""), ".")
    if path[1] ~= "ServerStorage" then return nil end
    local current = ServerStorage
    for i = 2, #path do
        current = current:FindFirstChild(path[i])
        if not current then return nil end
    end
    if current:IsA("Model") then return current end
    return nil
end
local function usable(kind, definition, requireClips)
    if not definition or definition.status ~= "PUBLISHED" then return nil end
    local template = templateOf(definition)
    if not template then return nil end
    local equipment = kind == "NPC" and Equipment.Resolve(definition.slug) or nil
    local profile = Catalog.MonsterProfile(kind, definition.slug, equipment and equipment.weaponSet or "")
    if requireClips then
        for _, slot in ipairs(required) do
            local clips = profile and profile.slots and profile.slots[slot]
            local valid = false
            for _, clip in ipairs(clips or {}) do
                if tostring(clip.animationId or ""):match("^rbxassetid://%d+$") then valid = true; break end
            end
            if not valid then return nil end
        end
    end
    return {definition=definition, template=template, profile=profile, kind=kind, equipment=equipment}
end
function Resolver.Resolve(record)
    if record.balanceId and not record.testOwner then
        local row = Balance.Monster(record.balanceId)
        if not row then return nil end
        local assigned = Balance.MonsterModel(row.id)
        local direct
        if assigned then direct = Catalog.Model("Monster", assigned) else direct = Catalog.MatchMonster(row.nameEn) end
        local visual = usable("Monster", direct, true)
        if visual then return visual end
        local kind, slug = Balance.MonsterStub()
        visual = usable(kind, Catalog.Model(kind, slug), true)
        if visual then visual.stub = true end
        return visual
    end
    -- Preserve GP test and legacy slug-authored populations.
    return usable("Monster", Catalog.Model("Monster", tostring(record.monsterSlug or "")), false)
end
return table.freeze(Resolver)
