-- Shared, lazy, horizontal broad phase. Exact distances and eligibility stay
-- with LOD, overhead and targeting. Static navigation roots are event-indexed;
-- moving assemblies refresh on query because physics need not emit CFrame signals.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Grid = require(Shared:WaitForChild("world"):WaitForChild("SpatialEnvelopeGrid"))
local Index = {}
local grid = Grid.new(64)
local folders, records, dirty, moving, oversized = {}, {}, {}, {}, {}
local serial = 0
local started = false
local function rootOf(model, name)
    local part = model:FindFirstChild(name)
    return part and part:IsA("BasePart") and part or nil
end
local function disconnect(list)
    for _, connection in ipairs(list) do connection:Disconnect() end
    table.clear(list)
end
local function remove(model)
    local record = records[model]
    if not record then return end
    records[model], dirty[model], moving[model], oversized[model] = nil, nil, nil, nil
    grid:Remove(model)
    disconnect(record.roots); disconnect(record.connections)
end
local function bind(model, record)
    disconnect(record.roots)
    local root = rootOf(model, "HumanoidRootPart")
    local collider = rootOf(model, "RootCollider")
    record.root, record.collider = root, collider
    local carrier = root or collider
    moving[model] = carrier and not carrier.Anchored or nil
    dirty[model] = true
    local function changed() if records[model] == record then dirty[model] = true end end
    local function rebind() if records[model] == record then bind(model, record) end end
    local function watch(part)
        table.insert(record.roots, part:GetPropertyChangedSignal("CFrame"):Connect(changed))
        table.insert(record.roots, part:GetPropertyChangedSignal("Size"):Connect(changed))
        table.insert(record.roots, part:GetPropertyChangedSignal("Anchored"):Connect(rebind))
    end
    if root then watch(root) end
    if collider and collider ~= root then watch(collider) end
end
local function add(model, folder)
    if not model:IsA("Model") or model.Parent ~= folder or records[model] then return end
    serial = serial + 1
    local record = {folder=folder, order=serial, roots={}, connections={}}
    records[model] = record
    local function topology(child)
        if records[model] == record and (child.Name == "HumanoidRootPart" or child.Name == "RootCollider") then bind(model, record) end
    end
    table.insert(record.connections, model.ChildAdded:Connect(topology))
    table.insert(record.connections, model.ChildRemoved:Connect(topology))
    bind(model, record)
end
local function unwatch(name)
    local state = folders[name]
    if not state then return end
    folders[name] = nil
    disconnect(state.connections)
    for model, record in pairs(records) do if record.folder == state.folder then remove(model) end end
end
local function watch(folder)
    if not folder:IsA("Folder") or (folder.Name ~= "Monsters" and folder.Name ~= "NPCs") then return end
    local name = folder.Name
    if folders[name] and folders[name].folder == folder then return end
    unwatch(name)
    local state = {folder=folder, connections={}}
    folders[name] = state
    table.insert(state.connections, folder.ChildAdded:Connect(function(model)
        if folders[name] == state then add(model, folder) end
    end))
    table.insert(state.connections, folder.ChildRemoved:Connect(function(model)
        if records[model] and records[model].folder == folder and model.Parent ~= folder then remove(model) end
    end))
    for _, model in ipairs(folder:GetChildren()) do add(model, folder) end
end
local function start()
    if started then return end
    started = true
    Workspace.ChildAdded:Connect(watch)
    Workspace.ChildRemoved:Connect(function(folder)
        for name, state in pairs(folders) do if state.folder == folder then unwatch(name) end end
    end)
    for _, name in ipairs({"Monsters", "NPCs"}) do
        local folder = Workspace:FindFirstChild(name)
        if folder then watch(folder) end
    end
end
local function refresh(model)
    local record = records[model]
    if not record or model.Parent ~= record.folder then grid:Remove(model); oversized[model] = nil; return end
    local root, collider = record.root, record.collider
    local carrier = root or collider
    if not carrier or carrier.Parent ~= model then grid:Remove(model); oversized[model] = nil; return end
    local p = carrier.Position
    local q = collider and collider.Parent == model and collider.Position or p
    local extent = collider and collider.Parent == model and collider.Size.Magnitude * 0.5 or 0
    local x0, x1 = math.min(p.X, q.X) - extent, math.max(p.X, q.X) + extent
    local z0, z1 = math.min(p.Z, q.Z) - extent, math.max(p.Z, q.Z) + extent
    -- Malformed/very large rigs stay conservative without allocating huge grids.
    if not (math.abs(x0)<math.huge and math.abs(x1)<math.huge and math.abs(z0)<math.huge and math.abs(z1)<math.huge)
        or x1-x0 > 512 or z1-z0 > 512 then
        oversized[model] = true; grid:Remove(model); return
    end
    oversized[model] = nil
    grid:SetBounds(model, x0, z0, x1, z1)
end
function Index.Query(origin, radius)
    start()
    for model in pairs(moving) do dirty[model] = true end
    local pending = dirty; dirty = {}
    for model in pairs(pending) do refresh(model) end
    local result = grid:QueryRadius(origin.X, origin.Z, radius)
    for model in pairs(oversized) do result[model] = true end
    return result
end
function Index.Ordered(origin, radius)
    local result = {}
    for model in pairs(Index.Query(origin, radius)) do result[#result+1] = model end
    table.sort(result, function(a,b) return records[a].order < records[b].order end)
    return result
end
return table.freeze(Index)
