-- Published-model provenance and shape policy for Location Assets.
-- Model Asset IDs identify immutable publications. A visual MeshId can stay
-- unchanged when a new publication adds a collider or other rig parts.
-- Used only by Location Place Registry; no geometry writes in this module.
local History = require(script.Parent.StudioPublishedMeshHistory)
local Published = {}

local function current(entry: any): any?
    for _, version in ipairs(entry.models) do
        if version.modelAssetId == entry.model then return version end
    end
    return nil
end

function Published.Current(entry: any): any?
    return current(entry)
end

function Published.VisualCurrent(entry: any, meshId: string): boolean
    local version = current(entry)
    if not version then return false end
    for _, mesh in ipairs(version.meshes) do
        if mesh.meshId == meshId and type(mesh.visualNames) == "table" and #mesh.visualNames > 0 then
            return true
        end
    end
    return false
end

function Published.CurrentShape(entry: any, root: Model?): boolean
    local version = current(entry)
    return root ~= nil and version ~= nil
        and (History.MatchesInventory(root, version)
            or History.MatchesRetiredStaticInventory(root, version, entry))
end

-- A stamped old Model ID is corroborating evidence only when its COMPLETE
-- MeshPart inventory matches the placed Model. Never trust a copied stamp alone.
function Published.ResolveOldVersion(entry: any, root: Model?, visualMeshId: string): (string, boolean)
    local matches = {}
    for _, version in ipairs(entry.models) do
        local found = false
        if root then
            found = History.MatchesInventory(root, version)
                or History.MatchesRetiredStaticInventory(root, version, entry)
        else
            for _, mesh in ipairs(version.meshes) do
                if mesh.meshId == visualMeshId and type(mesh.visualNames) == "table"
                    and #mesh.visualNames > 0 then
                    found = true
                    break
                end
            end
        end
        if found then table.insert(matches, version.modelAssetId) end
    end
    if #matches == 1 then return matches[1], false end
    if root and #matches > 1 then
        local stamped = tostring(root:GetAttribute("Game1DecoPublishedModelAssetId") or "")
        for _, candidate in ipairs(matches) do
            if candidate == stamped then return candidate, false end
        end
    end
    return "", true
end

-- Shared visual Mesh IDs do not identify a slug. Only a managed placement
-- with matching slug/alias, a uniquely owned historical Model ID and its
-- complete published geometry can disambiguate it. Names/textures alone
-- are editable and are never permission to Repair or Sync.
function Published.ResolveSharedOwner(root, owners)
    local claim = root:GetAttribute("Game1DecoAssetSlug")
    local stamp = tostring(root:GetAttribute("Game1DecoPublishedModelAssetId") or "")
    local placementId = tostring(root:GetAttribute("Game1DecoInstanceId") or "")
    if stamp == "" or placementId == "" then return nil end
    local found, publication
    for _, entry in ipairs(owners) do
        for _, version in ipairs(entry.models) do
            if version.modelAssetId == stamp then
                if found then return nil end
                found, publication = entry, version
            end
        end
    end
    if not found then return nil end
    local claimed = claim == found.slug
    for _, alias in ipairs(found.aliases or {}) do
        if claim == alias then claimed = true end
    end
    if not claimed then return nil end
    if History.MatchesInventory(root, publication)
        or History.MatchesRetiredStaticInventory(root, publication, found) then
        return found
    end
    return nil
end

return table.freeze(Published)
