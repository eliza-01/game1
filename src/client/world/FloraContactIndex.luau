--!strict
-- Event-maintained spatial index of uncollidable authored flora. In Studio Play,
-- query actual visual MeshPart bounds; compiled Runtime MUST use the verified LOD
-- placement manifest because its visual MeshParts are stripped from Workspace.
-- No Touched, physics queries or per-frame scanning.
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local Options = require(Shared:WaitForChild("GameOptionsRegistry"))
local grass = (Options.assetMechanics or {}).grass_02 or {}
local grassEnabled = grass.enabled == true and grass.leafBurstEnabled == true
local Registry = require(World:WaitForChild("LocationAssetRegistry"))
local Contract = require(World:WaitForChild("LocationRuntimeManifestContract"))
local Physics = require(World:WaitForChild("MeshPhysicsCore"))
local Index = {}
local CELL = 32
local MAX_CELLS_PER_VOLUME = 100
local entries: {[Model]: {any}} = {}
local watched: {[Model]: RBXScriptConnection} = {}
local dirty: {[Model]: boolean} = {}
local compiledCount = 0
local buckets: {[string]: {[any]: boolean}} = {}
local started = false
local compiledTargets: {[string]: boolean} = {}
local residentExtras: {[string]: string} = {}
local function key(x: number, z: number, grassOnly: boolean): string
    return (grassOnly and "grass:" or "woody:") .. x .. ":" .. z
end
local function cell(x: number): number return math.floor(x / CELL) end
local function canonicalFlora(slug: any): string?
    if type(slug) ~= "string" then return nil end
    slug = (Registry.aliases or {})[slug] or slug
    local asset = Registry.assets[slug]
    if asset and asset.status == "PUBLISHED" and (asset.category == "tree" or asset.category == "bush"
        or (grassEnabled and slug == "grass_02" and asset.category == "grass")) then
        return slug
    end
    return nil
end
local function modelSlug(model: Model): string?
    return canonicalFlora(model:GetAttribute("Game1DecoAssetSlug"))
        or canonicalFlora(model:GetAttribute("LandscapeAssetSlug"))
end

local function insert(frame: CFrame, size: Vector3, model: Model?, slug: string): any?
    if size.X <= 0 or size.Y <= 0 or size.Z <= 0 then return nil end
    local r, u, l = frame.RightVector, frame.UpVector, frame.LookVector
    local ex = (math.abs(r.X)*size.X + math.abs(u.X)*size.Y + math.abs(l.X)*size.Z) / 2
    local ez = (math.abs(r.Z)*size.X + math.abs(u.Z)*size.Y + math.abs(l.Z)*size.Z) / 2
    local x0, x1 = cell(frame.Position.X-ex-5), cell(frame.Position.X+ex+5)
    local z0, z1 = cell(frame.Position.Z-ez-5), cell(frame.Position.Z+ez+5)
    if (x1-x0+1)*(z1-z0+1) > MAX_CELLS_PER_VOLUME then
        warn("[game1][flora] oversized contact volume skipped")
        return nil
    end
    local record = {frame = frame, size = size, model = model, grass = slug == "grass_02", cells = {}}
    for x = x0, x1 do
        for z = z0, z1 do
            local id = key(x, z, record.grass)
            buckets[id] = buckets[id] or {}
            buckets[id][record] = true
            table.insert(record.cells, id)
        end
    end
    return record
end
local function erase(record)
    for _, id in ipairs(record.cells) do
        local bucket = buckets[id]
        if bucket then
            bucket[record] = nil
            if not next(bucket) then buckets[id] = nil end
        end
    end
end
local function unregister(model: Model)
    local records = entries[model]
    if not records then return end
    entries[model] = nil
    for _, record in ipairs(records) do erase(record) end
end
local function register(model: Model)
    -- Streaming can deliver an empty Model, followed by separate MeshParts.
    -- Replace its old volumes when geometry arrives or leaves, not just once.
    unregister(model)
    if not model:IsDescendantOf(Workspace) then return end
    local slug = modelSlug(model)
    if not slug then return end
    if compiledTargets[slug] then
        -- A type may now contain both compiled and retained Extra placements.
        local id = model:GetAttribute("Game1DecoInstanceId")
        if type(id) ~= "string" or residentExtras[id] ~= slug then return end
    end
    local records = {}
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("MeshPart") and not Physics.IsLocationCarrier(part)
            and not Physics.IsCollider(part.Name) and part:GetAttribute("Game1DecoPhysicsOnly") ~= true then
            local record = insert(part.CFrame, part.Size, model, slug)
            if record then table.insert(records, record) end
        end
    end
    if #records > 0 then entries[model] = records end
end
local function schedule(model: Model)
    if dirty[model] then return end
    dirty[model] = true
    task.defer(function()
        if not dirty[model] then return end
        dirty[model] = nil
        if watched[model] then register(model) end
    end)
end
local function watch(model: Model)
    if watched[model] then return end
    watched[model] = model.AttributeChanged:Connect(function(name)
        if name == "Game1DecoAssetSlug" or name == "LandscapeAssetSlug" or name == "Game1DecoInstanceId" then schedule(model) end
    end)
end
local function unwatch(model: Model)
    local connection = watched[model]
    if connection then connection:Disconnect(); watched[model] = nil end
    dirty[model] = nil
    unregister(model)
end
local function geometryChanged(part: Instance)
    local node = part.Parent
    while node and node ~= Workspace do
        if node:IsA("Model") and (entries[node] or modelSlug(node)) then
            schedule(node)
        end
        node = node.Parent
    end
end

local function frame(values): CFrame
    return CFrame.new(table.unpack(values))
end
local function runtimeIndex(): boolean
    local marker = ReplicatedStorage:FindFirstChild(Contract.MarkerName)
    if not marker and not RunService:IsStudio() then
        -- The marker is replicated from the published Place, not synthesized
        -- locally. A short grace period prevents a streaming-order race.
        marker = ReplicatedStorage:WaitForChild(Contract.MarkerName, 5)
    end
    if not marker then return true end -- Studio Play, uncompiled authoring Place
    if not marker:IsA("StringValue") then
        warn("[game1][flora] invalid Runtime marker; skipping contact index")
        return false
    end
    local manifest, decodeError = Contract.ReadManifest(marker)
    local valid, reason = false, decodeError or "invalid Runtime data"
    if manifest then valid, reason = Contract.Validate(manifest, Registry) end
    if not valid then
        warn("[game1][flora] invalid Runtime manifest: " .. tostring(reason))
        return false
    end
    -- Only streamed slugs use compiled immutable volumes. LOD-disabled
    -- flora remain ordinary Workspace models and need Studio-style indexing.
    for _, slug in ipairs(manifest.targets) do compiledTargets[slug] = true end
    for _, placement in ipairs(manifest.residentExtras or {}) do residentExtras[placement.id] = placement.slug end
    for _, placement in ipairs(manifest.placements) do
        local slug = canonicalFlora(placement.slug)
        if slug then
            if placement.components then
                for _, component in ipairs(placement.components) do
                    if insert(frame(component.cframe), Vector3.new(table.unpack(component.size)), nil, slug) then compiledCount += 1 end
                end
            else
                if insert(frame(placement.cframe), Vector3.new(table.unpack(placement.size)), nil, slug) then compiledCount += 1 end
            end
        end
    end
    return true
end
local initialized = false
function Index.Stats(): (number, number, number)
    local models, volumes = 0, 0
    for _, records in pairs(entries) do models += 1; volumes += #records end
    return models, volumes, compiledCount
end
function Index.Start(): boolean
    if started then return initialized end
    started = true
    if not runtimeIndex() then return false end
    Workspace.DescendantAdded:Connect(function(obj)
        if obj:IsA("Model") then watch(obj); schedule(obj)
        elseif obj:IsA("MeshPart") then geometryChanged(obj) end
    end)
    Workspace.DescendantRemoving:Connect(function(obj)
        if obj:IsA("Model") then unwatch(obj)
        elseif obj:IsA("MeshPart") then geometryChanged(obj) end
    end)
    -- One initial inventory. Subsequent work is coalesced per changed model;
    -- no full Workspace scans during movement or render ticks.
    for _, object in ipairs(Workspace:GetDescendants()) do
        if object:IsA("Model") then watch(object); register(object) end
    end
    initialized = true
    local models, volumes, compiled = Index.Stats()
    print(("[game1][flora] contact index ready · %d live plants · %d mesh bounds · %d compiled bounds"):format(models, volumes, compiled))
    return true
end
-- The first value is an identity token, not a physics collider or Model.
-- The default query is unchanged (tree/bush); grass is a separate contact kind.
function Index.Find(point: Vector3, padding: number, grassOnly: boolean?): (any?, Vector3?)
    local bucket = buckets[key(cell(point.X), cell(point.Z), grassOnly == true)]
    if not bucket then return nil, nil end
    local nearest: any? = nil
    local contact: Vector3? = nil
    local best = math.huge
    for record in pairs(bucket) do
        local model = record.model
        if model and not model:IsDescendantOf(Workspace) then continue end
        local localPoint = record.frame:PointToObjectSpace(point)
        local half = record.size * 0.5
        local closest = Vector3.new(math.clamp(localPoint.X, -half.X, half.X),
            math.clamp(localPoint.Y, -half.Y, half.Y),
            math.clamp(localPoint.Z, -half.Z, half.Z))
        local distance = (localPoint - closest).Magnitude
        if distance <= padding and distance < best then
            nearest, contact, best = record, record.frame:PointToWorldSpace(closest), distance
        end
    end
    return nearest, contact
end
return table.freeze(Index)
