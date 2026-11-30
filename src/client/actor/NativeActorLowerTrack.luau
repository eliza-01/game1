-- M692: local visual-only lower track on the existing actor Animator.
-- Curve data is shared per verified asset; only independent leg roots are corrected.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Registry = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("animation"):WaitForChild("NativeActorLowerRegistry"))
local Probe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Native = {}
Native.__index = Native
local decoded = {}
local announced = {}

local function curveFor(row)
    local curve = decoded[row]
    if curve then return curve end
    curve = {duration = row.curve.duration, intervals = row.curve.intervals, roots = row.curve.roots, values = {}}
    for index, path in ipairs(curve.roots) do
        local values = {}
        for i, sample in ipairs(row.curve.samples) do
            local m = sample[index]
            values[i] = CFrame.new(0, 0, 0, table.unpack(m))
        end
        curve.values[path] = values
    end
    decoded[row] = curve
    return curve
end

function Native.new(entry, kind, identity, sourceId, speed, phase)
    -- Explicit session A/B switch, not a second animation authority.
    if Workspace:GetAttribute("Game1NativeActorLowerDisabled") == true then return nil end
    local key = table.concat({kind, identity, sourceId}, "|")
    local row = Registry[key]
    if not row then return nil end
    local attackAttribute = kind == "monster" and "MonsterAttackClipId" or "NpcAttackClipId"
    local attack = tostring(entry.model:GetAttribute(attackAttribute) or "")
    if not table.find(row.attacks, attack) then return nil end
    for _, path in ipairs(row.mask) do
        if not entry.targetBones[path] then return nil, "verified lower mask differs: " .. path end
    end
    for _, path in ipairs(row.curve.roots) do
        if not entry.targetBones[path] then return nil, "verified lower root differs: " .. path end
    end
    local controller = entry.visual:FindFirstChildWhichIsA("AnimationController", true)
    local animator = controller and controller:FindFirstChildOfClass("Animator")
    if not animator then return nil, "existing visual Animator unavailable" end
    local animation = Instance.new("Animation")
    animation.AnimationId = "rbxassetid://" .. row.assetId
    local track
    local ok, err = pcall(function()
        track = animator:LoadAnimation(animation)
        track.Priority = Enum.AnimationPriority.Action3
        track.Looped = true
    end)
    animation:Destroy()
    if not ok then
        if track then track:Destroy() end
        return nil, tostring(err)
    end
    local self = setmetatable({track = track, curve = curveFor(row), phase = phase, state = "loading", speed = math.max(0.01, speed),
        deadline = os.clock() + 10, native = true, key = key, assetId = row.assetId,
        entry = entry, attacks = row.attacks, attackAttribute = attackAttribute}, Native)
    entry.lowerRootPaths = self.curve.roots
    return self
end

-- Loading an asset is not the same as playing it. In particular a zero-weight
-- Play is not a reliable readiness probe. Start once Length is available and
-- only with the first real composition weight, then wait one evaluation tick.
function Native:FailureReason()
    if self.failure then return self.failure end
    if self.state == "loading" then
        if os.clock() >= self.deadline then return "asset load timeout" end
        return nil
    end
    if not self.track.IsPlaying then return "track stopped during " .. self.state end
    return nil
end

function Native:IsReady(weight)
    if self.state == "loading" then
        local length = self.track.Length
        if length <= 0.01 then return false end
        if math.abs(length - self.curve.duration) > 0.001 then
            self.failure = "duration mismatch"
            return false
        end
        if weight <= 0.001 then return false end
        local ok, err = pcall(function()
            self.track:Play(0, weight, self.speed)
            self.track.TimePosition = math.clamp(self.phase, 0, 0.999999) * length
        end)
        if not ok then self.failure = "start failed: " .. tostring(err); return false end
        self.requestedWeight = weight
        self.state = "evaluating"
        return false
    end
    if self:FailureReason() then return false end
    local wasReady = self.state == "ready"
    self.state = "ready"
    if not wasReady and Probe.IsCapturing() then
        print("[M705][qa-animation] path=actor_native key=" .. self.key .. " asset=" .. self.assetId)
    end
    if not announced[self.key] then
        announced[self.key] = true
        print("[M692][native-actor-lower] READY " .. self.key .. " -> " .. self.assetId)
    end
    return true
end

function Native:DescribeFailure(reason)
    return string.format("%s | %s -> %s | length=%.6f expected=%.6f playing=%s state=%s",
        reason, self.key, self.assetId, self.track.Length, self.curve.duration,
        tostring(self.track.IsPlaying), self.state)
end

function Native:SupportsCurrentAttack()
    return table.find(self.attacks, tostring(self.entry.model:GetAttribute(self.attackAttribute) or "")) ~= nil
end

function Native:SetPlaybackSpeed(speed)
    self.speed = math.max(0.01, speed)
    if self.state ~= "loading" then self.track:AdjustSpeed(self.speed) end
end

function Native:SetWeight(weight)
    if self.requestedWeight ~= weight then
        self.requestedWeight = weight
        self.track:AdjustWeight(weight, 0)
    end
end

function Native:GetBoneRelativeToPivot(path)
    local values = self.curve.values[path]
    if not values or self.state ~= "ready" or self.track.Length <= 0 then return nil end
    local scaled = (self.track.TimePosition / self.track.Length % 1) * self.curve.intervals
    local i = math.min(math.floor(scaled), self.curve.intervals - 1)
    return values[i + 1]:Lerp(values[i + 2], scaled - i).Rotation
end

function Native:Destroy()
    self.track:Stop(0)
    self.track:Destroy()
end

-- Apply correction at the weight already evaluated by Animator, then request
-- the next weight. Native track owns all lower channels; no Bone copy loop.
function Native:Step(entry, dt, align)
    local desired = entry.weight
    if not self:IsReady(desired) then return end
    entry.weight = self.track.WeightCurrent
    align(entry, dt)
    entry.weight = desired
    self:SetWeight(desired)
end

return table.freeze(Native)
