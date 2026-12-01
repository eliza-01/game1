-- Cosmetic levitating Bone orbs. Fire Tuner authors a tagged Attachment directly
-- under ANY Bone; no bone name, server physics, damage, or heartbeat per orb.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local DebugAppearance = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("AppearanceDebugOverrides"))
local Distances = require(script.Parent:WaitForChild("WorldEffectDistances"))
local AnchorIndex = require(script.Parent:WaitForChild("WorldEffectAnchorIndex"))
local index = AnchorIndex.new(function(item)
    if item.Parent and item.Parent:IsA("Bone") then return item.WorldPosition end
    return nil
end)
local markers = {}
local Controller = {}
local TAG = "Game1LightOrb"
local MAX_ACTIVE = 32
local TICK = 1 / 30
local RESCAN = 1.25
local active = {}
local started = false
local folder

local function rootPosition(): Vector3?
    local player = Players.LocalPlayer
    local character = player and player.Character
    if not character then return nil end
    local root = character:FindFirstChild("RootCollider")
        or character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("NavigationRoot")
    return if root and root:IsA("BasePart") then root.Position else nil
end

local function orbPart(): BasePart
    if not folder or not folder.Parent then
        folder = Instance.new("Folder")
        folder.Name = "Game1LocalBoneOrbs"
        folder.Parent = Workspace
    end
    local part = Instance.new("Part")
    part.Name = "BoneOrb"
    part.Shape = Enum.PartType.Ball
    part.Material = Enum.Material.Neon
    part.Anchored = true
    part.CanCollide = false
    part.CanTouch = false
    part.CanQuery = false
    part.CastShadow = false
    part.Parent = folder
    return part
end

local function remove(attachment: Attachment)
    local state = active[attachment]
    if state then
        active[attachment] = nil
        if state.changed then state.changed:Disconnect() end
        if state.part then state.part:Destroy() end
    end
end

-- Cache authored parameters at activation and on actual attribute edits.
-- The movement loop never writes immutable appearance or looks up the light.
local function configure(attachment, state)
    state.frequency = math.clamp(tonumber(attachment:GetAttribute("BobFrequency")) or 0.35, 0, 3) * math.pi * 2
    state.lift = math.clamp(tonumber(attachment:GetAttribute("Lift")) or 0.4, -3, 6)
    state.amplitude = math.clamp(tonumber(attachment:GetAttribute("BobAmplitude")) or 0.12, 0, 2)
    state.drift = math.clamp(tonumber(attachment:GetAttribute("Drift")) or 0.08, 0, 2)
    state.roamRadius = math.clamp(tonumber(attachment:GetAttribute("RoamRadius")) or 0, 0, 10)
    state.roamSpeed = math.clamp(tonumber(attachment:GetAttribute("RoamSpeed")) or 0.5, 0.05, 3) * 0.4
    local part, light = state.part, state.light
    if light and light.Parent ~= part then
        light:Destroy(); state.light = nil; light = nil
    end
    local radius = math.clamp(tonumber(attachment:GetAttribute("Radius")) or 0.22, 0.06, 1.5)
    local size = Vector3.new(radius * 2, radius * 2, radius * 2)
    if part.Size ~= size then part.Size = size end
    local authored = attachment:GetAttribute("Color")
    local color = if typeof(authored) == "Color3" then authored else Color3.fromRGB(255, 224, 145)
    if DebugAppearance.Get(part,"Color") ~= color then DebugAppearance.Set(part,"Color",color) end
    -- Old placements without LightEnabled are intentionally visual-only.
    -- An opt-out destroys the actual light, not just its illumination.
    if attachment:GetAttribute("LightEnabled") ~= true then
        if light then light:Destroy(); state.light = nil end
        return
    end
    if not light then
        light = Instance.new("PointLight")
        light.Name = "OrbLight"
        state.light = light
    end
    color = DebugAppearance.Get(part,"Color")
    if light.Color ~= color then light.Color = color end
    local brightness = math.clamp(tonumber(attachment:GetAttribute("Brightness")) or 1.65, 0, 8)
    local range = math.clamp(tonumber(attachment:GetAttribute("Range")) or 33.5, 0, 60)
    local shadows = attachment:GetAttribute("Shadows") == true
    if light.Brightness ~= brightness then light.Brightness = brightness end
    if light.Range ~= range then light.Range = range end
    if light.Shadows ~= shadows then light.Shadows = shadows end
    if light.Parent ~= part then light.Parent = part end
end

local function add(attachment, phase)
    local part = orbPart()
    local state = {part = part, phase = phase, wanderSeed = math.random(1, 100000)}
    active[attachment] = state
    configure(attachment, state)
    state.changed = attachment.AttributeChanged:Connect(function()
        if active[attachment] ~= state then return end
        if attachment:GetAttribute("Enabled") ~= true then remove(attachment)
        else configure(attachment, state) end
    end)
end

local function forgetMarker(item)
    local connection = markers[item]
    if not connection then return end
    markers[item] = nil
    connection:Disconnect()
    index:Remove(item)
    remove(item)
end

local function trackMarker(item)
    if item.ClassName ~= "Attachment" or markers[item] then return end
    local function refresh()
        if item:GetAttribute("Enabled") == true then index:Track(item)
        else index:Remove(item); remove(item) end
    end
    markers[item] = item:GetAttributeChangedSignal("Enabled"):Connect(refresh)
    refresh()
end

local function rescan()
    local origin = rootPosition()
    if not origin then
        for attachment in pairs(active) do remove(attachment) end
        return
    end
    local candidates = {}
    local nearby = index:Query(origin, Distances.SearchRadius("firefly"))
    for item in pairs(active) do nearby[item] = true end
    for item in pairs(nearby) do
        if item.ClassName == "Attachment" and item.Parent and item.Parent:IsA("Bone")
            and item:IsDescendantOf(Workspace) and item:GetAttribute("Enabled") == true then
            local distance = (item.WorldPosition - origin).Magnitude
            if Distances.InRange("firefly", distance, active[item] ~= nil) then
                table.insert(candidates, {attachment = item, distance = distance})
            end
        end
    end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)
    local keep, bones = {}, {}
    local count = 0
    for _, candidate in ipairs(candidates) do
        local attachment = candidate.attachment
        local bone = attachment.Parent
        if not bones[bone] then
            bones[bone] = true
            count = count + 1
            keep[attachment] = true
            local state = active[attachment]
            if state and (not folder.Parent or state.part.Parent ~= folder) then remove(attachment) end
            if not active[attachment] then add(attachment, count * 1.17) end
            if count >= MAX_ACTIVE then break end
        end
    end
    for attachment in pairs(active) do
        if not keep[attachment] then remove(attachment) end
    end
end

local function animate()
    local now = os.clock()
    for attachment, state in pairs(active) do
        if not folder.Parent or state.part.Parent ~= folder or not attachment.Parent or attachment.Parent.ClassName ~= "Bone"
            or not attachment:IsDescendantOf(Workspace) then
            remove(attachment)
        else
            local bone = attachment.Parent :: Bone
            local frame = bone.TransformedWorldCFrame * attachment.CFrame
            local t = now * state.frequency + state.phase
            local pos = frame.Position + Vector3.yAxis * (state.lift + math.sin(t) * state.amplitude)
                + frame.RightVector * math.sin(t * 0.73) * state.drift
            if state.roamRadius > 0 then
                local sampleTime = now * state.roamSpeed
                local seed = state.wanderSeed
                local wander = Vector3.new(
                    math.noise(seed, sampleTime, 0),
                    math.noise(seed, sampleTime, 17),
                    math.noise(seed, sampleTime, 37)
                )
                pos += wander * state.roamRadius
            end
            state.part.Position = pos
        end
    end
end

function Controller.Start()
    if started then return end
    started = true
    CollectionService:GetInstanceAddedSignal(TAG):Connect(trackMarker)
    CollectionService:GetInstanceRemovedSignal(TAG):Connect(forgetMarker)
    for _, item in ipairs(CollectionService:GetTagged(TAG)) do trackMarker(item) end
    local scanOrbs = PerformanceProbe.Wrap("World.BoneOrbScan", rescan)
    local animateOrbs = PerformanceProbe.Wrap("World.BoneOrbAnimate", animate)
    local acc, scan = 0, RESCAN
    RunService.Heartbeat:Connect(PerformanceProbe.Wrap("World.BoneOrb", function(dt)
        acc += dt
        scan += dt
        if scan >= RESCAN then scan = 0; scanOrbs() end
        if acc >= TICK then
            acc %= TICK
            if next(active) then animateOrbs() end
        end
    end))
end

return table.freeze(Controller)
