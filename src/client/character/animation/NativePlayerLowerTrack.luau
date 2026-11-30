-- M696: use the real Animator, not an attack-source clone. Registry contains
-- cloud-verified common lower tracks and the exact per-consumer bridge curves.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("animation")
local Registry = require(Shared:WaitForChild("NativePlayerLowerRegistry"))
local BridgePose = require(Shared:WaitForChild("PlayerBridgePose"))
local Blend = require(script.Parent:WaitForChild("NativePlayerLocomotionBlend"))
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
    if Workspace:GetAttribute("Game1NativePlayerLowerDisabled") == true then return nil, "disabled" end
    if not descriptor then return nil, "missing attack descriptor" end
    local attackId = tostring(descriptor.animationId or ""):match("^rbxassetid://(%d+)$")
    if not attackId then return nil, "invalid attack asset ID" end
    local prefix = tostring(descriptor.clipId) .. "|" .. attackId .. "|"
    local plan = {attackId = attackId, slots = {}, identity = identity(model)}
    for _, slot in ipairs(slots) do
        local row = layer(model, slot)
        if not row then return nil, "missing/incompatible layer: " .. slot end
        local selected
        for key, consumer in pairs(row.consumers) do
            if string.sub(key, 1, #prefix) == prefix then
                if selected then return nil, "ambiguous consumer: " .. slot end -- never guess between consumers
                if not Registry.curves[consumer.attackCurve] or not Registry.curves[consumer.baseCurve] then
                    return nil, "missing consumer curve: " .. slot
                end
                selected = consumer
            end
        end
        if not selected then return nil, "missing attack consumer: " .. slot end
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

-- Same acceptance thresholds as M701; identify the exact failed predicate.
local function mismatch(entry, base, lower, attack, bridge)
    if not entry then return "missing_pair_entry" end
    if not live(base) then return "base_not_live" end
    if not live(lower) then return "lower_not_live" end
    if not live(attack) then return "attack_not_live" end
    if assetId(base) ~= entry.consumer.baseAssetId then return "base_id" end
    if assetId(lower) ~= entry.row.assetId then return "lower_id" end
    if assetId(attack) ~= entry.consumer.attackAssetId then return "attack_id" end
    if math.abs(base.WeightCurrent - lower.WeightCurrent) >= 0.035 then return "pair_weight" end
    if entry.row.bridge ~= bridge.Name then return "bridge_name" end
    if math.abs(base.Length - decode(entry.consumer.baseCurve).duration) >= 0.001 then return "base_length" end
    if math.abs(attack.Length - decode(entry.consumer.attackCurve).duration) >= 0.001 then return "attack_length" end
    if math.abs(lower.Length - entry.row.duration) >= 0.001 then return "lower_length" end
    return nil
end

-- Only format track state on a committed fallback. No scan/serialization on
-- successful frames, and no new callbacks or pose ownership.
local function describeTrack(track)
    if not track then return "missing" end
    return string.format("%s(live=%s,w=%.5f,target=%s,t=%.5f,len=%.5f,speed=%.4f,loop=%s)",
        tostring(assetId(track)), tostring(track.IsPlaying), track.WeightCurrent,
        tostring(track.WeightTarget), track.TimePosition, track.Length, track.Speed, tostring(track.Looped))
end

local function describePair(slot, pair)
    if not pair then return tostring(slot) .. "=missing" end
    local entry = pair.entry
    if not entry then return tostring(slot) .. "=missing entry" end
    return string.format("%s base=%s lower=%s expected=%s/%s len=%.5f/%.5f",
        tostring(slot), describeTrack(pair.base), describeTrack(pair.lower),
        entry.consumer.baseAssetId, entry.row.assetId,
        decode(entry.consumer.baseCurve).duration, entry.row.duration)
end

function Native:Describe(reason)
    local selected = self.blend and self.blend.selected
    local parts = {tostring(reason), "rig=" .. self.plan.identity,
        "selected=" .. tostring(selected), "attack=" .. describeTrack(self.attack)}
    if self.entry then
        parts[#parts+1] = string.format("expectedAttack=%s/%.5f bridge=%s/%s", self.entry.consumer.attackAssetId,
            decode(self.entry.consumer.attackCurve).duration, self.bridge.Name, self.entry.row.bridge)
    end
    if self.blend then
        for _, slot in ipairs(slots) do
            local pair = self.blend.pairs[slot]
            if pair then parts[#parts+1] = describePair(slot, pair) end
        end
    end
    return table.concat(parts, " | ")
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
    self.blend = Blend.new()
    self.context.selectBase = function(base, slot, speed)
        return self:SelectBase(base, slot, speed)
    end
    self:Before(0.001)
end

function Native:Fail(reason)
    if self.failed or not self.owner then return end
    self.failed = true
    task.defer(self.context.fallback, self:Describe(reason))
end

-- Select the base and its matching Lower together. The Animator owns the
-- crossfade; this module owns only paired track identity, speed and phase.
function Native:SelectBase(base, slot, playbackSpeed)
    local entry, lower = self.plan.slots[slot], self.tracks[slot]
    if not entry or not base or base.Length <= .01 or not lower
        or assetId(base) ~= entry.consumer.baseAssetId
        or math.abs(base.Length - decode(entry.consumer.baseCurve).duration) >= .001 then
        return false
    end
    self.blend:Select(slot, base, lower, entry, playbackSpeed)
    self.base, self.lower, self.entry = base, lower, entry
    return true
end

function Native:Before(weight, terminal)
    if terminal and self.attack.IsPlaying and (self.weight ~= 0 or self.attack.WeightCurrent > 0) then
        self.attack:AdjustWeight(0, 0)
        self.weight = 0
    end
    local base, slot = self.context.getBase()
    if not live(base) or (not terminal and not self.attack.IsPlaying) then
        if not terminal then self:Fail("base or native attack unavailable") end
        return
    end
    if self.base ~= base or self.blend.selected ~= slot then
        if not self:SelectBase(base, slot, base.Speed) then
            if not terminal then self:Fail("base or native attack unavailable") end
            return
        end
    end
    if not self.blend:Step() then
        if not terminal then self:Fail("native lower stopped unexpectedly") end
        return
    end
    if not terminal then
        local targetWeight = math.max(0.0001, weight)
        if math.abs((self.weight or -1) - targetWeight) > 0.00001 then
            self.attack:AdjustWeight(targetWeight, 0)
            self.weight = targetWeight
        end
    end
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
    local pairsBySlot, dominant = {}, nil
    for _, slot in ipairs(slots) do
        local entry = plan.slots[slot]
        local lower, base = byId[entry.row.assetId], byId[entry.consumer.baseAssetId]
        if lower and base and lower.WeightCurrent > .001 then
            local pair = {lower = lower, base = base, entry = entry}
            pairsBySlot[slot] = pair
            if not dominant or lower.WeightCurrent > dominant.lower.WeightCurrent then dominant = pair end
        end
    end
    if dominant then
        return {attack = attack, lower = dominant.lower, base = dominant.base, entry = dominant.entry, pairs = pairsBySlot}, true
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
    self.observedPairs = observed.pairs
end

local function missed(self, reason, slot, total)
    self.misses = (self.misses or 0) + 1
    if self.misses == 1 then self.firstMiss = reason end
    if self.misses >= 3 and not self.failed and self.owner then
        self:Fail(string.format("pose gate=%s first=%s slot=%s total=%s misses=%d",
            reason, tostring(self.firstMiss), tostring(slot), tostring(total), self.misses))
    end
    return false
end

function Native:Correct()
    local bridge, host = self.bridge, self.host
    if not bridge.Parent or not host.Parent then return missed(self, "bridge_or_host_removed") end
    if not live(self.attack) then return missed(self, "attack_not_live") end
    local pairsBySlot = self.owner and self.blend.pairs or self.observedPairs
    local firstRotation, firstWeight, rotations
    local total = 0
    local attackCurve = decode(self.entry.consumer.attackCurve)
    for _, slot in ipairs(slots) do
        local pair = pairsBySlot[slot]
        if pair and pair.lower.WeightCurrent > .001 then
            local reason = mismatch(pair.entry, pair.base, pair.lower, self.attack, bridge)
            if reason then return missed(self, reason, slot) end
            local baseCurve = decode(pair.entry.consumer.baseCurve)
            local w = pair.base.WeightCurrent
            local rotation = BridgePose.Sample(baseCurve.values, baseCurve.intervals, phase(pair.base))
            if not firstRotation then
                firstRotation, firstWeight = rotation, w
            else
                rotations = rotations or {{rotation = firstRotation, weight = firstWeight}}
                rotations[#rotations + 1] = {rotation = rotation, weight = w}
            end
            total = total + w
        end
    end
    if not firstRotation then return missed(self, "no_weighted_pairs", nil, total) end
    if math.abs(total - 1) > .035 then return missed(self, "total_weight", nil, total) end
    self.misses = 0
    self.firstMiss = nil
    BridgePose.Apply(bridge, host, BridgePose.Sample(attackCurve.values, attackCurve.intervals, phase(self.attack)),
        rotations and Blend.Rotation(rotations) or firstRotation, self.attack.WeightCurrent)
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
    if self.context then self.context.selectBase = nil end
    if self.blend then
        local base = self.context.getBase()
        self.blend:Destroy(base, self.context.finishing == true)
    end
    if self.attack then self.attack:Stop(0) end
    -- Cache owns both tracks. Never destroy a cached or replicated track here.
end

return Native
