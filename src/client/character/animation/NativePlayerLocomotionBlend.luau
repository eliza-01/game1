-- One bounded set of at most three paired base/Lower tracks, no extra Animator.
-- One normalized scalar weight vector drives BOTH groups. Do not start
-- independent engine fades: cached tracks can retain different WeightCurrent.
-- The engine performs all bone blending; only the bridge needs the blended
-- local reference rotation (shortest-arc normalized quaternion mean).
local Blend = {}
Blend.__index = Blend
Blend.Seconds = .15
local EPS = .0001
local priorities = setmetatable({}, {__mode = "k"})

local function phase(track)
    return math.clamp(track.TimePosition / math.max(track.Length, .001), 0, .999999)
end

function Blend.new(clock)
    return setmetatable({pairs = {}, selected = nil, clock = clock or os.clock}, Blend)
end

-- The Animator still owns bone blending. We only submit identical absolute
-- weights, before evaluation, for the at-most-three pairs in a transition.
local function submit(pair, weight)
    pair.weight = weight
    pair.base:AdjustWeight(weight, 0)
    pair.lower:AdjustWeight(weight, 0)
end

local function retire(pair)
    pair.lower:Stop(0)
    pair.base:Stop(0)
    local record = priorities[pair.base]
    if record then
        pair.base.Priority = record.original
        priorities[pair.base] = nil
    end
end

function Blend:Select(slot, base, lower, entry, playbackSpeed)
    local previous = self.selected
    local pair = self.pairs[slot]
    local admitted = false
    if pair and (pair.base ~= base or pair.lower ~= lower or not base.IsPlaying or not lower.IsPlaying) then
        retire(pair)
        self.pairs[slot] = nil
        pair = nil
    end
    if not pair then
        local original = priorities[base] and priorities[base].original or base.Priority
        priorities[base] = {original = original, owner = self}
        base.Priority = Enum.AnimationPriority.Movement
        lower.Priority, lower.Looped = Enum.AnimationPriority.Action3, true
        local initial = previous and EPS or 1
        if not base.IsPlaying then base:Play(0, initial, playbackSpeed) end
        lower:Play(0, initial, base.Speed * lower.Length / base.Length)
        lower.TimePosition = phase(base) * lower.Length
        pair = {base = base, lower = lower, entry = entry, weight = initial}
        self.pairs[slot] = pair
        admitted = true
    end
    self.selected = slot
    if previous == slot and not admitted then return end

    -- Start from the last submitted vector, NOT the engine's independently
    -- evolving WeightCurrent/WeightTarget. Interruptions and cache reuse then
    -- preserve a single continuous, normalized trajectory. A new pair has
    -- only EPS seed weight, normalized with the existing pairs (no zero-weight
    -- startup and no jump from a cached track's residual weight).
    local total = 0
    for _, current in pairs(self.pairs) do total = total + current.weight end
    local fade = previous and previous ~= slot and total > EPS and Blend.Seconds or 0
    self.startedAt = self.clock()
    self.deadline = self.startedAt + fade
    self.transitioning = fade > 0
    for key, current in pairs(self.pairs) do
        local goal = key == slot and 1 or 0
        current.startWeight = total > EPS and current.weight / total or goal
        current.goal = goal
        -- Cancel any residual native fade (even if Play reused a cached track
        -- with a stale current weight). Both tracks get the same zero-fade command.
        submit(current, self.transitioning and current.startWeight or goal)
    end
end

function Blend:Step()
    local progress
    if self.transitioning then
        progress = math.clamp((self.clock() - self.startedAt) / Blend.Seconds, 0, 1)
    end
    for slot, pair in pairs(self.pairs) do
        local base, lower = pair.base, pair.lower
        if progress then
            local weight = pair.startWeight + (pair.goal - pair.startWeight) * progress
            if weight ~= pair.weight then submit(pair, weight) end
        end
        -- Never retire a still-contributing pair merely because its cached
        -- engine weight is stale. A real missing active track remains a failure.
        if slot ~= self.selected and pair.weight <= 0 and (not self.transitioning or progress == 1) then
            retire(pair)
            self.pairs[slot] = nil
        else
            if not base.IsPlaying or not lower.IsPlaying then return false end
            local speed = base.Speed * lower.Length / base.Length
            if math.abs(lower.Speed - speed) > .0001 then lower:AdjustSpeed(speed) end
            local drift = math.abs(phase(base) - phase(lower))
            if math.min(drift, 1 - drift) > .025 then lower.TimePosition = phase(base) * lower.Length end
        end
    end
    if progress == 1 then self.transitioning = false end
    return self.pairs[self.selected] ~= nil
end

-- Nlerp with a common hemisphere. For a single base return the exact existing
-- curve sample, avoiding unnecessary quaternion work outside transitions.
function Blend.Rotation(rows)
    if #rows == 1 then return rows[1].rotation end
    local reference = rows[1]
    for i = 2, #rows do if rows[i].weight > reference.weight then reference = rows[i] end end
    local x, y, z, w = 0, 0, 0, 0
    for _, row in ipairs(rows) do
        local axis, angle = reference.rotation:ToObjectSpace(row.rotation):ToAxisAngle()
        local factor = math.sin(angle / 2) * row.weight
        x, y, z = x + axis.X * factor, y + axis.Y * factor, z + axis.Z * factor
        w = w + math.cos(angle / 2) * row.weight
    end
    local vector = Vector3.new(x, y, z)
    if vector.Magnitude < 1e-8 then return reference.rotation end
    return reference.rotation * CFrame.fromAxisAngle(vector.Unit, 2 * math.atan2(vector.Magnitude, w))
end

function Blend:Destroy(selectedBase, naturalExit)
    local remaining = naturalExit and math.max(0, (self.deadline or 0) - self.clock()) or 0
    for _, pair in pairs(self.pairs) do
        pair.lower:Stop(0)
        local base = pair.base
        local record = priorities[base]
        if base == selectedBase and base.IsPlaying then
            base:AdjustWeight(1, remaining)
        else
            base:Stop(remaining)
        end
        -- An ordinary locomotion fade can outlive the action. Keep the two
        -- base tracks at equal priority until it ends, and never touch a track
        -- claimed by a new attack in the meantime.
        local function restore()
            if priorities[base] == record then
                priorities[base] = nil
                if record then pcall(function() base.Priority = record.original end) end
            end
        end
        if remaining > 0 then task.delay(remaining, restore) else restore() end
    end
    self.pairs = {}
end
return table.freeze(Blend)
