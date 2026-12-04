-- M365/M713 · Native authored Fire and tagged Block Fire share world-up alignment.
-- Particle simulation, profiles, texture and Enabled are owned by the native emitter/LOD.
-- Only presentation is changed; no effect cloning or server mutation.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Controller = {}
local STEP = 1 / 30
local ANCHOR_NAME = "Game1FireDirection"

type Flame = Fire | ParticleEmitter
local tracked: {[Flame]: any} = {}
local dirty = {}
local moving = {}
local connection: RBXScriptConnection? = nil
local started = false

local function ownerBone(fire: Flame): Bone?
    local current = fire.Parent
    while current do
        if current:IsA("Bone") then return current end
        -- Do not pull a Fire out of a separate BasePart in the rig.
        if current:IsA("BasePart") then return nil end
        if not current:IsA("Attachment") then return nil end
        current = current.Parent
    end
    return nil
end

-- Only active, dirty or continuously animated sources are admitted to the
-- existing 30 Hz loop. Static sources have no recurring orientation work.
local function stopIfIdle()
    if not next(dirty) and not next(moving) and connection then
        connection:Disconnect()
        connection = nil
    end
end

local function disconnectAll(list)
    for _, handle in ipairs(list) do handle:Disconnect() end
    table.clear(list)
end

local function deactivate(fire, state)
    state.active = false
    dirty[fire] = nil
    moving[fire] = nil
    disconnectAll(state.poseConnections)
    stopIfIdle()
end

local function forget(fire: Flame)
    local state = tracked[fire]
    if not state then return end
    tracked[fire] = nil
    deactivate(fire, state)
    disconnectAll(state.connections)
end

local function valid(fire, state)
    return fire:IsDescendantOf(Workspace) and state.bone:IsDescendantOf(Workspace)
        and fire.Parent == state.anchor and state.anchor.Parent == state.bone
end

local function update(fire: Flame, state)
    if not valid(fire, state) then forget(fire); return end
    if not fire.Enabled then deactivate(fire, state); return end
    local owner = state.bone
    local rotation
    if owner:IsA("Bone") then rotation = owner.TransformedWorldCFrame.Rotation
    else rotation = owner.CFrame.Rotation end
    local offset = state.offset
    if state.dynamicOffset then
        local authored = state.anchor:GetAttribute("Game1FireOffset")
        if typeof(authored) == "Vector3" then offset = authored end
    end
    if rotation ~= state.lastRotation or offset ~= state.offset then
        state.offset = offset
        state.expectedLocalFrame = rotation:Inverse() * CFrame.new(state.offset)
        state.lastRotation = rotation
    end
    if state.anchor.CFrame ~= state.expectedLocalFrame then
        state.anchor.CFrame = state.expectedLocalFrame
    end
    if fire:IsA("Fire") then
        if fire.Heat < 0 then fire.Heat = -fire.Heat end
    end
end

local accumulator = 0
local function ensureLoop()
    if connection or (not next(dirty) and not next(moving)) then return end
    accumulator = 0
    connection = RunService.Heartbeat:Connect(PerformanceProbe.Wrap("World.BoneFire", function(dt)
        accumulator += dt
        if accumulator < STEP then return end
        accumulator %= STEP
        -- Swap the dirty set: invalidations arriving during a correction
        -- belong to the next tick, not this iteration.
        local pending = dirty
        dirty = {}
        for fire, state in pairs(pending) do
            if tracked[fire] == state and state.active and not moving[fire] then update(fire, state) end
        end
        for fire, state in pairs(moving) do
            if tracked[fire] == state and state.active then update(fire, state) end
        end
        stopIfIdle()
    end))
end

local function invalidate(fire, state)
    if tracked[fire] ~= state or not state.active or not fire.Enabled then return end
    if not moving[fire] then dirty[fire] = state end
    ensureLoop()
end

-- Physics/Animator can change the effective world frame without property
-- signals. Those rigs retain the existing cadence while Enabled. Anchored
-- map rigs (including sway PivotTo and explicit Bone.Transform edits) use
-- property invalidation instead. Watch controller topology while active.
local function bindPose(fire, state)
    disconnectAll(state.poseConnections)
    local function watch(signal, callback)
        table.insert(state.poseConnections, signal:Connect(callback))
    end
    local function changed() invalidate(fire, state) end
    local function rebind()
        if tracked[fire] == state and state.active then
            bindPose(fire, state)
            invalidate(fire, state)
            stopIfIdle()
        end
    end
    local carrier = state.bone
    while carrier and carrier:IsA("Bone") do
        watch(carrier:GetPropertyChangedSignal("CFrame"), changed)
        watch(carrier:GetPropertyChangedSignal("Transform"), changed)
        carrier = carrier.Parent
    end
    local continuous = false
    if carrier and carrier:IsA("BasePart") then
        continuous = not carrier.Anchored
        watch(carrier:GetPropertyChangedSignal("CFrame"), changed)
        watch(carrier:GetPropertyChangedSignal("Anchored"), rebind)
        local ancestor = carrier.Parent
        while ancestor and ancestor ~= Workspace do
            if ancestor:IsA("Model") then
                if ancestor:FindFirstChildOfClass("AnimationController") or ancestor:FindFirstChildOfClass("Humanoid") then
                    continuous = true
                end
                local function controllerChanged(child)
                    if child:IsA("AnimationController") or child:IsA("Humanoid") then rebind() end
                end
                watch(ancestor.ChildAdded, controllerChanged)
                watch(ancestor.ChildRemoved, controllerChanged)
            end
            ancestor = ancestor.Parent
        end
    else
        -- Unknown hierarchy: preserve correctness instead of assuming static.
        continuous = true
    end
    moving[fire] = if continuous then state else nil
    watch(state.anchor:GetAttributeChangedSignal("Game1FireOffset"), changed)
    watch(state.anchor:GetPropertyChangedSignal("CFrame"), function()
        if state.anchor.CFrame ~= state.expectedLocalFrame then changed() end
    end)
    if fire:IsA("Fire") then
        watch(fire:GetPropertyChangedSignal("Heat"), function() if fire.Heat < 0 then changed() end end)
    end
end

local function refresh(fire, state)
    if tracked[fire] ~= state then return end
    if not valid(fire, state) then forget(fire); return end
    if not fire.Enabled then deactivate(fire, state); return end
    -- A deferred false/true pair can arrive after Enabled is true again.
    if state.active then invalidate(fire, state); return end
    state.active = true
    -- Re-read the current pose after LOD or gameplay re-enables the flame.
    update(fire, state)
    if not state.active then return end
    bindPose(fire, state)
    ensureLoop()
end

local function track(fire: Flame)
    if tracked[fire] or not fire:IsDescendantOf(Workspace) then return end
    local bone = ownerBone(fire)
    local anchor: Attachment?
    local parent = fire.Parent
    -- Only canonical tagged Block Fire opts a BasePart into world-up tracking.
    -- Native Fire on a Part remains untouched.
    if not bone and fire:IsA("ParticleEmitter") and parent and parent.ClassName == "Attachment"
        and parent.Parent and parent.Parent:IsA("BasePart") then
        bone = parent.Parent
    end
    if not bone then return end
    local offset = Vector3.zero
    if fire:IsA("ParticleEmitter") then
        -- Only the explicitly authored Block Fire contract. Never move smoke,
        -- trails, combat effects or arbitrary ParticleEmitters.
        if fire:GetAttribute("Game1BlockFire") ~= true or not parent
            or parent.ClassName ~= "Attachment" or parent.Name ~= "Game1FireDirectionBlock"
            or parent.Parent ~= bone then return end
        anchor = parent :: Attachment
        local authoredOffset = anchor:GetAttribute("Game1FireOffset")
        if typeof(authoredOffset) == "Vector3" then offset = authoredOffset end
    elseif parent and parent.ClassName == "Attachment" and parent.Name:sub(1, #ANCHOR_NAME) == ANCHOR_NAME
        and parent.Parent == bone then
        anchor = parent :: Attachment
    else
        -- Local-only adapter for earlier authored Fire (direct Bone / custom
        -- Attachment). No persistent Place mutations, no separate fire clone.
        local candidate = bone:FindFirstChild(ANCHOR_NAME)
        if candidate and candidate:IsA("Attachment") and not candidate:FindFirstChildOfClass("Fire") then
            anchor = candidate
        else
            local name = ANCHOR_NAME
            local suffix = 2
            while bone:FindFirstChild(name) do
                name = ANCHOR_NAME .. tostring(suffix)
                suffix += 1
            end
            anchor = Instance.new("Attachment")
            anchor.Name = name
            anchor.Parent = bone
        end
    end
    local state = {bone = bone, anchor = anchor :: Attachment, offset = offset,
        dynamicOffset = fire:IsA("ParticleEmitter"), lastRotation = nil, expectedLocalFrame = nil,
        active = false, connections = {}, poseConnections = {}}
    tracked[fire] = state
    if fire:IsA("Fire") and fire.Parent ~= anchor then fire.Parent = anchor end
    if tracked[fire] ~= state then return end
    table.insert(state.connections, fire:GetPropertyChangedSignal("Enabled"):Connect(function() refresh(fire, state) end))
    table.insert(state.connections, fire.AncestryChanged:Connect(function()
        if tracked[fire] ~= state then return end
        -- An ancestor can be replaced without a new Workspace descendant.
        if not valid(fire, state) then
            forget(fire)
            task.defer(function() track(fire) end)
        elseif state.active then
            bindPose(fire, state)
            invalidate(fire, state)
        end
    end))
    refresh(fire, state)
end

function Controller.Start()
    if started then return end
    started = true
    -- One discovery pass, not a per-frame Workspace scan. DescendantAdded
    -- catches streaming, new placements, and monster/character respawns.
    Workspace.DescendantAdded:Connect(function(item)
        if item:IsA("Fire") or (item:IsA("ParticleEmitter") and item:GetAttribute("Game1BlockFire") == true) then track(item) end
    end)
    Workspace.DescendantRemoving:Connect(function(item)
        if tracked[item] then
            forget(item)
            -- DescendantRemoving may run before Parent changes. A move
            -- within Workspace must reacquire against the final hierarchy.
            task.defer(function() track(item) end)
        end
    end)
    for _, item in ipairs(Workspace:GetDescendants()) do
        if item:IsA("Fire") or (item:IsA("ParticleEmitter") and item:GetAttribute("Game1BlockFire") == true) then track(item) end
    end
end

return table.freeze(Controller)
