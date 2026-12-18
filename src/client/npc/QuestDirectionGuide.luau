--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Geometry = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("world"):WaitForChild("QuestRouteGeometry"))
local Ground = require(script.Parent:WaitForChild("QuestGroundSurface"))
local ChevronTrail = require(script.Parent:WaitForChild("QuestChevronTrail"))
local Guide = {}
local ARROWS = 18
local SPACING = 4
local FLOW_SPEED = 7
local FIRST_DISTANCE = 2
local ON_ROUTE_RADIUS = 2.5
local TRIM_LOOKAHEAD = 64
local connection: RBXScriptConnection?
local trail: any

function Guide.Stop()
    if connection then connection:Disconnect(); connection = nil end
    if trail then trail.Destroy(); trail = nil end
end

function Guide.Start(target: Vector3, points: {Vector3}?, requiresInteraction: boolean?)
    Guide.Stop()
    local player = Players.LocalPlayer
    local markers = ChevronTrail.Create(ARROWS)
    trail = markers
    local ground = Ground.Create()
    local began = os.clock()
    local path = if points and #points >= 2 then Geometry.Index(points) else nil
    if path and path.length <= 0 then path = nil end
    local nextJoin, joinedAt = 0, began
    local offset, connected = 0, false
    local phaseLength: number? = nil
    local params = RaycastParams.new()
    params.RespectCanCollide = true
    params.FilterType = Enum.RaycastFilterType.Exclude
    connection = RunService.PreRender:Connect(function()
        local character = player.Character
        local root = character and character:FindFirstChild("RootCollider")
        if not character or not root or not root:IsA("BasePart")
            or character:GetAttribute("LifeState") ~= "Alive" then
            for i = 1, ARROWS do markers.Hide(i) end
            return
        end
        local start = root.Position - Vector3.yAxis * (root.Size.Y * 0.5 - 0.65)
        local now = os.clock()
        local finish = if path and points then points[#points] else target
        local delta = finish - start
        if not requiresInteraction and delta.Magnitude <= 5 then Guide.Stop(); return end
        local entry, connector, visibleOffset = start, 0, offset
        if path then
            if now >= nextJoin then
                params.FilterDescendantsInstances = {character}
                local nextOffset, nextConnected = Geometry.Join(path, start, function(a, b)
                    return (b-a).Magnitude < 0.1
                        or not workspace:Spherecast(a + Vector3.yAxis * 0.65, 0.32, b-a, params)
                end)
                if math.abs(nextOffset-offset) > 2 or nextConnected ~= connected then joinedAt = now end
                offset, connected, nextJoin = nextOffset, nextConnected, now+2
            end
            visibleOffset = offset
            entry = Geometry.Sample(path, offset)
            connector = if connected then (entry - start).Magnitude else 0
            if connector > FIRST_DISTANCE then
                local ahead = Geometry.VisibleOffset(path, offset, start, TRIM_LOOKAHEAD, ON_ROUTE_RADIUS)
                if ahead > offset + FIRST_DISTANCE then
                    visibleOffset, connector = ahead, 0
                end
            end
        end
        local length = if path then connector + path.length - visibleOffset else delta.Magnitude
        -- Measure the moving lattice from the destination, not the player.
        -- Rejoining a path or changing the connector only clips its visible
        -- portion; neither changes the phase in the fixed suffix of the route.
        local anchorLength = phaseLength or length
        phaseLength = anchorLength
        local shift = ((now - began) * FLOW_SPEED + length - anchorLength) % SPACING
        for i = 1, ARROWS do
            local distance = (i - 1) * SPACING + shift + FIRST_DISTANCE
            if distance >= length then markers.Hide(i); continue end
            local point, direction
            if path and distance >= connector then
                point, direction = Geometry.Sample(path, visibleOffset + distance - connector)
            else
                direction = if path then (entry-start).Unit else delta.Unit
                point = start + direction * distance
            end
            local groundPoint, normal = ground(point, character, now)
            if not groundPoint or not normal then markers.Hide(i); continue end
            local joinFade = if path then math.clamp((now-joinedAt)/0.28, 0, 1) else 1
            local endFade = math.clamp((math.min(length, ARROWS*SPACING+FIRST_DISTANCE)-distance)/6, 0, 1)
            local startFade = math.clamp((distance-FIRST_DISTANCE)/SPACING, 0, 1)
            markers.Draw(i, groundPoint, normal, direction, math.min(startFade, endFade) * joinFade)
        end
    end)
end

return table.freeze(Guide)
