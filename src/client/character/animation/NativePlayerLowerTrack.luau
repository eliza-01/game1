-- M696: use the real Animator, not an attack-source clone. Registry contains
-- cloud-verified common lower tracks and the exact per-consumer bridge curves.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("animation")
local Registry = require(Shared:WaitForChild("NativePlayerLowerRegistry"))
local BridgePose = require(Shared:WaitForChild("PlayerBridgePose"))
local Native = {}
Native.__index = Native
local slots = {"combat_idle", "run", "walk"}
local curves = {}
local announced = {}

local function assetId(track)
    return track and track.Animation and tostring(track.Animation.AnimationId):match("^rbxassetid://(%d+)$")
end

local function identity(model)
    return tostring(model:GetAttribute("AnimationProfileId") or model:GetAttribute("CharacterArchetype") or "")
end

local function layer(model, slot)
    local row = Registry.layers[identity(model) .. "|" .. slot]
    if row and row.skeletonSignature == model:GetAttribute("CharacterSkeletonSignature") then return row end
    return nil
end

function Native.Plan(model, descriptor)
    if Workspace:GetAttribute("Game1NativePlayerLowerDisabled") == true or not descriptor then return nil end
    local attackId = tostring(descriptor.animationId or ""):match("^rbxassetid://(%d+)$")
    if not attackId then return nil end
    local prefix = tostring(descriptor.clipId) .. "|" .. attackId .. "|"
    local plan = {attackId = attackId, slots = {}, identity = identity(model)}
    for _, slot in ipairs(slots) do
        local row = layer(model, slot)
        if not row then return nil end
        local selected
        for key, consumer in pairs(row.consumers) do
            if string.sub(key, 1, #prefix) == prefix then
                if selected then return nil end -- never guess between consumers
                if not Registry.curves[consumer.attackCurve] or not Registry.curves[consumer.baseCurve] then return nil end
                selected = consumer
            end
        end
        if not selected then return nil end
        plan.slots[slot] = {row = row, consumer = selected}
    end
    return plan
end

local function lowerDescriptor(row, slot)
    return {clipId = "native_lower__" .. row.assetId, animationId = "rbxassetid://" .. row.assetId,
        looped = true, priority = "Action3", slot = slot}
end

function Native.PrewarmDescriptors(model)
    local out = {}
    if Workspace:GetAttribute("Game1NativePlayerLowerDisabled") == true then return out end
    for _, slot in ipairs(slots) do
        local row = layer(model, slot)
        if row then table.insert(out, lowerDescriptor(row, slot)) end
    end
    return out
end

-- Use the exact validated base. Prefer the normal resolver's descriptor so the
-- existing cache and per-source speed rules are reused. Only missing/mismatched
-- variants use the validated source; no new publication is required.
function Native.BaseDescriptor(plan, slot, descriptor, catalog)
    local entry = plan.slots[slot]
    if not entry then return descriptor end
    local id = "rbxassetid://" .. entry.consumer.baseAssetId
    if descriptor and descriptor.animationId == id then return descriptor end
    for _, candidate in ipairs(catalog or {}) do
        if candidate.animationId == id then return candidate end
    end
    return {clipId = "native_base__" .. entry.consumer.baseAssetId, animationId = id,
        priority = "Movement", looped = true}
end

local function decode(key)
    local c = curves[key]
    if c then return c end
    local raw = Registry.curves[key]
    c = {duration = raw.duration, intervals = raw.intervals, values = {}}
    for i, sample in ipairs(raw.samples) do
        c.values[i] = CFrame.new(0, 0, 0, table.unpack(sample[1]))
    end
    curves[key] = c
    return c
end

local function phase(track)
    return math.clamp(track.TimePosition / math.max(track.Length, 0.001), 0, 0.999999)
end

local function live(track)
    return track and track.IsPlaying and track.Length > 0.01
end

local function matches(entry, base, lower, attack, bridge)
    return entry and live(base) and live(lower) and live(attack)
        and assetId(base) == entry.consumer.baseAssetId and assetId(lower) == entry.row.assetId
        and assetId(attack) == entry.consumer.attackAssetId
        and base.WeightCurrent > 0.99 and lower.WeightCurrent > 0.99
        and entry.row.bridge == bridge.Name
        and math.abs(base.Length - decode(entry.consumer.baseCurve).duration) < 0.001
        and math.abs(attack.Length - decode(entry.consumer.attackCurve).duration) < 0.001
        and math.abs(lower.Length - entry.row.duration) < 0.001
end

function Native.Prepare(context, descriptor, bridge, host, stillValid)
    local cache = context.cache
    local attackDescriptor = table.clone(descriptor)
    attackDescriptor.priority, attackDescriptor.looped = "Action2", false
    local attack = cache:Get(attackDescriptor)
    local tracks = {}
    for slot, entry in pairs(context.plan.slots) do tracks[slot] = cache:Get(lowerDescriptor(entry.row, slot)) end
    local deadline = os.clock() + 0.6
    local function valid() return not context.cancelled and (not stillValid or stillValid()) end
    local function ready()
        if not cache:IsLoaded(attack) then return false end
        for slot, entry in pairs(context.plan.slots) do
            if not cache:IsLoaded(tracks[slot]) or math.abs(tracks[slot].Length - entry.row.duration) >= 0.001
                or math.abs(attack.Length - decode(entry.consumer.attackCurve).duration) >= 0.001
                or entry.row.bridge ~= bridge.Name then return false end
        end
        local base, slot = context.getBase()
        local entry = context.plan.slots[slot]
        return entry and live(base) and assetId(base) == entry.consumer.baseAssetId
            and math.abs(base.Length - decode(entry.consumer.baseCurve).duration) < 0.001
    end
    while valid() and not ready() and os.clock() < deadline do RunService.Heartbeat:Wait() end
    if not valid() or not ready() then return nil, "verified native tracks/base not ready" end
    return setmetatable({context = context, plan = context.plan, attack = attack, tracks = tracks,
        bridge = bridge, host = host, owner = true}, Native)
end

function Native:Start(speed)
    local base = self.context.getBase()
    -- A previous ordinary locomotion fade can still be active. A single base
    -- is the validated fade reference; retire only old locomotion tracks.
    for _, track in ipairs(self.context.cache.animator:GetPlayingAnimationTracks()) do
        if track ~= base and track ~= self.attack and (track.Priority == Enum.AnimationPriority.Movement or track.Priority == Enum.AnimationPriority.Idle) then
            track:Stop(0)
        end
    end
    base:AdjustWeight(1, 0)
    self.attack.Priority = Enum.AnimationPriority.Action2
    self.attack.Looped = false
    self.attack:Play(0, 0.001, speed)
    self:Before(0.001)
end

function Native:Fail(reason)
    if self.failed or not self.owner then return end
    self.failed = true
    task.defer(self.context.fallback, reason)
end

function Native:Before(weight, terminal)
    -- At natural exit command exact zero even if a late base change made the
    -- current layer unavailable. No fallback is needed for an ended attack.
    if terminal and self.attack.IsPlaying and (self.weight ~= 0 or self.attack.WeightCurrent > 0) then
        self.attack:AdjustWeight(0, 0)
        self.weight = 0
    end
    local base, slot = self.context.getBase()
    local entry = self.plan.slots[slot]
    local lower = self.tracks[slot]
    if not entry or not live(base) or not lower or assetId(base) ~= entry.consumer.baseAssetId
        or math.abs(base.Length - decode(entry.consumer.baseCurve).duration) >= 0.001
        or (not terminal and not self.attack.IsPlaying) then
        if not terminal then self:Fail("base or native attack unavailable") end
        return
    end
    local speed = base.Speed * lower.Length / base.Length
    if self.lower == lower and not lower.IsPlaying then
        if not terminal then self:Fail("native lower stopped unexpectedly") end
        return
    end
    if self.lower ~= lower then
        if self.lower then self.lower:Stop(0) end
        self.lower = lower
        lower.Priority, lower.Looped = Enum.AnimationPriority.Action3, true
        local ok, err = pcall(function()
            lower:Play(0, 1, speed)
            lower.TimePosition = phase(base) * lower.Length
        end)
        if not ok then
            if not terminal then self:Fail("native lower start failed: " .. tostring(err)) end
            return
        end
        self.speed = speed
    elseif math.abs(speed - self.speed) > 0.0001 then
        lower:AdjustSpeed(speed)
        self.speed = speed
    end
    -- Normalized phase, including reverse playback and differing source lengths.
    -- Normally both native tracks advance together; only repair actual drift.
    local drift = math.abs(phase(base) - phase(lower))
    if math.min(drift, 1 - drift) > 0.025 then lower.TimePosition = phase(base) * lower.Length end
    if not terminal then
        local targetWeight = math.max(0.0001, weight)
        if math.abs((self.weight or -1) - targetWeight) > 0.00001 then
            self.attack:AdjustWeight(targetWeight, 0)
            self.weight = targetWeight
        end
    end
    self.base, self.entry = base, entry
end

-- Observer reads already replicated tracks. Never loads, plays, seeks, changes
-- weights or stops another player's real Animator tracks.
function Native.FindReplicated(model, plan)
    local visual = model:FindFirstChild("Visual")
    local controller = visual and visual:FindFirstChildWhichIsA("AnimationController", true)
    local animator = controller and controller:FindFirstChildOfClass("Animator")
    if not animator then return nil end
    local byId = {}
    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
        local id = assetId(track)
        if id and live(track) and (not byId[id] or track.WeightCurrent > byId[id].WeightCurrent) then byId[id] = track end
    end
    local attack = byId[plan.attackId]
    if not attack then return nil end
    for _, slot in ipairs(slots) do
        local entry = plan.slots[slot]
        local lower, base = byId[entry.row.assetId], byId[entry.consumer.baseAssetId]
        if lower and base and lower.WeightCurrent > 0.5 then
            return {attack = attack, lower = lower, base = base, entry = entry}, true
        end
    end
    return nil, true -- attack is replicated, but locomotion replication is not complete
end

function Native.Observe(plan, bridge, host, observed)
    local self = setmetatable({plan = plan, bridge = bridge, host = host, owner = false}, Native)
    self:UpdateObservation(observed)
    return self
end

function Native:UpdateObservation(observed)
    self.attack, self.lower, self.base, self.entry = observed.attack, observed.lower, observed.base, observed.entry
end

function Native:Correct()
    local bridge, host = self.bridge, self.host
    if not bridge.Parent or not host.Parent or not matches(self.entry, self.base, self.lower, self.attack, bridge) then
        self.misses = (self.misses or 0) + 1
        if self.misses >= 3 then self:Fail("native pose failed readiness/identity check") end
        return false
    end
    self.misses = 0
    local attackCurve, baseCurve = decode(self.entry.consumer.attackCurve), decode(self.entry.consumer.baseCurve)
    BridgePose.Apply(bridge, host, BridgePose.Sample(attackCurve.values, attackCurve.intervals, phase(self.attack)),
        BridgePose.Sample(baseCurve.values, baseCurve.intervals, phase(self.base)), self.attack.WeightCurrent)
    local key = self.plan.identity .. "|" .. tostring(self.owner) .. "|" .. self.entry.row.assetId
    if not announced[key] then
        announced[key] = true
        print(string.format("[M696][native-player-lower] READY %s %s lower=%s base=%s attack=%s speed=%.3f/%.3f",
            self.plan.identity, self.owner and "owner" or "observer", self.entry.row.assetId,
            self.entry.consumer.baseAssetId, self.plan.attackId, self.lower.Speed, self.attack.Speed))
    end
    return true
end

function Native:Destroy()
    if not self.owner then return end
    if self.lower then self.lower:Stop(0) end
    if self.attack then self.attack:Stop(0) end
    -- Cache owns both tracks. Never destroy a cached or replicated track here.
end

return Native
