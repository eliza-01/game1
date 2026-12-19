--!strict
-- One horizontal compass arrow, using the original route chevron artwork.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Mode = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("world"):WaitForChild("QuestRouteMode"))
local Chevron = require(script.Parent:WaitForChild("QuestChevronTrail"))
local Guide = {}
local ORBIT_RADIUS, BOB_DISTANCE, BOB_PERIOD = 4.3, 0.45, 1.15
local NEAR_RADIUS = 5
local connection: RBXScriptConnection?
local markers: any
local legacy: any
local destination: Vector3?
local distanceArrival = false

local function finite(n: number): boolean
    return n == n and math.abs(n) ~= math.huge
end

function Guide.Stop()
    if connection then connection:Disconnect(); connection = nil end
    if markers then markers.Destroy(); markers = nil end
    if legacy then legacy.Stop(); legacy = nil end
    destination = nil
end

function Guide.Start(target: Vector3, points: {Vector3}?, requiresInteraction: boolean?, legacyRoute: boolean?)
    if not finite(target.X) or not finite(target.Y) or not finite(target.Z) then Guide.Stop(); return end
    if legacyRoute and Mode.LegacyTrailEnabled then
        Guide.Stop()
        legacy = require(script.Parent:WaitForChild("QuestLegacyTrail"))
        legacy.Start(target,points,requiresInteraction)
        return
    end
    if legacy then Guide.Stop() end
    destination = target
    distanceArrival = requiresInteraction == false
    if connection then return end
    markers = Chevron.Create(1)
    local player = Players.LocalPlayer
    local began = os.clock()
    connection = RunService.PreRender:Connect(function()
        local character = player.Character
        local root = character and character:FindFirstChild("RootCollider")
        local finish = destination
        if not character or not root or not root:IsA("BasePart") or not finish
            or player:GetAttribute("CharacterCreationPending") == true
            or character:GetAttribute("LifeState") ~= "Alive" then
            markers.Hide(1)
            return
        end
        local position = root.Position
        local x,z = finish.X - position.X,finish.Z - position.Z
        local distance = x*x + z*z
        if distance <= NEAR_RADIUS * NEAR_RADIUS then
            if distanceArrival and math.abs(finish.Y-position.Y) <= NEAR_RADIUS then Guide.Stop()
            else markers.Hide(1) end
            return
        end
        local inverse = 1 / math.sqrt(distance)
        local bearing = Vector3.new(x * inverse,0,z * inverse)
        local radius = ORBIT_RADIUS + BOB_DISTANCE * math.sin((os.clock()-began) * (2*math.pi/BOB_PERIOD))
        local floor = position.Y - root.Size.Y * 0.5 + 0.65
        local point = Vector3.new(position.X+bearing.X*radius,floor,position.Z+bearing.Z*radius)
        markers.Draw(1,point,Vector3.yAxis,bearing,1)
    end)
end

return table.freeze(Guide)
