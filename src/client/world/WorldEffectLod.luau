-- One Enabled owner for map lights and flames. Combine authored/gameplay state,
-- distance and the existing composite geometry gate. No extra scheduler.
local Distances = require(script.Parent:WaitForChild("WorldEffectDistances"))
local Effects = {}
Effects.__index = Effects
local GAMEPLAY = "Game1GameplayFireEnabled"

local function kind(obj)
    if obj:IsA("Light") then return "light" end
    if obj:IsA("Fire") or (obj:IsA("ParticleEmitter") and obj:GetAttribute("Game1BlockFire") == true) then return "fire" end
    return nil
end
local function positionOf(obj, origin)
    local parent = obj.Parent
    if not parent then return nil end
    if parent:IsA("Bone") then return parent.TransformedWorldCFrame.Position end
    if parent:IsA("Attachment") then
        local bone = parent:FindFirstAncestorWhichIsA("Bone")
        if bone and parent.Parent == bone then return (bone.TransformedWorldCFrame * parent.CFrame).Position end
        return parent.WorldPosition
    end
    if parent:IsA("BasePart") then
        -- A long SurfaceLight strip can illuminate a nearby player even when
        -- its center is far away. Measure to its emitting rectangle, not center.
        if obj:IsA("SurfaceLight") then
            local frame = parent.CFrame
            local half = parent.Size * 0.5
            local localOrigin = frame:PointToObjectSpace(origin)
            local normal = Vector3.FromNormalId(obj.Face)
            local x = normal.X ~= 0 and normal.X * half.X or math.clamp(localOrigin.X,-half.X,half.X)
            local y = normal.Y ~= 0 and normal.Y * half.Y or math.clamp(localOrigin.Y,-half.Y,half.Y)
            local z = normal.Z ~= 0 and normal.Z * half.Z or math.clamp(localOrigin.Z,-half.Z,half.Z)
            return frame:PointToWorldSpace(Vector3.new(x,y,z))
        end
        return parent.Position
    end
    return nil
end
function Effects:Owns(obj)
    -- Hit flash is a short-lived combat pool with its own range and timer,
    -- not a map light. Do not mask its transient Enabled lifecycle.
    if kind(obj) == nil or obj:FindFirstAncestor("_Game1LocalHitEffects") then return false end
    local parent = obj.Parent
    while parent do
        -- Actor VFX already belong to MNPC/character presentation.
        if parent:IsA("Model") and (parent:GetAttribute("Game1MnpcKind") ~= nil
            or parent:GetAttribute("CharacterOwnerUserId") ~= nil) then return false end
        parent = parent.Parent
    end
    return true
end
local function write(obj, entry, value)
    entry.expected = value
    if obj.Enabled ~= value then
        obj.Enabled = value
        if not value and obj:IsA("ParticleEmitter") then obj:Clear() end
    end
end
local function reconcile(obj, entry)
    local desired = obj:GetAttribute(GAMEPLAY)
    if type(desired) ~= "boolean" then desired = entry.authored end
    if entry.near == false then desired = false end
    for _, allowed in pairs(entry.geometry) do if not allowed then desired = false; break end end
    write(obj, entry, desired)
end
function Effects:_distance(obj, entry)
    local pos = self.origin and positionOf(obj, self.origin)
    if pos then
        entry.near = Distances.InRange(entry.kind, (pos-self.origin).Magnitude, entry.near,
            obj:GetAttribute("Game1ExtraRangeHide"))
    end
    reconcile(obj,entry)
end
function Effects:_track(obj)
    local entry = self.entries[obj]
    if entry then return entry end
    if not obj:IsDescendantOf(self.workspace) or not self:Owns(obj) then return nil end
    entry = {kind=kind(obj), authored=obj.Enabled, expected=obj.Enabled, geometry={}}
    self.entries[obj] = entry
    entry.enabled = obj:GetPropertyChangedSignal("Enabled"):Connect(function()
        if self.entries[obj] ~= entry or obj.Enabled == entry.expected then return end
        entry.authored = obj.Enabled
        reconcile(obj,entry)
    end)
    entry.gameplay = obj:GetAttributeChangedSignal(GAMEPLAY):Connect(function()
        if self.entries[obj] == entry then reconcile(obj,entry) end
    end)
    self:_distance(obj,entry)
    return entry
end
function Effects:_remove(obj)
    local entry = self.entries[obj]
    if not entry then return end
    self.entries[obj] = nil
    entry.enabled:Disconnect(); entry.gameplay:Disconnect()
    entry.near = nil; entry.geometry = {}
    reconcile(obj,entry)
end
function Effects:SetGeometry(obj, owner, allowed)
    local entry = self:_track(obj)
    if not entry then return end
    entry.geometry[owner] = allowed
    reconcile(obj,entry)
end
function Effects:ReleaseGeometry(obj, owner)
    local entry = self.entries[obj]
    if not entry then return end
    entry.geometry[owner] = nil
    reconcile(obj,entry)
end
function Effects.new(workspace)
    local self = setmetatable({entries={}, origin=nil, workspace=workspace}, Effects)
    self.added = workspace.DescendantAdded:Connect(function(obj) self:_track(obj) end)
    self.removing = workspace.DescendantRemoving:Connect(function(obj) self:_remove(obj) end)
    -- One initial inventory, then streamed-in/out effects only.
    for _, obj in ipairs(workspace:GetDescendants()) do self:_track(obj) end
    return self
end
function Effects:Observe(origin)
    self.origin = origin
    if not origin then return end
    -- Registered effect instances only, at existing readiness/observation cadence.
    -- Moving lights and late arrivals do not depend on player movement.
    for obj, entry in pairs(self.entries) do self:_distance(obj,entry) end
end
function Effects:Destroy()
    self.added:Disconnect(); self.removing:Disconnect()
    for obj in pairs(self.entries) do self:_remove(obj) end
end
return Effects
