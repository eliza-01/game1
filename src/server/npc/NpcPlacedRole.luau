--!strict
-- A visual role belongs to one placement, not to all copies of its asset.
-- Existing dialog/shop associations remain a separate legacy capability.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Language = require(ReplicatedStorage:WaitForChild("Game1Shared")
    :WaitForChild("localization"):WaitForChild("LanguageContract"))
local Catalog = require(script.Parent:WaitForChild("NpcCatalog"))
local Spawns = require(script.Parent:WaitForChild("NpcSpawnRegistry"))
local Placement = {}

local definitions = Spawns.definitions or {}
local roles, assignments, dialogs = Catalog.roles or {}, Catalog.assignments or {}, Catalog.dialogs or {}
local legacyCounts: {[string]: number} = {}
local unique: {[string]: any} = {}

function Placement.IsActive(record: any): boolean
    local place = tonumber(record.placeId) or 0
    if place ~= place or math.abs(place) == math.huge then place = 0 end
    place = math.floor(place)
    return record.enabled ~= false and (place == 0 or game.PlaceId == 0 or game.PlaceId == place)
end

for _, record in ipairs(Spawns.records or {}) do
    local id = record.npcDefinitionId
    local definition = definitions[id]
    if type(id) == "string" and definition and definition.assetSlug == record.monsterSlug and Placement.IsActive(record) then
        unique[id] = if unique[id] == nil then record else false
        if record.inheritLegacyDialog ~= false then legacyCounts[id] = (legacyCounts[id] or 0) + 1 end
    end
end

local function nonblank(value: any): string?
    if type(value) == "string" and value:find("%S") then return value end
    return nil
end

local function localized(key: any): string?
    if type(key) ~= "string" or key == "" then return nil end
    local value = Language.Translate("en-us",key)
    return if value ~= key then nonblank(value) else nil
end

function Placement.Resolve(definitionId: string?, slug: any, record: any?): any
    local definition = definitions[definitionId]
    if record and (record.npcDefinitionId ~= definitionId or record.monsterSlug ~= slug) then record = nil end
    local legacyId = if definitionId and record and record.inheritLegacyDialog ~= false and legacyCounts[definitionId] == 1
        then assignments[definitionId] else nil
    local legacyRole = if type(legacyId) == "string" then roles[legacyId] else nil
    local dialog = if type(legacyRole) == "table" and type(legacyRole.dialog) == "string" then dialogs[legacyRole.dialog] else nil
    local explicitRole = if record then record.roleId else nil
    local role = if explicitRole == nil then legacyRole elseif type(explicitRole) == "string" then roles[explicitRole] else nil
    local nameKey = if type(role) == "table" then role.nameKey else nil
    local roleName = localized(nameKey)
    local placedName = definition and nonblank(definition.name)
    local actorKey = if type(slug) == "string" and slug ~= "" and (roleName or not placedName) then "actors." .. slug else nil

    -- Managed roles explicitly define titleKey = "" when they have no title.
    -- Only a legacy role with no such field keeps the old placed caption.
    local titleKey = if type(role) == "table" then role.titleKey else nil
    local title = if titleKey == nil then (definition and nonblank(definition.title)) else localized(titleKey)
    return {
        nameKey = if roleName then nameKey else nil,
        actorKey = actorKey,
        fallback = roleName or placedName,
        titleKey = if title then nonblank(titleKey) else nil,
        title = title,
        dialogRoleId = if type(dialog) == "table" then legacyId else nil,
    }
end

function Placement.QuestName(definitionId: string): any
    local definition = definitions[definitionId]
    local identity = Placement.Resolve(definitionId, definition and definition.assetSlug, unique[definitionId] or nil)
    return {nameKey=identity.nameKey,actorKey=identity.actorKey,fallback=identity.fallback}
end

return table.freeze(Placement)
