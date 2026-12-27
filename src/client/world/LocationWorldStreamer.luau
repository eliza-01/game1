-- Client-only visual ownership. Server-owned placement roots/collision Parts are NEVER modified.
-- Uses immutable compiler snapshot positions; no per-placement server visual clones.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
local Stats = game:GetService("Stats")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local SpatialRoot = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local WorldWarp = require(Shared:WaitForChild("character"):WaitForChild("CharacterWorldWarp"))
local Options = require(Shared:WaitForChild("GameOptions"))
local ObservationGate = require(script.Parent:WaitForChild("LodObservationGate"))
local LocalState = require(script.Parent:WaitForChild("LodLocalState"))
local Paths = require(script.Parent:WaitForChild("LodPathBindings"))
local Registry = require(World:WaitForChild("LocationAssetRegistry"))
local Contract = require(World:WaitForChild("LocationRuntimeManifestContract"))
local Policy = require(World:WaitForChild("LocationLodDistancePolicy"))
local HouseVisualAdapter = require(script.Parent:WaitForChild("HouseVisualAdapter"))
local LocationCompositeEffects = require(script.Parent:WaitForChild("LocationCompositeEffects"))
local LocationCompositeVisual = require(script.Parent:WaitForChild("LocationCompositeVisual"))
local LodAssembly = require(script.Parent:WaitForChild("LocationLodAssembly"))
local StaticPlacementIndex = require(script.Parent:WaitForChild("StaticPlacementIndex"))
local LocationLodCandidates = require(script.Parent:WaitForChild("LocationLodCandidates"))
local LodThresholdCache = require(script.Parent:WaitForChild("LodThresholdCache"))
local LodTransitionQueue = require(script.Parent:WaitForChild("LodTransitionQueue"))
local LodPrototypeCache = require(script.Parent:WaitForChild("LodPrototypeCache"))
local LodRuntimeWork = require(script.Parent:WaitForChild("LodRuntimeWork"))
local LodLoadPriority = require(script.Parent:WaitForChild("LodLoadPriority"))
local LodAssetReadiness = require(script.Parent:WaitForChild("LodAssetReadiness"))
local AssetMeshPreloader = require(script.Parent.Parent:WaitForChild("AssetMeshPreloader"))
local LodDiagnostics = require(script.Parent:WaitForChild("LodDiagnostics"))
local Appearance = require(World:WaitForChild("RuntimeVisualAppearance"))
local ExtraSolid = require(World:WaitForChild("ExtraSolidAppearance"))
local MnpcLodController = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcLodController"))
local DebugIdentity = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("AppearanceDebugIdentity"))
local EffectDistances = require(script.Parent:WaitForChild("WorldEffectDistances"))
local RemoteCharacterLod = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("RemoteCharacterLod"))
local CharacterDistances = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterLodDistances"))
local WorldEffectLod = require(script.Parent:WaitForChild("WorldEffectLod"))
local Streamer = {}
local started = false
local active = nil
local READINESS_INTERVAL = 0.25 -- bounded dependency/queue retry, not distance observation
local EMPTY_STATS = {}
local MAX_CHANGES_PER_TICK = 8 -- Studio authoring preview only; Runtime uses per-frame work units
local VISUAL_TAG = "Game1DistanceVisual"
local EXTRA_VISUAL_TAG = "Game1ExtraRangeVisual"
local EXTRA_HIDE = "Game1ExtraRangeHide"
local visualDirty = {} -- authored visibility changes, independent of movement

local visuals = {} -- CollectionService-maintained, never rescanned in Heartbeat
local function addVisual(part)
    if not part:IsDescendantOf(Workspace) then return end
    if not part:IsA("MeshPart") and not (part:IsA("BasePart") and CollectionService:HasTag(part, EXTRA_VISUAL_TAG)) then return end
    if visuals[part] ~= nil then return end
    local record = {visible = nil, original = part.LocalTransparencyModifier, connections={}}
    visuals[part] = record
    local function dirty() if visuals[part]==record then visualDirty[part]=record end end
    record.connections[1]=part:GetAttributeChangedSignal("Game1VisualDistanceStuds"):Connect(dirty)
    record.connections[2]=part.AncestryChanged:Connect(dirty)
    record.connections[3]=part:GetPropertyChangedSignal("Size"):Connect(dirty)
    record.connections[4]=part:GetPropertyChangedSignal("CFrame"):Connect(dirty)
    record.connections[5]=part:GetAttributeChangedSignal(EXTRA_HIDE):Connect(dirty)
    -- Distance tags are authored static meshes. Movable house parts are
    -- resolved by the Studio preview or Runtime proxy adapter.
    dirty()
end
local function removeVisual(part)
    local record = visuals[part]
    if not record then return end
    visuals[part] = nil
    visualDirty[part] = nil
    for _, connection in ipairs(record.connections) do connection:Disconnect() end
    -- Restore if a streamed part moves outside Workspace but later returns.
    if part.Parent then
        part.LocalTransparencyModifier = record.original
    end
end
local function sampleVisuals(position, preview, diagnostics, full)
    local batch = if full then visuals else visualDirty
    visualDirty = {}
    for part, record in batch do
        if diagnostics.enabled then diagnostics:Add("taggedVisualVisits") end
        if not part:IsDescendantOf(Workspace) then
            removeVisual(part)
            continue
        end
        if preview and preview:Owns(part) then record.visible = nil; continue end
        local extra = CollectionService:HasTag(part, EXTRA_VISUAL_TAG)
        local distanceLimit = part:GetAttribute(EXTRA_HIDE)
        local extraValid = extra and type(distanceLimit) == "number" and distanceLimit % 1 == 0
            and distanceLimit >= 20 and distanceLimit <= 10000
        if not extraValid then distanceLimit = part:GetAttribute("Game1VisualDistanceStuds") end
        if typeof(distanceLimit) ~= "number" or distanceLimit < 20 or distanceLimit > (extraValid and 10000 or 1000) then
            -- StreamingEnabled may replicate the tag before its attributes.
            -- Keep the subscription alive until the authoritative range arrives.
            if record.visible == false then
                part.LocalTransparencyModifier = record.original
                record.visible = nil
            end
            continue
        end
        -- Distance to the actual rotated mesh bounding box, not its far-away pivot.
        local localPosition = part.CFrame:PointToObjectSpace(position)
        local half = part.Size * 0.5
        local delta = Vector3.new(math.max(math.abs(localPosition.X) - half.X, 0),
            math.max(math.abs(localPosition.Y) - half.Y, 0),
            math.max(math.abs(localPosition.Z) - half.Z, 0))
        local visible = if extraValid then Policy.WithinRange(delta.Magnitude, record.visible, distanceLimit, 10)
            else Policy.VisualWithin(delta.Magnitude, record.visible, distanceLimit)
        if record.visible ~= visible then
            part.LocalTransparencyModifier = if visible then record.original else 1
            record.visible = visible
        end
    end
end

local function transform(values)
    return CFrame.new(table.unpack(values))
end

local function componentsSignature(components)
    if not components then return nil end
    local names = {}
    for _, component in ipairs(components) do table.insert(names, component.name) end
    return table.concat(names, "\30")
end

local missingAppearance = {}
local function paint(mesh, asset, reduced)
    -- The per-mesh selection is shared with registered Location Assets.
    local override = if typeof(asset.meshOptions) == "table" then asset.meshOptions[mesh.Name] else nil
    if reduced and not override and typeof(asset.meshOptions) == "table" then
        local name = LodAssembly.AppearanceName(mesh, asset.meshOptions)
        override = name and asset.meshOptions[name]
        if not override then
            local only, count = nil, 0
            for _, options in pairs(asset.meshOptions) do only = options; count += 1 end
            if count == 1 then override = only
            elseif count > 1 then
                -- No arbitrary first material on a multi-material LOD. Keep
                -- the publication appearance and diagnose an unmapped name.
                local key = asset.slug .. "/" .. mesh.Name
                if not missingAppearance[key] then
                    missingAppearance[key] = true
                    warn("[game1][LOD] no FULL appearance match: " .. key)
                end
                return
            end
        end
    end
    local settings = if typeof(override) == "table" and override.appearanceMode then override else asset
    local ok = Appearance.Apply(mesh, {
        mode = settings.appearanceMode, -- includes material_atlas
        material = settings.visualMaterial,
        color = settings.visualColor,
        textureId = settings.texture_asset_id or asset.textureAssetId,
        alpha = settings.alphaEnabled == true,
    })
    if typeof(settings.doubleSided) == "boolean" then mesh.DoubleSided = settings.doubleSided end
    if not ok then warn("[game1][LOD] invalid runtime visual appearance: " .. mesh.Name) end
end

local function available(record, status, candidate, metadata, level)
    if status ~= "ready" or not candidate or not metadata then return false end
    local failed = record.failedAssemblies and record.failedAssemblies[level]
    local failedGeneration = record.failedAssemblyGenerations and record.failedAssemblyGenerations[level]
    if failed == candidate and failedGeneration == metadata.generation then return false end
    if level == "FULL" then
        if record.components then
            return candidate:IsA("Model") and metadata.kind == "composite"
        end
        return candidate:IsA("MeshPart") and metadata.kind == "meshpart"
    end
    if record.extraSolid and not ExtraSolid.CanReduce(record.extraSolid, metadata, LodAssembly.AppearanceName) then
        -- Cache the rejected generation in the existing assembly failure map;
        -- the next valid level (or FULL) is chosen by the same scheduler.
        record.failedAssemblies = record.failedAssemblies or {}
        record.failedAssemblyGenerations = record.failedAssemblyGenerations or {}
        record.failedAssemblies[level] = candidate
        record.failedAssemblyGenerations[level] = metadata.generation
        return false
    end
    return metadata.count > 0 and (candidate:IsA("MeshPart") or candidate:IsA("Model"))
end


function Streamer.Start()
    if started then return end
    started = true
    -- Shared visual distance owner: CollectionService supplies exact MeshParts,
    -- while Location LOD continues to use its existing manifest snapshot.
    local visualAddedConnection = CollectionService:GetInstanceAddedSignal(VISUAL_TAG):Connect(addVisual)
    local function tagRemoved(part, otherTag)
        if part:IsDescendantOf(Workspace) and CollectionService:HasTag(part, otherTag) then
            local record = visuals[part]
            if record then visualDirty[part] = record end
        else removeVisual(part) end
    end
    local visualRemovedConnection = CollectionService:GetInstanceRemovedSignal(VISUAL_TAG):Connect(function(part)
        tagRemoved(part, EXTRA_VISUAL_TAG)
    end)
    local extraAddedConnection = CollectionService:GetInstanceAddedSignal(EXTRA_VISUAL_TAG):Connect(function(part)
        addVisual(part)
        if visuals[part] then visualDirty[part] = visuals[part] end
    end)
    local extraRemovedConnection = CollectionService:GetInstanceRemovedSignal(EXTRA_VISUAL_TAG):Connect(function(part)
        tagRemoved(part, VISUAL_TAG)
    end)
    for _, part in ipairs(CollectionService:GetTagged(VISUAL_TAG)) do addVisual(part) end
    for _, part in ipairs(CollectionService:GetTagged(EXTRA_VISUAL_TAG)) do addVisual(part) end

    local manifest = nil
    local marker = ReplicatedStorage:FindFirstChild(Contract.MarkerName)
    if marker and marker:IsA("StringValue") then
        local candidate, decodeError = Contract.ReadManifest(marker)
        local valid, reason = false, decodeError or "invalid JSON"
        if candidate then valid, reason = Contract.Validate(candidate, Registry) end
        if valid then
            manifest = candidate
        else
            warn("[game1][LOD] client refused manifest: " .. tostring(reason))
        end
    elseif marker then
        warn("[game1][LOD] bad runtime marker")
    end

    local folder = nil
    local records = {}
    local composites = {}
    local candidates = nil
    local queue = nil
    local prototypeCache = nil
    local prototypeChangedConnection = nil
    local runtimeWork = LodRuntimeWork.new()
    local loadPriority = LodLoadPriority.new(os.clock)
    local diagnostics = LodDiagnostics.new()
    local localState=LocalState.new()
    local paths=Paths.new(function() if diagnostics.enabled then diagnostics:Add("compositePathEvents") end end)
    local function markDirty(record) localState:Mark(record) end
    runtimeWork.diagnostics = diagnostics
    if manifest then
        folder = Instance.new("Folder")
        folder.Name = Contract.VisualFolder
        folder.Parent = Workspace -- locally created; never server-owned
        for _, row in ipairs(manifest.placements) do
            table.insert(records, {
                order = #records + 1, id = row.id, slug = row.slug, pivot = Vector3.new(row.pivot[1], row.pivot[2], row.pivot[3]),
                cframe = transform(row.cframe), size = Vector3.new(table.unpack(row.size)),
                pivotFrame = transform(row.pivot),
                mode = manifest.modes[row.slug], distances = Policy.WithHysteresis(manifest.assetDistances[row.slug], manifest.hysteresis), desired = nil, actual = "UNLOADED", part = nil, distance = math.huge,
                modelPath = row.modelPath, components = row.components, extraSolid = row.extraSolid,
                componentContract = componentsSignature(row.components),
                prototypeDirty = true, prototypeDesired = nil, prototypeActual = nil,
                actualPrototype = nil, actualPrototypeGeneration = nil,
            })
            local record = records[#records]
            record.fullBounds = {{CFrame=record.cframe, Size=record.size}}
            if row.components then
                table.insert(composites, record)
                record.fullBounds = {}
                for _, component in ipairs(row.components) do
                    table.insert(record.fullBounds, {CFrame=transform(component.cframe), Size=Vector3.new(table.unpack(component.size))})
                end
            end
        end
        queue = LodTransitionQueue.new(LocationLodCandidates.SortTransitions)
        queue.diagnostics = diagnostics
        prototypeCache = LodPrototypeCache.new(ReplicatedStorage, Contract.TemplateFolder, LodAssembly)
        local dependentsByName = {}
        for _, record in ipairs(records) do
            for _, variantName in ipairs({"FULL", "LOD1", "LOD2"}) do
                local name = record.slug .. "__" .. variantName
                local dependents = dependentsByName[name]
                if not dependents then
                    dependents = {}
                    dependentsByName[name] = dependents
                end
                dependents[record] = true
            end
        end
        prototypeChangedConnection = prototypeCache:ConnectChanged(function(name)
            for record in pairs(dependentsByName[name] or {}) do
                record.prototypeDirty = true
                record.prototypeEpoch = (record.prototypeEpoch or 0) + 1
                markDirty(record)
            end
        end)
    end
    EffectDistances.Configure(manifest)
    CharacterDistances.Configure(manifest)
    local worldEffects = WorldEffectLod.new(Workspace)
    local observeEffects = PerformanceProbe.Wrap("World.EffectDistance", function(position) worldEffects:Observe(position) end)
    local compositeEffects = if manifest then LocationCompositeEffects.new(Workspace, composites, diagnostics, paths, worldEffects) else nil
    local houseAdapter = nil
    local settlementChanged=false
    if manifest and manifest.houses then
        houseAdapter = HouseVisualAdapter.new(manifest.houses, prototypeCache, manifest.hysteresis, records, paths, markDirty)
        houseAdapter.requests.diagnostics = diagnostics
        houseAdapter.bindings.diagnostics = diagnostics
    end
    if manifest then
        candidates = LocationLodCandidates.new(StaticPlacementIndex.new(records))
        for _,record in ipairs(composites) do LocationCompositeVisual.Register(record,paths,markDirty) end
        paths:Start(Workspace)
        if houseAdapter then
            houseAdapter:BindSettlement(marker,function(record)
                settlementChanged=true
                localState.dirty[record]=true
                if record.houseActive==false then queue:Remove(record) end
            end,function(part) runtimeWork:Retire(part) end)
        end
    end
    local preview = nil
    if not marker and RunService:IsStudio() then
        preview = require(script.Parent:WaitForChild("StudioLodPreviewAdapter")).new(function(part)
            local record = visuals[part]
            return if record then record.original else part.LocalTransparencyModifier
        end, paint)
    end
    local settings=Options.StaticWorldLodSettings()
    local gate=ObservationGate.new(settings,LodLoadPriority.BandStuds*2)
    local nextReadiness=0
    local lastWarning = 0
    local priorityPosition = nil -- accepted observation, not a per-frame sample
    local player = Players.LocalPlayer
    local function priorityAnchor()
        local stage = player:GetAttribute("CharacterCreationStatus")
        local root = SpatialRoot.Get(player)
        if (stage == nil or stage == "world") and root then
            return root.Position, root
        end
        return nil, nil
    end
    local function updateMembership(record)
        localState:Update(record,queue)
        candidates:Update(record)
    end
    local function watchBundle(record)
        if record.bundleConnection then record.bundleConnection:Disconnect(); record.bundleConnection=nil end
        local part=record.part
        if part then
            record.bundleConnection=part.AncestryChanged:Connect(function()
                if record.part==part and not part:IsDescendantOf(Workspace) then markDirty(record) end
            end)
        end
    end
    local assetReadiness = LodAssetReadiness.new(AssetMeshPreloader.PreloadVisual, task.spawn, os.clock, function(reason)
        warn("[game1][LOD] " .. reason)
    end)
    local callbacks = {}
    function callbacks.ready(transition, job)
        return assetReadiness:Ready(job)
    end
    local function loadInProgress(record)
        local work = runtimeWork.active
        if work and work.entry.record == record then return true end
        local slot = record.house and houseAdapter.requests.slots[record]
        return slot and not slot.cancelled and os.clock() - slot.startedAt < LodLoadPriority.StagingWaitSeconds
    end
    function callbacks.valid(transition, job)
        local record = transition.record
        if queue.entries[record] ~= transition or transition.desired ~= record.desired
            or transition.actual ~= record.actual or (transition.attemptTick == queue.tick and not job) then return false end
        if transition.variant ~= "UNLOADED" and not loadPriority:Allows(record) then return false end
        -- Desired is authoritative at the last accepted player sample. A
        -- sub-threshold live movement cannot invalidate a stationary queue.
        if not gate.root then return false end
        if transition.prototype then
            local cacheFolder = prototypeCache:Folder()
            if not cacheFolder or transition.prototype.Parent ~= cacheFolder then return false end
        end
        if record.house then return houseAdapter:Valid(transition, job) end
        if transition.epoch ~= (record.prototypeEpoch or 0) then return false end
        if job and job.root and not LocationCompositeVisual.RootAlive(job, record) then return false end
        return true
    end
    function callbacks.prepare(transition)
        queue:Attempted(transition)
        transition.attemptTick = queue.tick
        local record, variant, prototype = transition.record, transition.variant, transition.prototype
        if record.house then return houseAdapter:Prepare(transition) end
        local asset = Registry.assets[record.slug]
        local job, reason
        local function paintPlacement(mesh, definition, reduced)
            if record.extraSolid then
                ExtraSolid.Apply(mesh, ExtraSolid.Resolve(record.extraSolid, mesh, reduced, LodAssembly.AppearanceName))
            else
                paint(mesh, definition, reduced)
            end
        end
        if variant ~= "FULL" and (record.components or prototype:IsA("Model")) then
            job, reason = LodAssembly.Prepare(prototype, record.pivotFrame, record.fullBounds, function(mesh)
                paintPlacement(mesh, asset, true)
            end, transition.metadata)
        elseif prototype:IsA("MeshPart") then
            job = LodAssembly.PrepareSingle(prototype, record, function(mesh)
                paintPlacement(mesh, asset, variant ~= "FULL")
            end)
        elseif variant == "FULL" and record.components then
            job, reason = LocationCompositeVisual.Prepare(prototype, record, paintPlacement, asset, transition.metadata)
        end
        return job, reason, reason == "root unavailable" or reason == "component unavailable"
    end
    function callbacks.failed(transition, reason, retryable)
        local record, variant, prototype = transition.record, transition.variant, transition.prototype
        transition.attemptTick = queue.tick
        if record.house then houseAdapter:Failed(transition, reason, retryable); return end
        if retryable then return end
        record.failedAssemblies = record.failedAssemblies or {}
        record.failedAssemblies[variant] = prototype
        record.failedAssemblyGenerations = record.failedAssemblyGenerations or {}
        record.failedAssemblyGenerations[variant] = transition.metadata and transition.metadata.generation
        record.prototypeDirty = true
        markDirty(record)
        queue:Remove(record)
        warn("[game1][LOD] assembly placement failed: " .. record.slug .. " " .. tostring(reason))
    end
    function callbacks.commit(transition, job, work)
        local record, variant, prototype = transition.record, transition.variant, transition.prototype
        if record.house then
            local ok, reason, retryable = houseAdapter:Commit(transition, job, work)
            if ok then queue:Remove(record); updateMembership(record) end
            return ok, reason, retryable
        end
        local replacement = job and job.bundle
        if replacement then
            local ok, bound = pcall(function()
                if job.root and not LocationCompositeVisual.BindForCommit(job, record) then return false end
                if not job.root then replacement.Name = record.slug .. "__" .. record.id end
                local key,label=DebugIdentity.LocationKey(record.id),record.slug.." / "..record.id
                if job.root then
                    label=job.root:GetFullName()
                    DebugIdentity.Mark(job.root,"Location / "..record.slug,key,label)
                end
                DebugIdentity.Mark(replacement,"Location / "..record.slug,key,label)
                replacement.Parent = job.root or folder
                return true
            end)
            if not ok then return false, bound, false end
            if not bound then return false, "component unavailable at commit", true end
            job:Release()
        end
        -- No yield between publishing the new bundle and detaching the old one.
        -- Only local visual bundles enter retirement, never the technical root.
        if record.bundleConnection then record.bundleConnection:Disconnect(); record.bundleConnection=nil end
        if record.part then work:Retire(record.part) end
        record.part = replacement
        record.detached = nil
        record.bindingInvalid = nil
        record.actual = if replacement then variant else "UNLOADED"
        record.actualPrototype = if replacement then prototype else nil
        record.actualPrototypeGeneration = if replacement then transition.metadata.generation else nil
        if replacement and record.failedAssemblies then
            record.failedAssemblies[variant] = nil
            if record.failedAssemblyGenerations then record.failedAssemblyGenerations[variant] = nil end
        end
        record.prototypeResolvedActual = record.actual
        record.prototypeActual = record.actual
        queue:Remove(record)
        watchBundle(record)
        updateMembership(record)
        if record.components then compositeEffects:ActualChanged(record) end
        return true
    end
    local function sampleWork(dt, stats, captureStart)
        if not diagnostics.enabled or not captureStart then return end
        diagnostics:Frame(dt, stats, os.clock()-captureStart)
        diagnostics:Peak("pendingAsync", houseAdapter and houseAdapter.requests.count or 0)
        diagnostics:Peak("stagingInstances", runtimeWork.active and #runtimeWork.active.job.owned or 0)
        diagnostics:Peak("retiredBundles", #runtimeWork.retired)
    end
    callbacks.prepare = PerformanceProbe.Wrap("LOD.Prepare", callbacks.prepare)
    callbacks.commit = PerformanceProbe.Wrap("LOD.Commit", callbacks.commit)
    local stepWork = PerformanceProbe.Wrap("LOD.Work", function() return runtimeWork:Step(callbacks) end)
    local followMoving = PerformanceProbe.Wrap("LOD.HouseMoving", function() houseAdapter:FollowMoving() end)
    local sampleDistanceVisuals = PerformanceProbe.Wrap("LOD.DistanceVisuals", sampleVisuals)
    local mnpc = MnpcLodController.new()
    local stepMnpc = PerformanceProbe.Wrap("LOD.Mnpc", function(controller, dt) controller:Step(dt) end)
    local observeHouse=PerformanceProbe.Wrap("LOD.HouseObserve",function(record,previousDesired)
        houseAdapter:Observe(record,previousDesired,queue)
    end)
    local reconcileRecord=function(record,previousDesired)
        if record.house then
            observeHouse(record, previousDesired)
            return
        end
        if record.desired ~= previousDesired then record.prototypeDirty = true end
        -- Roblox native streaming can independently remove the parent
        -- technical Model. Recover when that root later streams back in.
        if record.part and not record.detached and not record.part:IsDescendantOf(Workspace) then
            -- Retain ownership until the bounded retirement path disposes it.
            if record.bundleConnection then record.bundleConnection:Disconnect(); record.bundleConnection=nil end
            if record.part.Parent then record.part.Parent = nil end
            record.detached = true
            record.actual = "UNLOADED"
            if record.components then compositeEffects:ActualChanged(record) end
            record.actualPrototype = nil
            record.actualPrototypeGeneration = nil
            record.prototypeDirty = true
        end
        if record.prototypeDirty or record.prototypeDesired ~= record.desired
            or record.prototypeActual ~= record.actual then
            record.prototypeDirty = false
            record.prototypeDesired = record.desired
            record.prototypeActual = record.actual
            local variant = record.desired
            local prototype, metadata = nil, nil
            local retryPrototypes = false
            local status = "missing"
            if variant ~= "UNLOADED" then
                status, prototype, metadata = prototypeCache:Resolve(
                    record.slug .. "__" .. variant, variant, record.components, record.componentContract)
                retryPrototypes = prototypeCache:NeedsRetry(record.slug .. "__" .. variant,variant,record.components,record.componentContract,status)
            end
            if variant ~= "UNLOADED" and not available(record, status, prototype, metadata, variant) then
                prototype, metadata = nil, nil
                -- Preserve the existing fallback order. Cache readiness is
                -- structural and shared; the placement contract stays local.
                for _, fallback in ipairs({"LOD1", "FULL"}) do
                    local fallbackComponents = if fallback == "FULL" then record.components else nil
                    local fallbackContract = if fallback == "FULL" then record.componentContract else nil
                    local fallbackStatus, candidate, candidateMetadata = prototypeCache:Resolve(
                        record.slug .. "__" .. fallback, fallback, fallbackComponents, fallbackContract)
                    if prototypeCache:NeedsRetry(record.slug .. "__" .. fallback,fallback,fallbackComponents,fallbackContract,fallbackStatus) then
                        retryPrototypes = true
                    end
                    if available(record, fallbackStatus, candidate, candidateMetadata, fallback) then
                        prototype, metadata, variant = candidate, candidateMetadata, fallback
                        break
                    end
                end
                if not prototype then
                    if record.part and not record.detached then
                        record.prototypeDirty = retryPrototypes
                        queue:Remove(record)
                        return
                    end
                    variant = "UNLOADED"
                end
            end
            local force = (variant == "UNLOADED" and record.detached == true)
                or (variant == record.actual and record.part ~= nil and prototype ~= nil
                and (record.actualPrototype ~= prototype
                    or record.actualPrototypeGeneration ~= metadata.generation or (variant == "FULL" and record.bindingInvalid == true)))
            record.prototypeDirty = retryPrototypes
            queue:Set(record, variant, prototype, metadata, force)
            if queue.entries[record] then queue.entries[record].epoch = record.prototypeEpoch or 0 end
        end
    end
    local resolveDistances=PerformanceProbe.Wrap("LOD.DistanceEvaluation",function(localRecords,position,forced,batch)
        local displacements={}
        for _,record in ipairs(localRecords) do
            local previous=record.desired
            local resolved=false
            if record.houseActive==false then
                record.desired="UNLOADED"
                resolved=previous~="UNLOADED"
            else
                resolved=LodThresholdCache.Resolve(record,position,Policy,forced,displacements)
            end
            -- Settle the nil-state boundary at zero hysteresis, without waiting for movement.
            if resolved and record.thresholdSample and record.thresholdSample.gap==0 and not record.thresholdSample.fixed then
                LodThresholdCache.Resolve(record,position,Policy,false)
            end
            if resolved and diagnostics.enabled then
                diagnostics:Add("distanceResolves")
                if record.desired~=previous then
                    diagnostics:Add("thresholdTransitions")
                    record.diagnosticDesiredAt=if record.desired~=record.actual then os.clock() else nil
                end
            end
            if record.desired~=previous or batch[record] or (record.prototypeDirty and record.desired~="UNLOADED") then
                batch[record]=previous or false -- false represents an initial nil Desired
            end
        end
    end)
    local collectCandidates=PerformanceProbe.Wrap("LOD.SpatialQuery",function(position,forced)
        return candidates:Collect(position,forced)
    end)
    local reconcileBatch=PerformanceProbe.Wrap("LOD.CandidateEvaluation",function(batch)
        for record,previous in pairs(batch) do
            if previous==true then previous=record.desired end -- readiness-only event
            reconcileRecord(record,previous or nil)
            updateMembership(record)
            if diagnostics.enabled then diagnostics:Add("readinessVisits") end
        end
    end)
    local updateQueue=PerformanceProbe.Wrap("LOD.QueueUpdate",function(reset)
        local stagingFolder=prototypeCache:Folder()
        local staging=not stagingFolder or stagingFolder:GetAttribute("StagingComplete")~=true
        loadPriority:Observe(localState:ColdRecords(),priorityPosition,Policy.SurfaceDistance,reset,
            loadInProgress,function(record)
                local entry=queue.entries[record]
                return staging or (entry and entry.variant~="UNLOADED")
            end)
        localState.priorityDirty=false
        if diagnostics.enabled then
            if loadPriority.frontier~=nil then diagnostics:Add("nearBandObservations") end
            diagnostics:Peak("priorityBand",loadPriority.frontier or 0)
        end
        local ordered=queue:Ordered(function(record,position)
            return loadPriority:Sample(record,position,Policy.SurfaceDistance)
        end)
        if houseAdapter then houseAdapter:YieldReadyOutside(ordered,loadPriority) end
        runtimeWork:Begin(ordered,function(entry) return loadPriority:Allows(entry.record) end,loadPriority.frontier or false)
    end)
    local checkMovement=PerformanceProbe.Wrap("LOD.MovementGate",function(root,position,now,warp)
        return gate:Check(root,position,now,warp)
    end)
    local characterLodEnabled = true
    local observeCharacters = PerformanceProbe.Wrap("LOD.Characters", RemoteCharacterLod.Observe)
    local heartbeatConnection = RunService.Heartbeat:Connect(PerformanceProbe.Wrap("LOD.Heartbeat", function(dt)
        if characterLodEnabled then
            local ok, reason = pcall(observeCharacters, dt)
            if not ok then
                characterLodEnabled = false
                RemoteCharacterLod.Reset()
                warn("[game1][Characters LOD] disabled after presentation error: " .. tostring(reason))
            end
        end
        PerformanceProbe.Frame(dt)
        if mnpc then
            local ok, reason = pcall(stepMnpc, mnpc, dt)
            if not ok then
                warn("[game1][MNPC LOD] disabled after presentation error: " .. tostring(reason))
                pcall(mnpc.Destroy, mnpc)
                mnpc = nil
                if active then active.mnpc = nil; active.mnpcError = tostring(reason) end
            end
        end
        local captureStart = diagnostics.enabled and os.clock() or nil
        if houseAdapter then followMoving() end
        local now=os.clock()
        local position,root=priorityAnchor()
        local warp=root and player.Character:GetAttribute(WorldWarp.Attribute)
        local observe,forced,skipped=checkMovement(root,position,now,warp)
        if skipped and diagnostics.enabled then diagnostics:Add("movementSkips") end
        if not root then
            worldEffects:Observe(nil)
            runtimeWork:Cancel()
            local cleaned=runtimeWork:Cleanup(runtimeWork.CleanupBudget)
            sampleWork(dt,{cleanup=cleaned},captureStart)
            return
        end
        local readinessDue=now>=nextReadiness
        if readinessDue then nextReadiness=now+READINESS_INTERVAL end
        if observe then priorityPosition=position end
        if preview then
            -- Preview inventory/marker changes are independent of movement.
            local refreshed=preview:Refresh()
            if refreshed then
                EffectDistances.Configure(preview.data)
                CharacterDistances.Configure(preview.data)
            end
            if observe or refreshed then preview:Resolve(priorityPosition) end
            if readinessDue or observe or refreshed then preview:Step(MAX_CHANGES_PER_TICK) end
            preview:FollowMoving()
            if refreshed and not observe then sampleDistanceVisuals(priorityPosition,preview,diagnostics,true) end
        end
        if observe or next(visualDirty) then sampleDistanceVisuals(priorityPosition,preview,diagnostics,observe) end
        if observe or readinessDue then observeEffects(position) end
        if not manifest then return end
        if settlementChanged then
            settlementChanged=false
            observe,forced=true,true
            priorityPosition=position
        end
        local pending=next(queue.entries)~=nil or next(localState.retry)~=nil or loadPriority.frontier~=nil
        local dirty=next(localState.dirty)~=nil
        if observe or dirty or (readinessDue and (pending or queue.dirty or localState.priorityDirty)) then
            queue:Begin(priorityPosition,forced)
            local batch=localState:Take(readinessDue)
            if observe then
                local localRecords,reused=collectCandidates(priorityPosition,forced)
                if diagnostics.enabled then
                    diagnostics:Add("observations")
                    if forced then diagnostics:Add("forcedObservations") end
                    diagnostics:Add(if reused then "spatialCacheHits" else "spatialQueries")
                    diagnostics:Add("candidateVisits",#localRecords)
                    diagnostics:Peak("localCandidates",#localRecords)
                end
                resolveDistances(localRecords,priorityPosition,forced,batch)
            end
            reconcileBatch(batch)
            updateQueue(forced)
        end
        if prototypeCache:FolderReady() ~= true and now - lastWarning > 15 then
            lastWarning = now
            warn("[game1][LOD] template staging incomplete; never publish this build before visual validation")
        end
        -- Always drain already-admitted jobs/retirements; an idle world does
        -- not perform a distance observation just to advance the work cursor.
        if runtimeWork:HasWork() then
            sampleWork(dt,stepWork(),captureStart)
        else
            sampleWork(dt,EMPTY_STATS,captureStart)
        end
    end))
    active = {mnpc = mnpc, heartbeatConnection = heartbeatConnection, visualAddedConnection = visualAddedConnection,
        visualRemovedConnection = visualRemovedConnection, extraAddedConnection = extraAddedConnection,
        extraRemovedConnection = extraRemovedConnection, prototypeCache = prototypeCache,
        prototypeChangedConnection = prototypeChangedConnection, houseAdapter = houseAdapter,
        folder = folder, records = records, compositeEffects = compositeEffects, preview = preview, runtimeWork = runtimeWork,
        diagnostics = diagnostics, queue = queue, candidates = candidates, manifest = manifest, paths=paths, settings=settings, worldEffects=worldEffects}
    if manifest then
        print(("[game1][LOD] client visual streamer active | %d placements | snapshot %s")
            :format(#records, tostring(manifest.snapshotRevision)))
    end
end


-- Read-only, on demand and independent of a compiled Location manifest.
function Streamer.MnpcStatus()
    if not active then return nil, "World streamer not started" end
    if not active.mnpc then return nil, active.mnpcError or "MNPC controller unavailable" end
    return active.mnpc:Describe()
end

-- Called by the gated local DEV tool; Runtime never starts a capture itself.
local function memoryMb()
    local ok, result = pcall(function() return Stats:GetTotalMemoryUsageMb() end)
    return if ok then result else nil
end

function Streamer.PerformanceState()
    local state = active
    if not state then return {started=false} end
    local result = {started=true, runtimeManifest=state.manifest ~= nil,
        placements=#state.records, actual={}, mnpc={}, mnpcServer={},
        staticWorldLod={intervalMs=state.settings.intervalSeconds*1000,movementStuds=state.settings.movementStuds}}
    if state.manifest then result.snapshot=tostring(state.manifest.snapshotRevision) end
    if state.houseAdapter then
        result.houseMovingActive=state.houseAdapter.bindings:ActiveCount()
        result.houseMovingResident=0
        for _,record in ipairs(state.houseAdapter.records) do
            if record.spec.moving and record.part then result.houseMovingResident+=1 end
        end
    end
    for _, record in ipairs(state.records) do
        local stage = record.actual or "UNTRACKED"
        result.actual[stage] = (result.actual[stage] or 0) + 1
    end
    if state.mnpc then
        for model, record in pairs(state.mnpc.records) do
            local stage = record.actual or "UNTRACKED"
            result.mnpc[stage] = (result.mnpc[stage] or 0) + 1
            local server = model:GetAttribute("Game1MnpcDemandStage") or "unregistered"
            result.mnpcServer[server] = (result.mnpcServer[server] or 0) + 1
        end
    end
    return result
end

function Streamer.StartDiagnostics()
    if not active or not active.manifest then return false, "Runtime manifest required" end
    active.diagnostics:Start(active.prototypeCache:Stats())
    active.memoryStart = memoryMb()
    return true
end

function Streamer.FinishDiagnostics()
    local state = active
    if not state or not state.diagnostics.enabled then return nil end
    local work = state.runtimeWork
    local visible, queued = 0, 0
    for _, record in ipairs(state.records) do
        if record.part and record.part:IsDescendantOf(Workspace) then visible += 1 end
    end
    for _ in pairs(state.queue.entries) do queued += 1 end
    return state.diagnostics:Finish(state.prototypeCache:Stats(), {
        placements=#state.records, visible=visible, queued=queued,
        memoryStartMb=state.memoryStart, memoryEndMb=memoryMb(),
        snapshot=tostring(state.manifest.snapshotRevision),
        localCandidates=#(state.candidates.localRecords or {}),
        movingActive=state.houseAdapter and state.houseAdapter.bindings:ActiveCount() or 0,
        intervalMs=state.settings.intervalSeconds*1000, movementStuds=state.settings.movementStuds,
        pendingAsync=state.houseAdapter and state.houseAdapter.requests.count or 0,
        stagingInstances=work.active and #work.active.job.owned or 0,
        retiredBundles=#work.retired,
    })
end

function Streamer.Stop()
    if not started then return end
    started = false
    local state = active
    active = nil
    if not state then return end
    for _, connection in ipairs({state.heartbeatConnection, state.visualAddedConnection, state.visualRemovedConnection,
        state.extraAddedConnection, state.extraRemovedConnection, state.prototypeChangedConnection}) do
        if connection then pcall(function() connection:Disconnect() end) end
    end
    RemoteCharacterLod.Reset()
    if state.mnpc then state.mnpc:Destroy() end
    if state.runtimeWork then state.runtimeWork:Destroy() end
    if state.paths then state.paths:Destroy() end
    if state.houseAdapter then state.houseAdapter:Destroy() end
    if state.prototypeCache then state.prototypeCache:Destroy() end
    if state.preview and state.preview.Destroy then state.preview:Destroy() end
    for _, record in ipairs(state.records or {}) do
        if record.bundleConnection then record.bundleConnection:Disconnect(); record.bundleConnection=nil end
        if record.part then record.part:Destroy(); record.part = nil end
        record.actual = "UNLOADED"
        record.actualPrototype = nil
        record.actualPrototypeGeneration = nil
    end
    if state.compositeEffects then state.compositeEffects:Destroy() end
    if state.worldEffects then state.worldEffects:Destroy() end
    for part in pairs(visuals) do removeVisual(part) end
    if state.folder then state.folder:Destroy() end
end

return table.freeze(Streamer)
