-- Socket-free rigid gates. Keep closed reference frames immutable; the handle
-- follows its leaf's exact world delta, not its own independent rotation.
local Assembly = {}
local names = {door_arc=true, door_l=true, door_r=true, door_handle_l=true, door_handle_r=true}

local function corners(part, callback)
    local half = part.Size * 0.5
    for _, x in ipairs({-1, 1}) do
        for _, y in ipairs({-1, 1}) do
            for _, z in ipairs({-1, 1}) do
                callback(part.CFrame:PointToWorldSpace(Vector3.new(x*half.X,y*half.Y,z*half.Z)))
            end
        end
    end
end

local function minVector(a,b)
    return Vector3.new(math.min(a.X,b.X),math.min(a.Y,b.Y),math.min(a.Z,b.Z))
end
local function maxVector(a,b)
    return Vector3.new(math.max(a.X,b.X),math.max(a.Y,b.Y),math.max(a.Z,b.Z))
end

-- Extremes of a*cos(t)+b*sin(t) on the real 90-degree sweep. The
-- opposite side of the doorway stays usable for closing from outside the arc.
local function extrema(a,b,angle)
    local finish=a*math.cos(angle)+b*math.sin(angle)
    local low,high=math.min(a,finish),math.max(a,finish)
    local critical=math.atan2(b,a)
    for k=-2,2 do
        local t=critical+k*math.pi
        if t>=math.min(0,angle) and t<=math.max(0,angle) then
            local value=a*math.cos(t)+b*math.sin(t)
            low,high=math.min(low,value),math.max(high,value)
        end
    end
    return low,high
end

function Assembly.Bind(model,reverse)
    local parts = {}
    local collisionIds = {}
    for _, node in ipairs(model:GetDescendants()) do
        if node:IsA("BasePart") then
            if node:GetAttribute("Game1LocationCollisionOwned") == true then
                -- M343C Blueprint primitives are direct children of the placement.
                -- They belong to the stationary arch, not the five animated pieces.
                -- Leave all their authored physics and frames to Location collision.
                local id = node:GetAttribute("Game1LocationCollisionPartId")
                if node.Parent ~= model or not (node:IsA("Part") or node:IsA("WedgePart") or node:IsA("CornerWedgePart"))
                    or type(id) ~= "string" or #id > 64 or not id:match("^[A-Za-z0-9][A-Za-z0-9_%-]*$") or collisionIds[id] then
                    return nil, "invalid generated Location collision primitive"
                end
                collisionIds[id] = true
            else
                if not node:IsA("MeshPart") or not names[node.Name] or parts[node.Name] then
                    return nil, "expected exactly five unique authored MeshParts plus registered arch collision primitives"
                end
                parts[node.Name] = node
            end
        elseif node:IsA("Bone") then
            return nil, "rigid gates must not contain Bones"
        end
    end
    for name in pairs(names) do
        if not parts[name] then return nil, "missing " .. name end
    end
    local arc = parts.door_arc
    local pairsBySide = {
        {leaf=parts.door_l, handle=parts.door_handle_l, sign=1},
        {leaf=parts.door_r, handle=parts.door_handle_r, sign=-1},
    }
    local inf = Vector3.new(math.huge,math.huge,math.huge)
    local minOpening,maxOpening = inf,-inf
    local minSweep,maxSweep = inf,-inf
    for _, pair in ipairs(pairsBySide) do
        pair.closed = pair.leaf:GetPivot()
        pair.handleOffset = pair.closed:ToObjectSpace(pair.handle:GetPivot())
        local pivot = pair.closed.Position
        local angle=math.rad(90)*pair.sign*(reverse and -1 or 1)
        for _, part in ipairs({pair.leaf,pair.handle}) do
            corners(part,function(point)
                if part==pair.leaf then
                    local localPoint = arc.CFrame:PointToObjectSpace(point)
                    minOpening,maxOpening=minVector(minOpening,localPoint),maxVector(maxOpening,localPoint)
                end
                local delta=point-pivot
                local lowX,highX=extrema(delta.X,delta.Z,angle)
                local lowZ,highZ=extrema(delta.Z,-delta.X,angle)
                minSweep=minVector(minSweep,Vector3.new(pivot.X+lowX,point.Y,pivot.Z+lowZ))
                maxSweep=maxVector(maxSweep,Vector3.new(pivot.X+highX,point.Y,pivot.Z+highZ))
            end)
        end
    end
    local openingSize=maxOpening-minOpening
    local sweepSize=maxSweep-minSweep+Vector3.new(0.1,0.1,0.1)
    return {arc=arc,pairs=pairsBySide,parts=parts,
        openingFrame=arc.CFrame*CFrame.new((minOpening+maxOpening)*0.5),
        openingSize=openingSize,
        sweepFrame=CFrame.new((minSweep+maxSweep)*0.5),sweepSize=sweepSize}
end

function Assembly.Apply(binding,fraction,reverse)
    for _, pair in ipairs(binding.pairs) do
        if pair.leaf.Parent and pair.handle.Parent then
            -- World vertical axis through the imported pivot: avoids dependence
            -- on the FBX local-axis convention or the handle's pivot orientation.
            local closed=pair.closed
            local angle=math.rad(90)*fraction*pair.sign*(reverse and -1 or 1)
            local frame=CFrame.new(closed.Position)*CFrame.Angles(0,angle,0)*closed.Rotation
            pair.leaf:PivotTo(frame)
            pair.handle:PivotTo(frame*pair.handleOffset)
        end
    end
end

return table.freeze(Assembly)
