-- Independent server-side position check for combat/death. Never accepts a
-- client Swimming attribute or a client-selected surface.
local Workspace = game:GetService("Workspace")
local Options = require(script.Parent.Parent:WaitForChild("GameOptions"))
local Index = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("WaterSwimIndex"))
local CharacterConfig = require(script.Parent:WaitForChild("CharacterConfig"))
local Policy = require(script.Parent:WaitForChild("SurfaceSwimmingPolicy"))
local settings = Options.PlayerSwimmingSettings()
local Contact = {}
local params

-- Returns a verified surface height, or nil. The player server policy and
-- remote audio observation share the same water/floor test.
local function surfaceAt(character, nav, offset)
    local feetY = nav.Position.Y - offset
    local lowDepth = math.min(0,settings.idleImmersionStuds,settings.moveImmersionStuds)
    local highDepth = math.max(Policy.ShoreImmersion,settings.idleImmersionStuds,settings.moveImmersionStuds)
    local level = Index.HeightAt(nav.Position, feetY+(if lowDepth < 0 then lowDepth-Policy.EntryDepthSlack else Policy.EntryTolerance), feetY+highDepth+Policy.EntryDepthSlack)
    if not level then return nil end
    -- Only water candidates incur a ray. The actual collidable floor, rather
    -- than the streamed client sensor, decides shallow water on the server.
    local bottom = level-Policy.ShoreImmersion+Policy.ShoreTolerance
    local length = nav.Position.Y-bottom
    if length <= 0 then return level end
    if not params then
        params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.RespectCanCollide = true
        params.IgnoreWater = true
    end
    params.FilterDescendantsInstances = {character}
    params.CollisionGroup = nav.CollisionGroup
    local hit = Workspace:Raycast(nav.Position, Vector3.new(0,-length,0), params)
    if hit and hit.Normal.Y > 0.35 and Policy.IsShallow(level,hit.Position.Y,Policy.ShoreImmersion) then return nil end
    return level
end

function Contact.IsSwimming(character)
    if not settings.enabled or not character then return false end
    local nav = character:FindFirstChild("NavigationRoot")
    if not nav or not nav:IsA("BasePart") then return false end
    local offset = tonumber(character:GetAttribute("NavigationCenterOffset")) or CharacterConfig.NavigationCenterOffset
    return surfaceAt(character,nav,offset) ~= nil
end

-- Only for client presentation of nearby remote actors. NPCs/monsters
-- have a Humanoid navigation root, not the player-specific offset.
function Contact.AudioSurface(character, root)
    if not settings.enabled or not root or not root:IsA("BasePart") then return nil end
    if root.Name == "NavigationRoot" then
        local offset = tonumber(character:GetAttribute("NavigationCenterOffset")) or CharacterConfig.NavigationCenterOffset
        return surfaceAt(character,root,offset)
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return nil end
    return surfaceAt(character,root,root.Size.Y*.5+humanoid.HipHeight)
end

return Contact
