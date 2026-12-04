-- M740: shared authoring/runtime contract. No temporary image references are saved.
local Profile = {}
Profile.Tag = "Game1WaterSurface"
Profile.GroupAttribute = "Game1WaterGroup"
Profile.DataAttribute = "Game1WaterProfile"
Profile.NameAttribute = "Game1WaterName"
Profile.Version = 2

Profile.Sections = {
    {name = "Surface · Preview 03", fields = {
        {"tileU", "World tile · studs", 64, 4, 256, 4},
        {"tileV", "Wave length · approx. studs", 64, 4, 256, 4},
        {"contrast", "Wave contrast", 0.55, 0, 1, 0.05},
        {"highlight", "Wave highlights", 0.22, 0, 1, 0.05},
        {"deepColor", "Deep color · HEX", "183742"},
        {"waterColor", "Water color · HEX", "2C5862"},
        {"flowColor", "Highlight color · HEX", "4E7A80"},
    }},
    {name = "Flow · surface direction", fields = {
        {"angle", "Direction · degrees (0 = projected +Z)", 0, -180, 180, 5},
        {"speed", "Surface speed · studs/s", 1.10, 0, 12, 0.1},
        {"drift", "Ripple drift · flow multiplier", 0.62, 0, 2, 0.05},
    }},
    {name = "Preview 03 · moving ripple layer", fields = {
        {"patternTile", "Ripple tile · studs", 72, 8, 256, 4},
        {"patternSpeed", "Ripple layer speed · studs/s", 0.62, 0, 12, 0.05},
        {"patternStrength", "Layer strength · 0 = off", 0.42, 0, 1, 0.05},
        {"patternCount", "Ripples per tile", 14, 1, 32, 1},
    }},
    {name = "Dynamic ripples · arcs & circles", fields = {
        {"maxRipples", "Max active · per group", 6, 0, 16, 1},
        {"spawnInterval", "Mean spawn interval · s", 0.65, 0.15, 8, 0.05},
        {"life", "Mean lifetime · s", 2.8, 0.5, 8, 0.2},
        {"diameter", "Mean diameter · studs", 5, 0.5, 30, 0.5},
        {"arcAngle", "Symmetric arc · degrees", 145, 30, 300, 5},
        {"circleChance", "Circle fraction", 0.3, 0, 1, 0.05},
        {"opacity", "Opacity", 0.42, 0, 1, 0.05},
        {"thickness", "Ring thickness", 0.018, 0.006, 0.06, 0.002},
        {"rippleColor", "Ripple color · HEX", "96BCBE"},
    }},
    {name = "Visibility", fields = {
        {"distance", "Animation distance · studs", 180, 20, 600, 10},
        {"frequency", "Update rate · Hz", 24, 10, 30, 2},
    }},
}
local function validHex(value)
    return type(value) == "string" and #value == 6 and value:match("^%x%x%x%x%x%x$") ~= nil
end
function Profile.Normalize(raw)
    raw = type(raw) == "table" and raw or {}
    local result = {version = Profile.Version}
    for _, section in ipairs(Profile.Sections) do
        for _, field in ipairs(section.fields) do
            local key, default = field[1], field[3]
            local value = raw[key]
            if type(default) == "number" then
                if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then value = default end
                value = math.clamp(value, field[4], field[5])
                if key == "maxRipples" or key == "frequency" or key == "patternCount" then value = math.round(value) end
            else
                value = validHex(value) and string.upper(value) or default
            end
            result[key] = value
        end
    end
    return result
end
function Profile.ParseField(field, text)
    if type(field[3]) == "number" then
        local n = tonumber(text)
        if not n or n ~= n or n < field[4] or n > field[5] then return nil end
        if (field[1] == "maxRipples" or field[1] == "frequency" or field[1] == "patternCount") and n % 1 ~= 0 then return nil end
        return n
    end
    local hex = string.gsub(text, "^#", "")
    return validHex(hex) and string.upper(hex) or nil
end
function Profile.Color(hex)
    return Color3.fromRGB(tonumber(hex:sub(1,2),16), tonumber(hex:sub(3,4),16), tonumber(hex:sub(5,6),16))
end
function Profile.Decode(http, value, part)
    if type(value) ~= "string" then return nil, "Missing water profile" end
    local ok, raw = pcall(http.JSONDecode, http, value)
    if not ok or type(raw) ~= "table" or (raw.version ~= 1 and raw.version ~= Profile.Version) then return nil, "Invalid water profile version" end
    local p=Profile.Normalize(raw)
    -- M740 stored a direction relative to a common Part yaw. Convert once
    -- on decode, then save v2 in the world frame; no authoring mutation on read.
    if raw.version==1 then
        if not part or not part:IsA("Part") then return nil,"Missing v1 water orientation" end
        p.angle=(p.angle+Profile.Bounds(part).rotation+180)%360-180
    end
    return p
end
function Profile.Key(p, keys)
    local values = {}
    for _, key in ipairs(keys) do values[#values+1] = tostring(p[key]) end
    return table.concat(values, "|")
end
function Profile.Direction(p)
    local a = math.rad(p.angle)
    return math.sin(a), math.cos(a)
end
-- Orthonormal plane coordinates shared by coplanar Top faces, regardless of
-- Part yaw, pitch or roll. Horizontal water retains the original world XZ
-- frame. When +Z is nearly normal to the surface, use projected world down.
function Profile.Bounds(part)
    local cf, size = part.CFrame, part.Size
    local normal = cf.UpVector
    local reference = math.abs(normal.Z)>0.99 and Vector3.new(0,-1,0) or Vector3.new(0,0,1)
    local axisV = (reference-normal*reference:Dot(normal)).Unit
    local axisU = normal:Cross(axisV).Unit
    local center = cf.Position+normal*(size.Y/2)
    local right,down = cf.RightVector,-cf.LookVector
    local rx,rz = right:Dot(axisU),right:Dot(axisV)
    local dx,dz = down:Dot(axisU),down:Dot(axisV)
    return {u=center:Dot(axisU),v=center:Dot(axisV),width=size.X,length=size.Z,
        axisU=axisU,axisV=axisV,normal=normal,center=center,
        rx=rx,rz=rz,dx=dx,dz=dz,rotation=math.deg(math.atan2(dx,rx))}
end
function Profile.Project(b,point)
    return point:Dot(b.axisU),point:Dot(b.axisV)
end
function Profile.ToLocal(b,u,v)
    local x,z=u-b.u,v-b.v
    return x*b.rx+z*b.rz,x*b.dx+z*b.dz
end
function Profile.ToWorld(b,x,z)
    return b.u+x*b.rx+z*b.dx,b.v+x*b.rz+z*b.dz
end
function Profile.Intersects(b,u,v,r)
    local x,z=Profile.ToLocal(b,u,v)
    return math.abs(x)<=b.width/2+r and math.abs(z)<=b.length/2+r
end
-- Separate planes may share a profile and clock, never a transient ripple.
function Profile.SamePlane(a,b)
    return (a.normal-b.normal).Magnitude<=0.00001
        and (a.axisV-b.axisV).Magnitude<=0.0001
        and math.abs((a.center-b.center):Dot(a.normal))<=0.005
end
function Profile.ValidatePart(part)
    if not part:IsA("Part") or part.Shape ~= Enum.PartType.Block or not part:IsDescendantOf(workspace) then
        return false, "Only rectangular Parts in Workspace are supported"
    end
    return true
end
-- Per-surface Extra ranges never modify the shared group profile. In the
-- far band the authored flat Part is the inexpensive representation.
function Profile.ExtraAnimationDistance(part,p)
    local full = part:GetAttribute("Game1ExtraRangeFull")
    local hide = part:GetAttribute("Game1ExtraRangeHide")
    if type(hide) ~= "number" or hide % 1 ~= 0 or hide < 20 or hide > 10000 then return nil end
    if type(full) == "number" and full % 1 == 0 and full >= 20 and hide-full >= 25 then return full end
    -- A static Part can later become a water surface. Retain its Hide
    -- override and inherit a bounded animation range until explicitly edited.
    return p and math.min(p.distance,hide) or nil
end
function Profile.AnimationDistance(part,p)
    return Profile.ExtraAnimationDistance(part,p) or p.distance
end
function Profile.Near(part,point,distance)
    if not point then return true end
    local localPoint=part.CFrame:PointToObjectSpace(point)
    local size=part.Size
    local dx=math.max(0,math.abs(localPoint.X)-size.X/2)
    local dz=math.max(0,math.abs(localPoint.Z)-size.Z/2)
    local dy=localPoint.Y-size.Y/2
    return dx*dx+dy*dy+dz*dz<=distance*distance
end
function Profile.ValidateParts(parts)
    if #parts==0 then return false,"Select one or more block Parts" end
    for _,part in ipairs(parts) do
        local ok,reason=Profile.ValidatePart(part)
        if not ok then return false,reason end
    end
    return true
end
-- SAT for rotated rectangles. Positive area overlaps are allowed, but the
-- authoring UI warns about coplanar depth fighting; it never changes geometry.
function Profile.HasOverlap(parts)
    local bounds={}
    for i,part in ipairs(parts) do bounds[i]=Profile.Bounds(part) end
    for i,x in ipairs(bounds) do
        for j=i+1,#bounds do
            local y=bounds[j]
            if Profile.SamePlane(x,y) then
                local separated=false
                for _,axis in ipairs({{x.rx,x.rz},{x.dx,x.dz},{y.rx,y.rz},{y.dx,y.dz}}) do
                    local u,v=axis[1],axis[2]
                    local distance=math.abs((x.u-y.u)*u+(x.v-y.v)*v)
                    local function extent(b)
                        return math.abs(b.rx*u+b.rz*v)*b.width/2+math.abs(b.dx*u+b.dz*v)*b.length/2
                    end
                    if distance>=extent(x)+extent(y)-0.005 then separated=true;break end
                end
                if not separated then return true end
            end
        end
    end
    return false
end
-- Native Texture projection. Both physical tile axes use the SAME scale so
-- arbitrary yaw cannot shear the texture. Wave length is baked into the
-- periodic spectrum rather than non-uniformly scaling rotated UV axes.
-- The renderer uses the clockwise UV rotation and offset in the pre-rotation
-- coordinate frame. Do modulo in the flow frame, NOT the rotated Part frame.
function Profile.NativeTransform(b,p,tile)
    local a=math.rad(p.angle)
    local c,s=math.cos(a),math.sin(a)
    local x,z=Profile.ToWorld(b,-b.width/2,-b.length/2)
    local rotation=p.angle-b.rotation
    local rad=math.rad(rotation)
    return {tile=tile,rotation=rotation,c=math.cos(rad),s=math.sin(rad),
        u=x*c-z*s,v=x*s+z*c}
end
function Profile.NativePhase(transform,elapsed,speed,cross)
    local tile=transform.tile
    local half=tile/2
    local u=(transform.u-elapsed*cross)%tile-half
    local v=(transform.v-elapsed*speed)%tile-half
    return u*transform.c+v*transform.s+half,-u*transform.s+v*transform.c+half
end
function Profile.Smooth(a,b,x)
    local t = math.clamp((x-a)/(b-a),0,1)
    return t*t*(3-2*t)
end
-- Arc mask has mirror symmetry about the downstream axis; circles omit it.
function Profile.RippleAlpha(x,y,p,circle)
    local r = math.sqrt(x*x+y*y)
    local band = math.exp(-((r-0.36)/p.thickness)^2)
        + 0.35*math.exp(-((r-0.27)/(p.thickness*1.4))^2)
    if not circle and r > 0.00001 then
        local u,v = Profile.Direction(p)
        local angle = math.acos(math.clamp((x*u+y*v)/r,-1,1))
        local half = math.rad(p.arcAngle/2)
        band = band*(1-Profile.Smooth(half*0.72,half,angle))
    end
    return math.clamp(band,0,1)
end
return Profile
