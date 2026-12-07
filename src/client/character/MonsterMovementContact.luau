-- One-way locomotion contact. Monsters keep their world collision and never receive
-- impulses from player bodies. Query only the local player's swept navigation box;
-- no monster traversal, visual/hitbox dependency, new scheduler or remote.
local Workspace = game:GetService("Workspace")
local Contact = {}
local SKIN = 0.035
local EPSILON = 1e-7
local params = OverlapParams.new()
params.FilterType = Enum.RaycastFilterType.Include
-- Default sees monster bodies even though the physical player group does not.
params.CollisionGroup = "Default"
params.RespectCanCollide = true
params.MaxParts = 0
local cachedFolder = nil

local function flat(v)
    return Vector3.new(v.X, 0, v.Z)
end

local function radius(frame, size, axis)
    return (math.abs(frame.RightVector:Dot(axis)) * size.X
        + math.abs(frame.UpVector:Dot(axis)) * size.Y
        + math.abs(frame.LookVector:Dot(axis)) * size.Z) * 0.5
end

-- Swept separating axes for upright navigation boxes (projected extents also
-- conservatively handle temporary tilt). Use the actual shell, not rig bounds.
-- A zero-speed/touching axis is free, so sliding parallel to a face is allowed.
local function axisInterval(axis, body, obstacle, offset, delta, padding, enter, leave)
    local extent = radius(body.CFrame, body.Size, axis) + radius(obstacle.CFrame, obstacle.Size, axis) + padding
    local separation, travel = offset:Dot(axis), delta:Dot(axis)
    if math.abs(travel) < EPSILON then
        if math.abs(separation) >= extent - EPSILON then return nil, nil end
        return enter, leave
    end
    local a, b = (separation - extent) / travel, (separation + extent) / travel
    enter, leave = math.max(enter, math.min(a,b)), math.min(leave, math.max(a,b))
    if enter >= leave then return nil, nil end
    return enter, leave
end

function Contact.TravelFraction(body, obstacle, delta)
    local horizontal = flat(delta)
    if horizontal.Magnitude < EPSILON then return 1 end
    local offset = obstacle.Position - body.Position
    local enter, leave = axisInterval(Vector3.yAxis, body, obstacle, offset, delta, 0, 0, 1)
    if not enter then return 1 end
    local closestGap, escape = -math.huge, false
    for _, frame in ipairs({body.CFrame, obstacle.CFrame}) do
        for _, vector in ipairs({frame.RightVector, frame.LookVector}) do
            local axis = flat(vector)
            if axis.Magnitude > EPSILON then
                axis = axis.Unit
                local distance = offset:Dot(axis)
                local gap = math.abs(distance) - radius(body.CFrame,body.Size,axis) - radius(obstacle.CFrame,obstacle.Size,axis) - SKIN
                local outward = math.abs(distance) < EPSILON or distance * horizontal:Dot(axis) <= EPSILON
                if gap > closestGap + EPSILON then
                    closestGap, escape = gap, outward
                elseif math.abs(gap-closestGap) <= EPSILON then
                    escape = escape or outward
                end
                enter, leave = axisInterval(axis, body, obstacle, offset, delta, SKIN, enter, leave)
                if not enter then return 1 end
            end
        end
    end
    -- If a moving monster, spawn or replication already overlapped the player,
    -- never trap them: escape or travel parallel to the nearest face.
    if enter <= EPSILON and escape then return 1 end
    return enter
end

function Contact.Limit(body, manager, dt)
    if dt <= 0 then return end
    local direction = manager.MovingDirection
    local velocity = body.AssemblyLinearVelocity
    local controller = manager.ActiveController
    local speed = manager.BaseMoveSpeed * (controller and controller.MoveSpeedFactor or 1)
    local desired = flat(direction) * speed
    local horizontalVelocity = flat(velocity)
    if desired.Magnitude < EPSILON and horizontalVelocity.Magnitude < EPSILON then return end
    local folder = Workspace:FindFirstChild("Monsters")
    if not folder or not folder:IsA("Folder") then return end
    if cachedFolder ~= folder then
        cachedFolder = folder
        params.FilterDescendantsInstances = {folder}
    end
    local vertical = Vector3.new(0, velocity.Y * dt, 0)
    local wantedStep = desired * dt + vertical
    local velocityStep = horizontalVelocity * dt + vertical
    local low = Vector3.new(math.min(0,wantedStep.X,velocityStep.X), math.min(0,vertical.Y), math.min(0,wantedStep.Z,velocityStep.Z))
    local high = Vector3.new(math.max(0,wantedStep.X,velocityStep.X), math.max(0,vertical.Y), math.max(0,wantedStep.Z,velocityStep.Z))
    local frame, size = body.CFrame, body.Size
    local half = Vector3.new(radius(frame,size,Vector3.xAxis)+SKIN, radius(frame,size,Vector3.yAxis), radius(frame,size,Vector3.zAxis)+SKIN)
    local candidates = Workspace:GetPartBoundsInBox(CFrame.new(body.Position + (low+high)*0.5), high-low+half*2, params)
    local intentFraction, velocityFraction = 1, 1
    for _, part in ipairs(candidates) do
        local model = part.Parent
        -- Only the live physical navigation shell; LOD proxies, imported root,
        -- combat RootCollider and phantom corpses must never block travel.
        if part.Name == "HumanoidRootPart" and part.CanCollide and model and model.Parent == folder
            and model:GetAttribute("Game1MnpcKind") == "Monster" and model.PrimaryPart == part then
            intentFraction = math.min(intentFraction, Contact.TravelFraction(body, part, wantedStep))
            velocityFraction = math.min(velocityFraction, Contact.TravelFraction(body, part, velocityStep))
            if intentFraction == 0 and velocityFraction == 0 then break end
        end
    end
    if intentFraction < 1 then manager.MovingDirection = direction * intentFraction end
    if velocityFraction < 1 then body.AssemblyLinearVelocity = horizontalVelocity * velocityFraction + Vector3.new(0,velocity.Y,0) end
end

return table.freeze(Contact)
