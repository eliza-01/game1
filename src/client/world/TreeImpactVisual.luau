-- A transient local bend of the canonical carrier. No per-tree listeners,
-- new render connection, geometry motion or server Bone writes.
local RS = game:GetService("ReplicatedStorage")
local Profile = require(RS:WaitForChild("Game1Shared"):WaitForChild("gathering"):WaitForChild("GatheringProfile"))
local Visual = {}
local active = {}
local count = 0
local MAX_ACTIVE = 24
local WEIGHTS = {0.20, 0.35, 0.45}
local NAMES = {"Bone", "Bone.001", "Bone.002"}
local duration = Profile.ImpactDurationMs / 1000
local amplitude = math.rad(Profile.ImpactDegrees)

local function bind(model)
    local carrier = model:FindFirstChild("rig_carrier")
    local mesh = model:FindFirstChild(Profile.AssetSlug)
    if not carrier or not carrier:IsA("MeshPart") or not mesh or not mesh:IsA("MeshPart") then return nil end
    local parent = carrier
    local bones = {}
    for i, name in ipairs(NAMES) do
        local bone = parent:FindFirstChild(name)
        if not bone or not bone:IsA("Bone") then return nil end
        local base = bone.Transform
        bones[i] = {bone=bone, base=base, frame=bone.WorldCFrame * base}
        parent = bone
    end
    return bones
end

local function release(model, state)
    for _, entry in ipairs(state.bones) do
        if entry.bone.Parent then entry.bone.Transform = entry.base end
    end
    active[model] = nil
    count = count - 1
end

-- A fast push with one small rebound. A second hit starts from the current
-- bend instead of jumping to rest, with a hard cap on accumulated flex.
local function response(state, now)
    local u = math.clamp((now-state.at)/duration, 0, 1)
    local pulse = math.sin(2*math.pi*u)*(1-u)
    local x = state.fromX*(1-u)^2 + state.x*pulse
    local z = state.fromZ*(1-u)^2 + state.z*pulse
    local length = math.sqrt(x*x+z*z)
    if length > 1 then x,z = x/length,z/length end
    return x,z,u
end

function Visual.Impact(model, direction, now)
    if amplitude <= 0 or not model:IsDescendantOf(workspace) or model:GetAttribute("Game1GatheringDepleted") == true then return end
    local length = math.sqrt(direction.X^2+direction.Z^2)
    if length <= 0.001 then return end
    local state = active[model]
    local fromX, fromZ = 0, 0
    if state then
        fromX, fromZ = response(state, now)
    else
        if count >= MAX_ACTIVE then return end
        local bones = bind(model)
        if not bones then return end -- partial native streaming; never guess a different rig
        state = {bones=bones, position=model:GetPivot().Position}
        active[model] = state
        count = count + 1
    end
    state.fromX, state.fromZ = fromX, fromZ
    state.x, state.z, state.at = direction.X/length, direction.Z/length, now
end

function Visual.Step(now, viewer, inRange)
    for model, state in pairs(active) do
        local x,z,u = response(state, now)
        if not model:IsDescendantOf(workspace) or not state.bones[3].bone:IsDescendantOf(model)
            or model:GetAttribute("Game1GatheringDepleted") == true
            or not viewer or not inRange((state.position-viewer).Magnitude) or u >= 1 then
            release(model, state)
        else
            local length = math.sqrt(x*x+z*z)
            for i, entry in ipairs(state.bones) do
                local transform = entry.base
                if length > 0.0001 then
                    local axis = entry.frame:VectorToObjectSpace(Vector3.new(z/length,0,-x/length))
                    transform = entry.base * CFrame.fromAxisAngle(axis, amplitude*length*WEIGHTS[i])
                end
                entry.bone.Transform = transform
            end
        end
    end
end

function Visual.HasActive() return count > 0 end
return table.freeze(Visual)
