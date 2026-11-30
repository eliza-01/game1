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
local tracked: {[Flame]: {bone: Bone, anchor: Attachment, offset: Vector3, dynamicOffset: boolean, lastRotation: CFrame?, expectedLocalFrame: CFrame?}} = {}
local count = 0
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

local function forget(fire: Flame)
    if tracked[fire] then
        tracked[fire] = nil
        count -= 1
        if count == 0 and connection then
            connection:Disconnect()
            connection = nil
        end
    end
end

local function update(fire: Flame, state)
    if not fire:IsDescendantOf(Workspace) or not state.bone:IsDescendantOf(Workspace)
        or fire.Parent ~= state.anchor or state.anchor.Parent ~= state.bone then
        forget(fire)
        return
    end
    -- Disabled/LOD-hidden emitters do not need orientation work.
    if not fire.Enabled then return end
    -- Cancel Bone rotation, preserve the authored world-space offset from its HEAD.
    local rotation = state.bone.TransformedWorldCFrame.Rotation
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
    -- Negative Heat reverses native Fire's emission direction.
    if fire:IsA("Fire") then
        if fire.Heat < 0 then fire.Heat = -fire.Heat end
    end
end

-- No heartbeat at all until at least one bone-mounted Fire is present.
local accumulator = 0
local function ensureLoop()
    if connection then return end
    accumulator = 0
    connection = RunService.Heartbeat:Connect(PerformanceProbe.Wrap("World.BoneFire", function(dt)
        accumulator += dt
        if accumulator < STEP then return end
        accumulator %= STEP
        for fire, state in pairs(tracked) do
            update(fire, state)
        end
    end))
end

local function track(fire: Flame)
    if tracked[fire] or not fire:IsDescendantOf(Workspace) then return end
    local bone = ownerBone(fire)
    if not bone then return end
    local anchor: Attachment?
    local parent = fire.Parent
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
    local state = {bone = bone, anchor = anchor :: Attachment, offset = offset, dynamicOffset = bone.Name == "fire_socket" or bone.Name == "fireplace_01_socket", lastRotation = nil, expectedLocalFrame = nil}
    tracked[fire] = state
    count += 1
    if fire:IsA("Fire") and fire.Parent ~= anchor then fire.Parent = anchor end
    update(fire, state)
    ensureLoop()
end

function Controller.Start()
    if started then return end
    started = true
    -- One discovery pass, not a per-frame Workspace scan. DescendantAdded
    -- catches streaming, new placements, and monster/character respawns.
    Workspace.DescendantAdded:Connect(function(item)
        if item:IsA("Fire") or (item:IsA("ParticleEmitter") and item:GetAttribute("Game1BlockFire") == true) then track(item) end
    end)
    for _, item in ipairs(Workspace:GetDescendants()) do
        if item:IsA("Fire") or (item:IsA("ParticleEmitter") and item:GetAttribute("Game1BlockFire") == true) then track(item) end
    end
end

return table.freeze(Controller)
