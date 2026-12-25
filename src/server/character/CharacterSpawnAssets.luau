local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterRegistry = require(Shared:WaitForChild("character"):WaitForChild("CharacterRegistry"))
local CharacterAssetTemplate = require(script.Parent:WaitForChild("CharacterAssetTemplate"))
local CharacterAssemblyBuilder = require(script.Parent:WaitForChild("CharacterAssemblyBuilder"))

local Assets = {}

local cache = ServerStorage:FindFirstChild("game1CharacterCache") or Instance.new("Folder")
cache.Name = "game1CharacterCache"
cache.Parent = ServerStorage

local function findArchetype(archetypeId: string?): any?
    if not archetypeId or archetypeId == "" then
        return nil
    end
    for _, row in ipairs(CharacterRegistry.archetypes or {}) do
        if tostring(row.id) == archetypeId then
            return row
        end
    end
    return nil
end

local function registeredAssetId(row: any?): number?
    -- A published rig and resolved v2 recipe are the only supported spawn source.
    if not row or row.visualMode ~= "assembly" then
        return nil
    end
    local recipe = row.assembly
    if not recipe or recipe.schema_version ~= 2 or recipe.ready ~= true or type(recipe.rig) ~= "table" then
        return nil
    end
    return tonumber(recipe.rig.asset_id)
end

function Assets.Select(requestedOverride: string?): (any?, number?, string, string, string?, string?, string?)
    local requestedId = tostring(requestedOverride or "")
    if requestedId == "" then
        local configured = if RunService:IsStudio()
            then CharacterRegistry.studioAdminArchetypeId or CharacterRegistry.defaultArchetypeId
            else CharacterRegistry.defaultArchetypeId
        requestedId = tostring(configured or "")
    end
    local row = findArchetype(requestedId)
    local assetId = registeredAssetId(row)
    if row and assetId then
        return row, assetId, tostring(row.id), tostring(row.displayName or row.id),
            requestedId, tostring(row.race or ""), tostring(row.gender or "")
    end
    local reason = if requestedId == "" then "no default/admin v2 assembly selected"
        else "assembly not ready or unavailable: " .. requestedId
    warn("[game1] no character can spawn:", reason)
    return row, nil, requestedId, reason, requestedId, nil, nil
end

local function loadAssetTemplate(assetId: number, cacheKey: string): Model?
    local cached = cache:FindFirstChild(cacheKey)
    if cached and cached:IsA("Model") then
        return cached
    end

    local template = CharacterAssetTemplate.Load(assetId)
    if not template then return nil end
    template.Name = cacheKey
    template.Parent = cache
    return template
end

-- Preview, gameplay and optional warm share the same component load owner.
local assetLoading: {[string]: boolean} = {}
local function getAssetTemplate(assetId: number, cacheKey: string): Model?
    local deadline = os.clock() + 15
    while assetLoading[cacheKey] and os.clock() < deadline do task.wait(0.05) end
    if assetLoading[cacheKey] then return nil end
    local cached = cache:FindFirstChild(cacheKey)
    if cached and cached:IsA("Model") then return cached end
    assetLoading[cacheKey] = true
    local ok, result = pcall(loadAssetTemplate, assetId, cacheKey)
    assetLoading[cacheKey] = nil
    if not ok then warn("[game1] character asset load failed", assetId, result); return nil end
    return result
end

function Assets.GetComponent(assetId: number): Model?
    return getAssetTemplate(assetId, "component-" .. tostring(assetId))
end

function Assets.Build(recipe: any): (boolean, any)
    return pcall(CharacterAssemblyBuilder.Build, recipe, Assets.GetComponent)
end

function Assets.TemplateFor(row: any?): (Model?, string?)
    if not row or row.visualMode ~= "assembly" or not row.assembly then
        return nil, "v2 assembled character is required"
    end
    local cacheKey = "assembly-" .. tostring(row.assembly.fingerprint)
    local cached = cache:FindFirstChild(cacheKey)
    if cached and cached:IsA("Model") then return cached end
    local ok, result = Assets.Build(row.assembly)
    if not ok then
        warn("[game1] character assembly failed", row.id, result)
        return nil, tostring(result)
    end
    local template = result :: Model
    template.Name = cacheKey
    template.Parent = cache
    return template
end

function Assets.IsAvailable(archetypeId: string): boolean
    local row = findArchetype(tostring(archetypeId or ""))
    return row ~= nil and registeredAssetId(row) ~= nil
end

function Assets.ListAvailable(): { any }
    local rows = {}
    for _, row in ipairs(CharacterRegistry.archetypes or {}) do
        if registeredAssetId(row) then
            table.insert(rows, row)
        end
    end
    return rows
end

return table.freeze(Assets)
