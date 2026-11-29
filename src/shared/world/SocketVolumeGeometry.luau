-- Pure oriented boxes. Local transform is unscaled asset-space; no Parts.
local Geometry = {}
function Geometry.Frame(anchor, volume, scale)
    local f = volume.frame
    return anchor * CFrame.new(f[1]*scale,f[2]*scale,f[3]*scale,f[4],f[5],f[6],f[7],f[8],f[9],f[10],f[11],f[12]), Vector3.new(table.unpack(volume.size))*scale
end
-- Project the oriented half axes onto X/Z, with a tiny numerical guard.
function Geometry.BoundsXZ(frame,size)
    local h=size*0.5
    local x,y,z=frame.RightVector,frame.UpVector,frame.LookVector
    local rx=math.abs(x.X)*h.X+math.abs(y.X)*h.Y+math.abs(z.X)*h.Z+1e-4
    local rz=math.abs(x.Z)*h.X+math.abs(y.Z)*h.Y+math.abs(z.Z)*h.Z+1e-4
    local p=frame.Position
    return p.X-rx,p.Z-rz,p.X+rx,p.Z+rz
end
function Geometry.Contains(frame, size, point)
    local p = frame:PointToObjectSpace(point)
    local h = size * 0.5
    return math.abs(p.X)<=h.X and math.abs(p.Y)<=h.Y and math.abs(p.Z)<=h.Z
end
function Geometry.Finite(v)
    return typeof(v)=="Vector3" and math.abs(v.X)<math.huge and math.abs(v.Y)<math.huge and math.abs(v.Z)<math.huge
end
function Geometry.RayEntry(frame, size, origin, direction)
    if not Geometry.Finite(origin) or not Geometry.Finite(direction) or (direction.Magnitude < 1e-6 or direction.Magnitude >= math.huge) then return nil end
    local p = frame:PointToObjectSpace(origin)
    local d = frame:VectorToObjectSpace(direction.Unit)
    local h = size * 0.5
    local near, far = 0, math.huge
    for _, axis in ipairs({"X","Y","Z"}) do
        if math.abs(d[axis]) < 1e-8 then
            if math.abs(p[axis])>h[axis] then return nil end
        else
            local a,b = (-h[axis]-p[axis])/d[axis], (h[axis]-p[axis])/d[axis]
            near, far = math.max(near, math.min(a,b)), math.min(far, math.max(a,b))
            if near>far then return nil end
        end
    end
    if near < math.huge then return near end
end
return table.freeze(Geometry)
