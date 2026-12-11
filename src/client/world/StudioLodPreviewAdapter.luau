-- Authoring Place presentation adapter. The production streamer owns the tick,
-- distance policy and budget; authoring meshes remain available for physics.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local World = ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("world")
local Contract = require(World:WaitForChild("StudioLodPreviewContract"))
local Policy = require(World:WaitForChild("LocationLodDistancePolicy"))
local Physics = require(World:WaitForChild("MeshPhysicsCore"))
local Registry = require(World:WaitForChild("LocationAssetRegistry"))
local ExtraSolid = require(World:WaitForChild("ExtraSolidAppearance"))
local LodAssembly = require(script.Parent:WaitForChild("LocationLodAssembly"))
local DebugIdentity = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("AppearanceDebugIdentity"))
local DebugAppearance = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("AppearanceDebugOverrides"))
local Adapter = {}
Adapter.__index = Adapter

local function owner(part)
    local node = part.Parent
    while node and node ~= Workspace do
        if node:IsA("Model") then
            local house = node:GetAttribute("Game1RealEstateSlug")
            if type(house) == "string" and house ~= "" then return node, house, true end
            local slug = node:GetAttribute("Game1DecoAssetSlug")
            if node:GetAttribute("LandscapeAuthoringTool") == "Game1LandscapePainter" then
                slug = node:GetAttribute("LandscapeAssetSlug")
            elseif node:GetAttribute("AuthoringTool") == "Game1LandscapePainter" then
                return nil
            end
            if type(slug) == "string" and slug ~= "" then
                return node, (Registry.aliases or {})[slug] or slug, false
            end
        end
        node = node.Parent
    end
    return nil
end
local function visual(part)
    return part:IsA("MeshPart") and not Physics.IsLocationCarrier(part)
        and not Physics.IsCollider(part.Name) and part:GetAttribute("Game1DecoPhysicsOnly") ~= true
end
local function restore(record)
    if record.clone then record.clone:Destroy(); record.clone = nil end
    for part, original in pairs(record.parts) do
        if part.Parent then part.LocalTransparencyModifier = original end
    end
    record.actual = nil
    record.assetId = nil
end

function Adapter.new(originalTransparency, paint)
    if not RunService:IsStudio() then return nil end
    local self = setmetatable({inventory={}, records={}, managed={}, pending={}, movingDirty={}, dirty=true, digest=nil}, Adapter)
    self.originalTransparency = originalTransparency
    self.paint = paint
    self.folder = Instance.new("Folder")
    self.folder.Name = "Game1StudioLodVisuals"
    self.folder.Parent = Workspace
    local function add(part)
        if visual(part) and not part:IsDescendantOf(self.folder) then
            local root, slug, house = owner(part)
            if root then
                self.inventory[part] = {root=root, slug=slug, house=house}
                self.dirty = true
            end
        end
    end
    self.addedConnection = Workspace.DescendantAdded:Connect(add)
    self.removingConnection = Workspace.DescendantRemoving:Connect(function(part)
        if self.inventory[part] then self.inventory[part] = nil; self.dirty = true end
    end)
    for _, part in ipairs(Workspace:GetDescendants()) do add(part) end
    local function bindMarker()
        local marker=ReplicatedStorage:FindFirstChild(Contract.Marker)
        if marker==self.marker then return end
        if self.markerValueConnection then self.markerValueConnection:Disconnect(); self.markerValueConnection=nil end
        self.marker=marker
        self.markerDirty=true
        if marker and marker:IsA("StringValue") then
            self.markerValueConnection=marker:GetPropertyChangedSignal("Value"):Connect(function()
                if self.marker==marker then self.markerDirty=true end
            end)
        end
    end
    local function markerChanged(child) if child.Name==Contract.Marker then bindMarker() end end
    self.markerAddedConnection=ReplicatedStorage.ChildAdded:Connect(markerChanged)
    self.markerRemovedConnection=ReplicatedStorage.ChildRemoved:Connect(markerChanged)
    bindMarker()
    return self
end

function Adapter:Owns(part) return self.managed[part] == true end

function Adapter:Refresh()
    if self.markerDirty then
        self.markerDirty=false
        local marker=self.marker
        local raw=if marker and marker:IsA("StringValue") then marker.Value else nil
        if raw ~= self.raw then
            self.raw=raw
            self.candidate=Contract.Read(marker)
            self.dirty=true
        end
    end
    local data = self.candidate
    local digest = data and data.digest or nil
    if digest ~= self.digest then self.dirty = true end
    if not self.dirty then return false end
    self.dirty = false
    self.digest = digest
    self.data = data
    -- Reconcile ownership by exact live Instance, never by name alone.
    self.pending={}
    local nextRecords = {}
    local nextManaged = {}
    for part, entry in pairs(self.inventory) do
        if not data or not part:IsDescendantOf(Workspace) then continue end
        local profile = if entry.house then data.houses[entry.slug] else data.locations[entry.slug]
        if not profile then continue end
        local spec = if entry.house then profile.parts[part.Name] else profile
        if not spec then continue end
        local key = if entry.house then part else entry.root
        local record = nextRecords[key]
        if not record then
            local old = self.records[key]
            record = {root=entry.root, slug=entry.slug, house=entry.house, parts={}, spec=spec, mode=profile.mode,
                actual=old and old.actual, desired=old and old.desired, assetId=old and old.assetId,
                clone=old and old.clone, assembly=old and old.assembly, visualCost=old and old.visualCost, distance=math.huge}
            nextRecords[key] = record
        end
        local old = self.records[key]
        record.parts[part] = if old and old.parts[part] ~= nil then old.parts[part] else self.originalTransparency(part)
        if not old or old.parts[part] == nil then record.actual = nil end
        nextManaged[part] = true
    end
    for key, record in pairs(nextRecords) do
        if not record.house and record.root:GetAttribute("Game1AppearanceOverride") == true then
            record.extraSolid = ExtraSolid.Capture(record.parts)
            if not record.extraSolid then
                -- UV/PBR/ambiguous appearance remains in its source instance.
                for part in pairs(record.parts) do nextManaged[part] = nil end
                nextRecords[key] = nil
            end
        end
    end
    for key, old in pairs(self.records) do
        self:_unwatch(old)
        local nextRecord = nextRecords[key]
        if not nextRecord then restore(old) else
            for part, original in pairs(old.parts) do
                if nextRecord.parts[part] == nil then
                    nextRecord.actual = nil
                    if part.Parent then part.LocalTransparencyModifier = original end
                end
            end
        end
    end
    self.records = nextRecords
    self.managed = nextManaged
    return true
end

function Adapter:Resolve(position)
    if not self.data then return end
    for _, record in pairs(self.records) do
        local part, count = nil, 0
        for mesh in pairs(record.parts) do part = mesh; count += 1 end
        record.source = if count == 1 then part else nil
        record.sourceParts = {}
        record.sourceNames = {}
        for mesh in pairs(record.parts) do
            table.insert(record.sourceParts, mesh)
            record.sourceNames[mesh.Name] = mesh
        end
        if record.mode == "off" then
            record.distance = 0
            record.desired = "FULL"
        elseif record.house then
            record.distance = Policy.SurfaceDistance(position, part.CFrame, part.Size)
            local spec = record.spec
            local mode = if record.mode == "lod1" and spec.assetId ~= "" then "lod1" else "full"
            record.desired = Policy.ResolveHouse(record.distance, record.desired, {
                mode=mode, lod1=spec.lod1, hide=spec.hide, hysteresis=self.data.hysteresis})
        else
            record.distance = (position - record.root:GetPivot().Position).Magnitude
            local mode = record.mode
            if record.spec.lod1 == "" then mode = "full"
            elseif mode == "lod2" and record.spec.lod2 == "" then mode = "lod1" end
            record.desired = Policy.Resolve(record.distance, record.desired, Policy.WithHysteresis(record.spec.distances, self.data.hysteresis), mode)
        end
        local id = if record.desired == "LOD1" then (if record.house then record.spec.assetId else record.spec.lod1)
            elseif record.desired == "LOD2" then record.spec.lod2 else nil
        if record.actual ~= record.desired or record.assetId ~= id then self.pending[record]=true else self.pending[record]=nil end
        if record.clone and not record.visualConnections then self:_watch(record) end
    end
end

local function copyAppearance(clone, source)
    DebugAppearance.Set(clone,"Color",DebugAppearance.Get(source,"Color"))
    DebugAppearance.Set(clone,"Material",DebugAppearance.Get(source,"Material"))
    clone.Transparency = source.Transparency
    DebugAppearance.Set(clone,"TextureContent",DebugAppearance.Get(source,"TextureContent"))
    DebugAppearance.Set(clone,"MaterialVariant",DebugAppearance.Get(source,"MaterialVariant"))
    clone.DoubleSided = source.DoubleSided
    clone.CastShadow = source.CastShadow
    clone.LocalTransparencyModifier = 0
    for _, child in ipairs(clone:GetChildren()) do
        if child:IsA("SurfaceAppearance") then child:Destroy() end
    end
    local surface = DebugAppearance.Surface(source)
    if surface then
        local copy = surface:Clone()
        if copy then copy.Parent = clone end
    end
end

function Adapter:Step(budget)
    if next(self.pending)==nil then return 0 end
    local cache = ReplicatedStorage:FindFirstChild(Contract.Cache)
    local ordered = {}
    for record in pairs(self.pending) do table.insert(ordered, record) end
    table.sort(ordered, function(a,b)
        local aUnload = a.desired == "UNLOADED" and a.actual ~= "UNLOADED"
        local bUnload = b.desired == "UNLOADED" and b.actual ~= "UNLOADED"
        if aUnload ~= bUnload then return aUnload end
        return a.distance < b.distance
    end)
    local changes = 0
    for _, record in ipairs(ordered) do
        if changes >= budget then break end
        local desired = record.desired
        local cost = 0
        for _ in pairs(record.parts) do cost += 1 end
        cost = math.min(budget, math.max(1, cost, record.visualCost or 1))
        local id = if desired == "LOD1" then (if record.house then record.spec.assetId else record.spec.lod1)
            elseif desired == "LOD2" then record.spec.lod2 else nil
        if desired == record.actual and id == record.assetId then self.pending[record]=nil; continue end
        local replacement = nil
        local assembly = false
        if id then
            local template = cache and cache:FindFirstChild(id)
            local templateCount = if template then LodAssembly.Count(template) else 0
            cost = math.min(budget, math.max(cost, templateCount))
            if changes + cost > budget then continue end
            if templateCount > 0 and record.failedTemplate ~= template then
                local ok, reason = pcall(function()
                    local asset = if not record.house then Registry.assets[record.slug] else nil
                    -- A known FULL set can arrive piecemeal through native streaming.
                    if asset then
                        for name in pairs(asset.meshOptions or {}) do
                            if name ~= "rig_carrier" and not Physics.IsCollider(name)
                                and not record.sourceNames[name] then return end
                        end
                    end
                    if record.extraSolid and not ExtraSolid.CanReduce(record.extraSolid,
                        LodAssembly.BuildMetadata(template), LodAssembly.AppearanceName) then
                        record.failedTemplate = template
                        return
                    end
                    if template:IsA("MeshPart") and record.source then
                        replacement = template:Clone()
                        replacement.Name = record.source.Name .. "__PreviewLOD"
                        replacement.CFrame = record.source.CFrame
                        replacement.Size = record.source.Size
                        if record.extraSolid then
                            ExtraSolid.Apply(replacement, ExtraSolid.Resolve(record.extraSolid, replacement, true, LodAssembly.AppearanceName))
                        else
                            copyAppearance(replacement, record.source)
                        end
                    elseif not record.house then
                        -- Only substitute once the complete known FULL set is
                        -- present (native streaming can deliver children late).
                        if not asset then return end
                        local assemblyError
                        replacement, assemblyError = LodAssembly.Create(template, record.root:GetPivot(), record.sourceParts, function(mesh)
                            if record.extraSolid then
                                ExtraSolid.Apply(mesh, ExtraSolid.Resolve(record.extraSolid, mesh, true, LodAssembly.AppearanceName))
                                return
                            end
                            local match = LodAssembly.AppearanceName(mesh, record.sourceNames)
                            if match then copyAppearance(mesh, record.sourceNames[match])
                            elseif record.source then copyAppearance(mesh, record.source)
                            else self.paint(mesh, asset, true) end
                        end)
                        if assemblyError then error(assemblyError) end
                        if replacement then
                            assembly = true
                            replacement.Name = record.root.Name .. "__PreviewLOD"
                        end
                    end
                    if replacement then
                        local group,key,label=DebugIdentity.Resolve(record.root,Workspace)
                        DebugIdentity.Mark(replacement,group,key,label)
                        replacement.Parent = self.folder
                    end
                end)
                if not ok then
                    if replacement then replacement:Destroy(); replacement = nil end
                    record.failedTemplate = template
                    warn("[game1][LOD preview] could not present " .. id .. ": " .. tostring(reason))
                end
            end
            if not replacement then
                -- Never hide FULL while a replacement is loading or invalid.
                desired = "FULL"
                id = nil
                if desired == record.actual then continue end
            end
        end
        if changes + cost > budget then continue end
        self:_unwatch(record)
        if record.clone then record.clone:Destroy() end
        record.clone = replacement
        record.assembly = assembly
        record.visualCost = if replacement then (if assembly then #replacement:GetChildren() else 1) else nil
        for part, original in pairs(record.parts) do
            if part:IsDescendantOf(Workspace) then
                part.LocalTransparencyModifier = if desired == "FULL" then original else 1
            end
        end
        record.actual = desired
        record.assetId = id
        if desired == record.desired then self.pending[record]=nil end
        if replacement then self:_watch(record) end
        changes += cost
    end
    return changes
end

function Adapter:_unwatch(record)
    for _,connection in ipairs(record.visualConnections or {}) do connection:Disconnect() end
    record.visualConnections=nil
    self.movingDirty[record]=nil
end
function Adapter:_watch(record)
    self:_unwatch(record)
    local connections={}
    record.visualConnections=connections
    local function dirty()
        if record.visualConnections==connections then self.movingDirty[record]=true end
    end
    for source in pairs(record.parts) do
        for _,property in ipairs({"CFrame","Size","Color","Material"}) do
            connections[#connections+1]=source:GetPropertyChangedSignal(property):Connect(dirty)
        end
    end
    dirty()
end
function Adapter:FollowMoving()
    for record in pairs(self.movingDirty) do
        self.movingDirty[record]=nil
        if record.clone and record.assembly and record.root:IsDescendantOf(Workspace) then
            record.clone:PivotTo(record.root:GetPivot())
        elseif record.clone and record.source and record.source:IsDescendantOf(Workspace) then
            record.clone.CFrame = record.source.CFrame
            record.clone.Size = record.source.Size
            DebugAppearance.Set(record.clone,"Color",DebugAppearance.Get(record.source,"Color"))
            DebugAppearance.Set(record.clone,"Material",DebugAppearance.Get(record.source,"Material"))
        end
    end
end
function Adapter:Destroy()
    for _,connection in ipairs({self.markerAddedConnection,self.markerRemovedConnection,self.markerValueConnection}) do connection:Disconnect() end
    if self.addedConnection then self.addedConnection:Disconnect(); self.addedConnection = nil end
    if self.removingConnection then self.removingConnection:Disconnect(); self.removingConnection = nil end
    for _, record in pairs(self.records) do self:_unwatch(record); restore(record) end
    self.records, self.inventory, self.managed = {}, {}, {}
    self.pending,self.movingDirty={},{}
    self.folder:Destroy()
end
return table.freeze(Adapter)
