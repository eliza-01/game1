-- Owner-only configurable cast visual. It never advances or resolves the skill.
local RunService = game:GetService("RunService")
local SpatialRoot = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))

local Sigil = {}
local PALE_GOLD = Color3.fromRGB(255, 247, 204)
local WARM_GOLD = Color3.fromRGB(255, 205, 104)
local DEFAULT_COLUMN_TRANSPARENCY = 81
local RING_STEPS = 20
local STAR_SECONDS, INWARD_SECONDS = .600, .060
local GROUND_LIFT = .10
-- Part.Shape Cylinder's axis is X. Rotate it upright once, not every frame.
local UPRIGHT_CYLINDER = CFrame.Angles(0, 0, math.pi/2)

local function point(radius, angle)
    return Vector3.new(radius*math.sin(angle), 0, -radius*math.cos(angle))
end

local function makePart(folder, name, color)
    local part = Instance.new("Part")
    part.Name = name
    part.Anchored = true
    part.CanCollide = false
    part.CanTouch = false
    part.CanQuery = false
    part.CastShadow = false
    -- Same material-driven glow as the quest compass.
    part.Material = Enum.Material.Neon
    part.Color = color
    part.Transparency = 1
    part.Parent = folder
    return part
end

local function makeLine(folder, name, core, halo)
    return {core=makePart(folder, name, core), halo=makePart(folder, name.."Halo", halo)}
end

local function tuningValues(tuning)
    if type(tuning)~="table" then tuning={} end
    local function offset(value)
        return if type(value)=="number" and value==value and math.abs(value)<math.huge
            then math.clamp(value,-10,10) else 0
    end
    local percent=tuning.columnTransparencyPct
    if type(percent)~="number" or not (percent>=0 and percent<=100) then percent=DEFAULT_COLUMN_TRANSPARENCY end
    local columnOpacity=(100-percent)/100
    local hex = tuning.glowColor
    local forward, right = offset(tuning.forwardStuds), offset(tuning.rightStuds)
    if type(hex)~="string" or not hex:match("^#%x%x%x%x%x%x$") or hex:upper()=="#FFF7CC" then
        return forward,right,PALE_GOLD,WARM_GOLD,columnOpacity
    end
    local r,g,b = tonumber(hex:sub(2,3),16),tonumber(hex:sub(4,5),16),tonumber(hex:sub(6,7),16)
    return forward,right,Color3.fromRGB(r,g,b),Color3.fromRGB(math.round(r*.87),math.round(g*.87),math.round(b*.87)),columnOpacity
end

function Sigil.CoreColor(tuning)
    local _, _, core = tuningValues(tuning)
    return core
end

local function horizontalOffset(frame, forward, right)
    local look = frame.LookVector
    local direction = Vector3.new(look.X,0,look.Z)
    if direction.Magnitude<.001 then
        local side = frame.RightVector
        direction = Vector3.new(side.Z,0,-side.X)
    end
    local axis = direction.Unit
    return axis*forward+Vector3.new(-axis.Z,0,axis.X)*right
end

local function line(trace, a, b)
    local length = (b-a).Magnitude
    if length <= .025 then trace.core.Transparency=1;trace.halo.Transparency=1;return end
    local frame = CFrame.lookAt((a+b)*.5, b)
    trace.core.Size = Vector3.new(.155, .066, length+.055)
    trace.halo.Size = Vector3.new(.40, .032, length+.11)
    trace.core.CFrame = frame
    trace.halo.CFrame = frame
    trace.core.Transparency = 0
    trace.halo.Transparency = .58
end

-- Returns the trace's moving endpoint. Committed segments are only moved
-- when the origin moves (or first laid down), not rebuilt every frame.
local function path(parts, points, ratio, origin, committed, moved)
    local units = ratio * #parts
    local whole = math.floor(units)
    for i = if moved then 1 else committed+1, whole do
        line(parts[i], origin+points[i], origin+points[i+1])
    end
    if whole >= #parts then return whole, origin+points[#parts+1] end
    local a, b = points[whole+1], points[whole+2]
    local cursor = origin+a:Lerp(b, units-whole)
    line(parts[whole+1], origin+a, cursor)
    return whole, cursor
end

local function visiblePart(node, root)
    return node ~= root and node:IsA("BasePart") and node.Transparency < 1
        and node.Name ~= "RootCollider" and node.Name ~= "NavigationRoot"
        and node.Name ~= "HumanoidRootPart" and node.Name ~= "GroundSensorPart"
end

local function dimensions(actor, root)
    local position = root.Position
    local bottom = position.Y - root.Size.Y*.5
    local top = nil
    local visual = actor:FindFirstChild("Visual") or actor
    local customFloor = root.Name == "RootCollider"
    for _, node in ipairs(visual:GetDescendants()) do
        if visiblePart(node, root) then
            local half, frame = node.Size*.5, node.CFrame
            local extent = math.abs(frame.RightVector.Y)*half.X + math.abs(frame.UpVector.Y)*half.Y
                + math.abs(frame.LookVector.Y)*half.Z
            local high = frame.Position.Y+extent
            top = if top then math.max(top, high) else high
            if not customFloor then bottom = math.min(bottom, frame.Position.Y-extent) end
        end
    end
    local height = if top and top>bottom then top-bottom else math.max(4,root.Size.Y*2)
    return height, position.Y-bottom
end

function Sigil.PhaseTimes(seconds)
    -- Reserve exactly 600 ms after circle closure, not a fraction of cast
    -- duration. For shorter casts keep the drawn portion and let cleanup win.
    local spare = seconds - STAR_SECONDS
    local circleEnd = if spare > 0 then math.min(seconds*.38, spare*.57) else seconds*.35
    local starEnd = circleEnd + STAR_SECONDS
    local columnEnd = starEnd + math.min(.9, math.max(0, seconds-starEnd)*.9)
    return circleEnd, starEnd, columnEnd
end

function Sigil.Play(player, actor, seconds, tuning)
    if actor ~= player.Character or type(seconds) ~= "number" or not (seconds>0 and seconds<=3600) then return nil end
    local root = SpatialRoot.Get(player)
    if not root then return nil end

    local forward, right, core, halo, columnOpacity = tuningValues(tuning)
    local circleEnd, starEnd, columnEnd = Sigil.PhaseTimes(seconds)
    local height, below = dimensions(actor, root)
    local radius = math.clamp(height*.51, 2.45, 5)
    local folder = Instance.new("Folder")
    folder.Name = "LocalSweetHomeSigil"
    local ring, star, ringPoints, starPoints = {}, {}, {}, {}
    for i=1,RING_STEPS+1 do ringPoints[i]=point(radius, ((i-1)%RING_STEPS)*2*math.pi/RING_STEPS) end
    for i=1,RING_STEPS do ring[i]=makeLine(folder, "CircleTrace", core, halo) end
    for i=1,6 do starPoints[i]=point(radius*.83, ((i-1)*2%5)*2*math.pi/5) end
    for i=1,5 do star[i]=makeLine(folder, "StarTrace", core, halo) end

    local cylinder = makePart(folder, "GoldenColumn", core)
    cylinder.Shape = Enum.PartType.Cylinder
    local tracer = makePart(folder, "TracePoint", core)
    tracer.Shape = Enum.PartType.Ball
    tracer.Size = Vector3.new(.39,.39,.39)
    local light = Instance.new("PointLight")
    light.Name = "GoldenCastLight"
    light.Color = halo
    light.Brightness = 3.2
    light.Range = 9
    light.Shadows = false
    light.Parent = tracer

    local render
    local stopped = false
    local function stop()
        if stopped then return end
        stopped = true
        if render then render:Disconnect(); render=nil end
        folder:Destroy()
    end

    local began = os.clock()
    local committedRing, committedStar = 0, 0
    local lastOrigin, lastRise
    local nextFrame = began
    local function draw(now)
        local elapsed=math.max(0,now-began)
        if elapsed>=seconds or player.Character~=actor or not actor.Parent or not root.Parent then stop(); return end
        if now < nextFrame then return end
        nextFrame=began+(math.floor(elapsed*30)+1)/30

        local origin = root.Position-Vector3.new(0,below-GROUND_LIFT,0)
        if forward~=0 or right~=0 then origin+=horizontalOffset(root.CFrame,forward,right) end
        local moved = not lastOrigin or (lastOrigin-origin).Magnitude>.02
        if moved then lastOrigin=origin else origin=lastOrigin end
        local cursor
        if committedRing<RING_STEPS or moved then
            committedRing,cursor=path(ring,ringPoints,math.min(1,elapsed/circleEnd),origin,committedRing,moved)
        end
        if elapsed>=circleEnd then
            local starAge = elapsed-circleEnd
            if starAge<INWARD_SECONDS then
                cursor=origin+ringPoints[1]:Lerp(starPoints[1],starAge/INWARD_SECONDS)
            elseif committedStar<#star or moved then
                local completed=if elapsed>=starEnd then 1 else (starAge-INWARD_SECONDS)/(STAR_SECONDS-INWARD_SECONDS)
                committedStar,cursor=path(star,starPoints,completed,origin,committedStar,moved)
            end
        end
        if elapsed<starEnd then
            if cursor then tracer.Position=cursor+Vector3.new(0,.15,0);tracer.Transparency=0 end
        else
            local rise=math.clamp((elapsed-starEnd)/(columnEnd-starEnd),0,1)
            if moved or rise~=lastRise then
                lastRise=rise
                local columnHeight=math.max(.02,.70*height*rise*(2-rise))
                local center = origin+Vector3.new(0,columnHeight*.5,0)
                cylinder.Size=Vector3.new(columnHeight,2*radius,2*radius)
                cylinder.CFrame=CFrame.new(center)*UPRIGHT_CYLINDER
                cylinder.Transparency=1-columnOpacity*math.min(1,rise*5)
                tracer.Transparency=1
                tracer.Position=center
            end
        end
    end
    folder.Parent = workspace
    draw(began)
    if not stopped then render=RunService.PreRender:Connect(function() draw(os.clock()) end) end
    return stop
end

return table.freeze(Sigil)
