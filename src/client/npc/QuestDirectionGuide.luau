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
local connection: RBXScriptConnection?
local trail: any

function Guide.Stop()
    if connection then connection:Disconnect(); connection = nil end
    if trail then trail.Destroy(); trail = nil end
end

function Guide.Start(target: Vector3, points: {Vector3}?)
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
        if delta.Magnitude <= 5 then Guide.Stop(); return end
        local entry, connector = start, 0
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
            entry = Geometry.Sample(path,offset)
            connector = if connected then (entry-start).Magnitude else 0
        end
        local length = if path then connector + path.length - offset else delta.Magnitude
        local shift = (now - began) * 7 % SPACING
        for i = 1, ARROWS do
            local distance = (i - 1) * SPACING + shift + 2
            if distance >= length then markers.Hide(i); continue end
            local point, direction
            if path and distance >= connector then
                point, direction = Geometry.Sample(path, offset+distance-connector)
            else
                direction = if path then (entry-start).Unit else delta.Unit
                point = start + direction * distance
            end
            local groundPoint, normal = ground(point, character, now)
            if not groundPoint or not normal then markers.Hide(i); continue end
            local joinFade = if path then math.clamp((now-joinedAt)/0.28, 0, 1) else 1
            local endFade = math.clamp((math.min(length, ARROWS*SPACING+2)-distance)/6, 0, 1)
            local startFade = math.clamp((distance-2)/SPACING, 0, 1)
            markers.Draw(i, groundPoint, normal, direction, math.min(startFade, endFade) * joinFade)
        end
    end)
end

return table.freeze(Guide)
