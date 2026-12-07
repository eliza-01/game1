-- Independent server-side position check for combat/death. Never accepts a
-- client Swimming attribute or a client-selected surface.
local Workspace = game:GetService("Workspace")
local Options = require(script.Parent.Parent:WaitForChild("GameOptions"))
local Index = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("WaterSwimIndex"))
local CharacterConfig = require(script.Parent:WaitForChild("CharacterConfig"))
local Policy = require(script.Parent:WaitForChild("SurfaceSwimmingPolicy"))
local settings = Options.PlayerSwimmingSettings()
local Contact = {}

function Contact.IsSwimming(character)
    if not settings.enabled or not character then return false end
    local nav = character:FindFirstChild("NavigationRoot")
    if not nav or not nav:IsA("BasePart") then return false end
    local offset = tonumber(character:GetAttribute("NavigationCenterOffset")) or CharacterConfig.NavigationCenterOffset
    local feetY = nav.Position.Y - offset
    local lowDepth = math.min(0,settings.idleImmersionStuds,settings.moveImmersionStuds)
    local highDepth = math.max(Policy.ShoreImmersion,settings.idleImmersionStuds,settings.moveImmersionStuds)
    local level = Index.HeightAt(nav.Position, feetY+(if lowDepth < 0 then lowDepth-Policy.EntryDepthSlack else Policy.EntryTolerance), feetY+highDepth+Policy.EntryDepthSlack)
    if not level then return false end
    -- Only water candidates incur a ray. The actual collidable floor, rather
    -- than the streamed client sensor, decides shallow water on the server.
    local bottom = level-Policy.ShoreImmersion+Policy.ShoreTolerance
    local length = nav.Position.Y-bottom
    if length <= 0 then return true end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    params.CollisionGroup = nav.CollisionGroup
    params.RespectCanCollide = true
    params.IgnoreWater = true
    local hit = Workspace:Raycast(nav.Position, Vector3.new(0,-length,0), params)
    return not (hit and hit.Normal.Y > 0.35 and Policy.IsShallow(level,hit.Position.Y,Policy.ShoreImmersion))
end

return Contact
