--!strict
-- Locally evaluated Bone.Transform: Roblox does not replicate this property.
-- Server owns the Game1WindmillDoorOpen transition; client only interpolates.
local Workspace = game:GetService("Workspace")
local Door = {}
local OPEN_ANGLE = math.rad(90)
local DURATION = 0.55

export type State = {hinge: Bone, lastAngle: number?, settledOpen: boolean?, settledAt: any}

function Door.Bind(model: Model): State?
    local hinge: Bone? = nil
    for _, child in model:GetDescendants() do
        if child.Name == "windmill_door_socket" and child:IsA("Bone") then
            if hinge then return nil end
            hinge = child
        end
    end
    if not hinge then return nil end
    return {hinge = hinge}
end

local function apply(state: State, angle: number)
    if state.hinge.Parent and state.lastAngle ~= angle then
        state.hinge.Transform = CFrame.Angles(0, angle, 0)
        state.lastAngle = angle
    end
end

function Door.Settle(model: Model, state: State)
    local open = model:GetAttribute("Game1WindmillDoorOpen") == true
    apply(state, if open then OPEN_ANGLE else 0)
    state.settledOpen = open
    state.settledAt = model:GetAttribute("Game1WindmillDoorChangedAt")
end

-- Return true only while a transition is in flight. Stable doors do not
-- belong to the update queue, including authored initial closed doors.
function Door.Update(model: Model, state: State, now: number): boolean
    if not state.hinge.Parent then return false end
    local open = model:GetAttribute("Game1WindmillDoorOpen") == true
    local changed = model:GetAttribute("Game1WindmillDoorChangedAt")
    if state.settledOpen == open and state.settledAt == changed then return false end
    local fraction = 1
    if typeof(changed) == "number" then
        fraction = math.clamp((now - changed) / DURATION, 0, 1)
        fraction = fraction * fraction * (3 - 2 * fraction)
    end
    local degrees = if open then fraction else 1 - fraction
    apply(state, OPEN_ANGLE * degrees)
    if fraction >= 1 then
        state.settledOpen, state.settledAt = open, changed
        return false
    end
    state.settledOpen, state.settledAt = nil, nil
    return true
end

function Door.Reset(state: State)
    if state.hinge.Parent then state.hinge.Transform = CFrame.identity end
    state.lastAngle, state.settledOpen, state.settledAt = nil, nil, nil
end

return table.freeze(Door)
