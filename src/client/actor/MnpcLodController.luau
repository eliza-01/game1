-- Per-client presentation for both dynamic actor kinds. Reuses the world's
-- Heartbeat; no per-actor frame loops. Server combat and navigation untouched.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local Registry = require(World:WaitForChild("MnpcLodRegistry"))
local Identity = require(Shared:WaitForChild("world"):WaitForChild("MnpcVisualIdentity"))
local Policy = require(World:WaitForChild("MnpcLodPolicy"))
local SpatialRoot = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local AttackConfig = require(Shared:WaitForChild("combat"):WaitForChild("AttackConfig"))
local Mask = require(script.Parent:WaitForChild("ActorPresentationMask"))
local Spatial = require(script.Parent:WaitForChild("MnpcClientSpatialIndex"))
local Cache = require(script.Parent:WaitForChild("MnpcLodPrototypeCache"))
local DebugIdentity = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("AppearanceDebugIdentity"))
local WorldAnimations = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("animation"):WaitForChild("WorldAnimationPreloader"))
local Controller = {}
Controller.__index = Controller
local INTERVAL = 0.25
local TRANSITIONS = 4 -- one static part per operation; independent capped lane
local FOLDERS = {Monsters = "Monster", NPCs = "NPC"}
local maxHide = Registry.defaults.hide + Registry.defaults.hysteresis
for _, entry in pairs(Registry.actors) do
    if Policy.Valid(entry.profile) then maxHide = math.max(maxHide, entry.profile.hide + entry.profile.hysteresis) end
end
local OBSERVE_ATTRIBUTES = {Game1MnpcVisualKind=true, Game1MnpcVisualSlug=true, Game1MnpcKind=true,
    MonsterSlug=true, NpcSlug=true, LifeState=true, Game1MnpcFullModelId=true, Game1MnpcRigReady=true,
    Game1MnpcDemandStage=true, MonsterSpawning=true, MonsterTargetUserId=true, NpcTargetUserId=true,
    Game1GameplayTestOwner=true}
local function destroyPart(record)
    if record.part then record.part:Destroy(); record.part = nil end
    record.asset = nil
    record.tintHolder = nil
    record.meshAppearanceApplied = nil
    record.boundRoot = nil
    record.boundCollider = nil
end
local function setStage(record, stage)
    if record.actual ~= stage then
        record.actual = stage
        record.model:SetAttribute("Game1MnpcLocalLod", stage)
    end
end
local function unmask(record)
    if record.mask then record.mask:Destroy(); record.mask = nil end
end
local function hide(record)
    if not record.mask then record.mask = Mask.new(record.model) end
end
-- M791: only an identical published color atlas can reuse the FULL bake.
-- Shared Content is replicated by the server; no pixel processing on clients.
local function applyTint(record)
    local part, asset = record.part, record.asset
    if not part or not asset or not part:IsA("MeshPart") then return end
    if record.kind=="Monster" and record.model:GetAttribute("MonsterTintState")=="MESH" then
        local material=record.model:GetAttribute("MonsterMeshLodMaterial")
        local hex=record.model:GetAttribute("MonsterMeshLodColor")
        local source=record.model:GetAttribute("MonsterMeshLodSource")
        local atlas=record.model:GetAttribute("MonsterMeshLodAtlas")
        if not record.meshAppearanceApplied and type(material)=="string" and type(hex)=="string"
            and (source=="" or tostring(asset.imageId)==source) and type(atlas)=="string" then
            record.meshAppearanceApplied=true
            local oldMaterial,oldColor,oldTexture=part.Material,part.Color,part.TextureID
            local ok,err=pcall(function()
                part.Material=assert(Enum.Material[material])
                part.Color=Color3.fromHex(hex)
                part.TextureID=atlas=="" and "" or "rbxassetid://"..atlas
            end)
            if not ok then
                pcall(function()part.Material=oldMaterial;part.Color=oldColor;part.TextureID=oldTexture end)
                warn("[monster-rarity-mesh] LOD source fallback: "..tostring(err))
            end
        end
        return
    end
    local holder
    if record.kind=="Monster" and record.model:GetAttribute("MonsterTintState")=="READY" then
        local root = ReplicatedStorage:FindFirstChild("Game1MonsterTintContent")
        local profile = record.model:GetAttribute("MonsterTintProfile")
        local group = root and type(profile)=="string" and root:FindFirstChild(profile)
        local name = group and group:GetAttribute("A"..tostring(asset.imageId))
        local candidate = root and type(name)=="string" and root:FindFirstChild(name)
        if candidate and candidate:IsA("MeshPart") and (candidate.TextureContent.SourceType==Enum.ContentSourceType.Opaque or candidate.TextureContent.SourceType==Enum.ContentSourceType.Uri) then
            holder=candidate
        end
    end
    if holder==record.tintHolder then return end
    local ok,err=pcall(function()
        if holder then
            part.TextureContent=holder.TextureContent
            assert(part.TextureContent.SourceType==holder.TextureContent.SourceType,"Tint LOD assignment rejected")
        else part.TextureID="rbxassetid://"..asset.imageId end
    end)
    record.tintHolder=holder -- no repeated failed writes in the observation loop
    if not ok then
        pcall(function() part.TextureID="rbxassetid://"..asset.imageId end)
        warn("[M791][monster-tint] LOD1 source fallback: "..tostring(err))
    end
end
local function createPart(folder, record, root, collider, prototype, asset)
    local part = prototype and prototype:Clone() or Instance.new("Part")
    part.Name = prototype and "MNPC_LOD1" or "MNPC_LOD1_RED_DUMMY"
    if prototype then
        part.CFrame = root.CFrame * CFrame.new(table.unpack(asset.rootCFrame))
    else
        part.Color = Color3.fromRGB(220, 35, 35)
        part.Material = Enum.Material.SmoothPlastic
        part.Size = collider and collider.Size or Vector3.new(2, 4, 2)
        part.CFrame = collider and collider.CFrame or root.CFrame * CFrame.new(0, -0.8, 0)
    end
    part.Anchored = false
    part.CanCollide = false
    part.CanTouch = false
    part.CanQuery = false
    part.Massless = true
    part.CastShadow = false
    part.RootPriority = -127
    local weld = Instance.new("WeldConstraint")
    weld.Part0 = root
    weld.Part1 = part
    weld.Parent = part
    local group,key,label=DebugIdentity.Resolve(record.model,Workspace)
    DebugIdentity.Mark(part,group,key,label)
    part.Parent = folder
    -- Commit before retiring previous representation. No yield.
    destroyPart(record)
    record.part, record.boundRoot, record.boundCollider, record.asset = part, root, collider, prototype and asset or nil
    applyTint(record)
end
local function rootOf(model, name)
    local root = model:FindFirstChild(name)
    return root and root:IsA("BasePart") and root or nil
end
local function fullReady(model)
    local rig = model:FindFirstChild("ImportedRig")
    local stage = model:GetAttribute("Game1MnpcDemandStage")
    return (stage == nil or stage == "full") and model:GetAttribute("Game1MnpcRigReady") == true and rig and rig:IsA("Model")
        and rig:FindFirstChildWhichIsA("MeshPart", true) ~= nil
end
local function pinReason(record, player, distance, profile, collider)
    local model = record.model
    local extent = collider and collider.Size.Magnitude * 0.5 or 0
    local reach = Policy.AttackReach(player.Character:GetAttribute("AttackRadius"), extent, AttackConfig.Range, AttackConfig.MaxAimDistance)
    if distance <= reach then return "attack reach" end
    if record.actual == "FULL" and distance < profile.hide and model:GetAttribute("LifeState") ~= "Alive" then return "death presentation" end
    -- 0 is the explicit no-target sentinel, not a player identity.
    if player.UserId ~= 0 and (model:GetAttribute("MonsterTargetUserId") == player.UserId
        or model:GetAttribute("NpcTargetUserId") == player.UserId) then return "active target" end
    if model:GetAttribute("Game1GameplayTestOwner") ~= nil then return "gameplay test" end
    return nil
end
function Controller:_remove(model)
    local record = self.records[model]
    if not record then return end
    self.records[model], self.observe[model] = nil, nil
    for _, connection in ipairs(record.connections) do connection:Disconnect() end
    destroyPart(record)
    unmask(record)
    model:SetAttribute("Game1MnpcLocalLod", nil)
end
function Controller:_add(model, kind)
    if not model:IsA("Model") or self.records[model] then return end
    local record = {model = model, kind = kind, connections = {}}
    self.records[model], self.observe[model] = record, true
    local function dirty()
        if self.records[model] == record then self.observe[model] = true end
    end
    local function topology(child)
        if child.Name == "HumanoidRootPart" or child.Name == "RootCollider" or child.Name == "ImportedRig" then dirty() end
    end
    record.connections = {
        model.AttributeChanged:Connect(function(attribute) if OBSERVE_ATTRIBUTES[attribute] then dirty() end end),
        model.ChildAdded:Connect(topology), model.ChildRemoved:Connect(topology),
    }
end
function Controller:_watch(folder, kind)
    if self.folders[kind] then self:_unwatch(kind) end
    self.folders[kind] = {folder = folder, connections = {
        folder.ChildAdded:Connect(function(model) self:_add(model, kind) end),
        folder.ChildRemoved:Connect(function(model) self:_remove(model) end),
    }}
    for _, model in ipairs(folder:GetChildren()) do self:_add(model, kind) end
end
function Controller:_unwatch(kind)
    local watched = self.folders[kind]
    if not watched then return end
    self.folders[kind] = nil
    for _, connection in ipairs(watched.connections) do connection:Disconnect() end
    for model, record in pairs(self.records) do
        if record.kind == kind then self:_remove(model) end
    end
end
function Controller.new()
    local self = setmetatable({records = {}, observe = {}, folders = {}, elapsed = INTERVAL, pending = {}, cursor = 1,
        cache = Cache.new()}, Controller)
    self.folder = Instance.new("Folder")
    self.folder.Name = "Game1MnpcClientVisuals"
    self.folder.Parent = Workspace
    local function added(node)
        if FOLDERS[node.Name] and node:IsA("Folder") then self:_watch(node, FOLDERS[node.Name]) end
    end
    self.added = Workspace.ChildAdded:Connect(added)
    self.removed = Workspace.ChildRemoved:Connect(function(node)
        local kind = FOLDERS[node.Name]
        if kind and self.folders[kind] and self.folders[kind].folder == node then self:_unwatch(kind) end
    end)
    for name in pairs(FOLDERS) do
        local folder = Workspace:FindFirstChild(name)
        if folder then added(folder) end
    end
    return self
end
function Controller:_observe(player, root)
    self.pending = {}
    self.cursor = 1
    local wantedKeys = {}
    local warmDistances = {}
    local reach = Policy.AttackReach(player.Character:GetAttribute("AttackRadius"), 0, AttackConfig.Range, AttackConfig.MaxAimDistance)
    local candidates = Spatial.Query(root.Position, math.max(maxHide, reach))
    for model in pairs(self.observe) do candidates[model] = true end
    for model in pairs(candidates) do
        local record = self.records[model]
        if record then
            local actorRoot = rootOf(model, "HumanoidRootPart")
            local collider = rootOf(model, "RootCollider")
            local key = Policy.Key(Identity.Kind(model), Identity.Slug(model))
            local entry = key and Registry.actors[key]
            local profile = entry and entry.profile or Registry.defaults
            local ready = actorRoot and key and model:GetAttribute("Game1MnpcKind") == record.kind
                and model:GetAttribute("LifeState") ~= nil and Policy.Valid(profile)
            if not ready then
                record.distance = actorRoot and (actorRoot.Position - root.Position).Magnitude or nil
                record.reason = not actorRoot and "missing root" or not key and "missing slug"
                    or model:GetAttribute("Game1MnpcKind") ~= record.kind and "kind mismatch"
                    or model:GetAttribute("LifeState") == nil and "missing life state" or "invalid profile"
                record.profile = profile
                record.target = nil
                destroyPart(record); unmask(record); setStage(record, nil)
                record.desired = nil
                self.observe[model] = true
            else
                local distance = (actorRoot.Position - root.Position).Magnitude
                local pin = pinReason(record, player, distance, profile, collider)
                local desired = Policy.Resolve(distance, record.desired, profile, pin ~= nil)
                record.reason = not profile.enabled and "profile disabled" or pin or "distance"
                record.profile = profile
                record.desired, record.distance = desired, distance
                record.root, record.collider, record.key = actorRoot, collider, key
                -- Keep a visible placeholder if server is still building FULL.
                -- Explicit opt-out/test actors remain on their original FULL path.
                local actual = desired
                if desired == "FULL" and profile.enabled and model:GetAttribute("Game1GameplayTestOwner") == nil
                    and model:GetAttribute("LifeState") == "Alive" and model:GetAttribute("MonsterSpawning") ~= true
                    and not fullReady(model) then actual = "LOD1"; record.reason = "waiting for FULL" end
                -- Demand can precede rig readiness; no warm for LOD-only actors.
                if desired == "FULL" and (profile.enabled or distance <= profile.full + profile.hysteresis or pin) then
                    warmDistances[key] = math.min(warmDistances[key] or math.huge, distance)
                end
                record.target = actual
                self.observe[model] = (actual ~= "UNLOADED" or record.actual ~= "UNLOADED") and true or nil
                record.lifeState = model:GetAttribute("LifeState")
                local asset = entry and entry.asset
                if asset and tostring(model:GetAttribute("Game1MnpcFullModelId") or "") ~= asset.fullModelId then asset = nil end
                record.wantedAsset = asset
                if actual == "LOD1" and asset then
                    wantedKeys[key] = true
                    if record.asset==asset then applyTint(record) end
                end
                if actual ~= record.actual or (actual == "LOD1" and (record.boundRoot ~= actorRoot
                    or record.boundCollider ~= collider or not record.part or (asset and record.asset ~= asset) or (not asset and record.asset))) then
                    self.pending[#self.pending + 1] = record
                end
            end
        end
    end
    WorldAnimations.Update(warmDistances)
    self.cache:YieldOutside(wantedKeys)
    table.sort(self.pending, function(a, b) return a.distance < b.distance end)
end
function Controller:Step(dt)
    local player = Players.LocalPlayer
    local root = player and SpatialRoot.Get(player)
    if not root then
        if self.playerRoot then WorldAnimations.Update({}) end
        self.playerRoot = nil
        self.waitingForPlayerRoot = true
        self.elapsed = self.elapsed + dt
        if self.elapsed >= INTERVAL then self.elapsed = 0; self.cache:YieldOutside({}) end
        return
    end
    self.waitingForPlayerRoot = false
    self.elapsed = self.elapsed + dt
    if self.elapsed >= INTERVAL or root ~= self.playerRoot
        or not self.lastPosition or (root.Position - self.lastPosition).Magnitude >= 64 then
        self.elapsed, self.playerRoot, self.lastPosition = 0, root, root.Position
        self:_observe(player, root)
    end
    local count, checked = 0, 0
    while self.cursor <= #self.pending and count < TRANSITIONS and checked < 16 do
        local record = self.pending[self.cursor]
        self.cursor = self.cursor + 1
        checked = checked + 1
        if self.records[record.model] == record and record.root.Parent then
            if record.model:GetAttribute("LifeState") ~= record.lifeState then
                self.elapsed = INTERVAL
            else
                local target = record.target
                if target == "FULL" then
                    unmask(record); destroyPart(record); setStage(record, "FULL")
                elseif target == "UNLOADED" then
                    hide(record); destroyPart(record); setStage(record, "UNLOADED")
                else
                    local prototype = self.cache:Get(record.key, record.wantedAsset)
                    if not record.part or record.boundRoot ~= record.root or record.boundCollider ~= record.collider
                        or (prototype and record.asset ~= record.wantedAsset) or (record.asset and not record.wantedAsset) then
                        createPart(self.folder, record, record.root, record.collider, prototype, record.wantedAsset)
                    end
                    hide(record); setStage(record, "LOD1")
                end
                count = count + 1
            end
        end
    end
end
-- On-demand local DEV snapshot; no additional scan or loop during play.
function Controller:Describe()
    local rows = {}
    local counts = {FULL = 0, LOD1 = 0, UNLOADED = 0, UNTRACKED = 0}
    local serverCounts = {full = 0, shell = 0, loading = 0, preparing = 0, fault = 0, unregistered = 0}
    for model, record in pairs(self.records) do
        local stage = record.actual or "UNTRACKED"
        counts[stage] = (counts[stage] or 0) + 1
        local server = model:GetAttribute("Game1MnpcDemandStage") or "unregistered"
        serverCounts[server] = (serverCounts[server] or 0) + 1
        local meshes, bones, animators = 0, 0, 0
        for _, node in ipairs(model:GetDescendants()) do
            if node:IsA("MeshPart") then meshes = meshes + 1 end
            if node:IsA("Bone") then bones = bones + 1 end
            if node:IsA("Animator") then animators = animators + 1 end
        end
        local actorRoot = rootOf(model, "HumanoidRootPart")
        local distance = self.playerRoot and actorRoot and (actorRoot.Position - self.playerRoot.Position).Magnitude or record.distance
        local row = {name = model.Name, kind = record.kind, distance = distance,
            meshes = meshes, bones = bones, animators = animators,
            audit = model:GetAttribute("Game1MnpcResourceAudit"),
            hitboxes = tonumber(model:GetAttribute("CombatHitboxCount")) or 0,
            hp = model:GetAttribute("HP"), damageable = model:GetAttribute("Damageable"),
            actual = stage, desired = record.desired or "-", reason = self.waitingForPlayerRoot and "waiting for player root" or record.reason or "not observed",
            server = server, profile = record.profile}
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b) return (a.distance or math.huge) < (b.distance or math.huge) end)
    local player = Players.LocalPlayer
    local character = player and player.Character
    return {counts = counts, serverCounts = serverCounts, rows = rows, playerRoot = self.playerRoot and self.playerRoot.Name, waitingForPlayerRoot = self.waitingForPlayerRoot == true, reach = character and (tonumber(character:GetAttribute("AttackRadius")) or AttackConfig.Range)}
end
function Controller:Destroy()
    if self.destroyed then return end
    self.destroyed = true
    self.added:Disconnect(); self.removed:Disconnect()
    for kind in pairs(self.folders) do self:_unwatch(kind) end
    WorldAnimations.Update({})
    self.cache:Destroy(); self.folder:Destroy()
end
return Controller
