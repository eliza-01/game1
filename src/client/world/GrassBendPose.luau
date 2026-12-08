-- Authored Grass 02 rig only. Never change root, weights, BasePart or physics.
local Pose = {}
local BEND_COUNT = 12

function Pose.Bind(model)
    local carrier = model:FindFirstChild("rig_carrier")
    local visual = model:FindFirstChild("grass_02")
    if not carrier or not carrier:IsA("MeshPart")
        or not visual or not visual:IsA("MeshPart") then return nil end
    local root = carrier:FindFirstChild("root")
    if not root or not root:IsA("Bone") then return nil end
    local bones = {}
    for i = 1, BEND_COUNT do
        local bone = root:FindFirstChild(string.format("grass_bend_%02d", i))
        if not bone or not bone:IsA("Bone") then return nil end
        bones[i] = {bone=bone, base=bone.Transform, x=0, z=0}
    end
    return {bones=bones, carrier=carrier, root=root, visual=visual}
end

function Pose.Reset(state)
    for _, entry in ipairs(state.bones) do
        if entry.bone.Parent and entry.bone.Transform ~= entry.base then
            entry.bone.Transform = entry.base
        end
        entry.x, entry.z = 0, 0
    end
end

-- Pure scalar wave and contact math; world XZ displacement angles in radians.
function Pose.Wind(now, x, z, directionX, directionZ, degrees, period, wavelength)
    local phase = (x*directionX+z*directionZ)/wavelength
    local amplitude = math.rad(degrees) * (0.45 + 0.55*math.sin(2*math.pi*(now/period-phase)))
    return amplitude*directionX, amplitude*directionZ
end

function Pose.Contact(dx, dz, dy, radius, degrees, fallbackX, fallbackZ)
    if math.abs(dy) > radius then return 0, 0 end
    local length = math.sqrt(dx*dx+dz*dz)
    if length >= radius then return 0, 0 end
    local strength = (1-length/radius)^2 * (1-math.abs(dy)/radius)
    local amplitude = math.rad(degrees)*strength
    if length < 0.001 then return fallbackX*amplitude, fallbackZ*amplitude end
    return dx/length*amplitude, dz/length*amplitude
end

function Pose.Smooth(x, target, dt, seconds)
    return target+(x-target)*math.exp(-dt/math.max(0.001, seconds))
end

function Pose.Update(state, settings, now, dt, foot, directionX, directionZ, contactAllowed)
    for _, entry in ipairs(state.bones) do
        local bone = entry.bone
        if bone.Parent == state.root then
            -- WorldCFrame is the unanimated rest frame. Transform is relative to
            -- it; convert a world-space bend axis into authored bone space.
            local frame = bone.WorldCFrame * entry.base
            local pos = frame.Position
            local wx, wz = 0, 0
            if settings.windEnabled then
                wx,wz = Pose.Wind(now,pos.X,pos.Z,directionX,directionZ,settings.windDegrees,settings.windPeriod,settings.windWavelength)
            end
            local cx,cz = 0,0
            if foot and contactAllowed and settings.contactEnabled then
                cx,cz = Pose.Contact(pos.X-foot.X,pos.Z-foot.Z,pos.Y-foot.Y,settings.contactRadius,settings.contactDegrees,directionX,directionZ)
            end
            local response = (cx ~= 0 or cz ~= 0) and 0.12 or settings.recoverySeconds
            entry.x = Pose.Smooth(entry.x,cx,dt,response)
            entry.z = Pose.Smooth(entry.z,cz,dt,response)
            if math.abs(entry.x)<0.0001 then entry.x=0 end
            if math.abs(entry.z)<0.0001 then entry.z=0 end
            local bx,bz = wx+entry.x,wz+entry.z
            local angle = math.sqrt(bx*bx+bz*bz)
            local transform = entry.base
            if angle > 0.0001 then
                local axis = frame:VectorToObjectSpace(Vector3.new(bz/angle,0,-bx/angle))
                transform = entry.base * CFrame.fromAxisAngle(axis,math.min(angle,math.rad(75)))
            end
            if bone.Transform ~= transform then bone.Transform = transform end
        end
    end
end

return table.freeze(Pose)
