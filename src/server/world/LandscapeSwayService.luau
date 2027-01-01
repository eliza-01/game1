local SystemFolders = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("world"):WaitForChild("WorkspaceSystemFolders"))
-- Server-authoritative impact notifications and a future weather event entrypoint.
-- No moving assemblies, physics simulation or ongoing Workspace polling.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Service = {}
local started = false
local remote: RemoteEvent? = nil
local recent: {[Model]: number} = setmetatable({}, {__mode = "k"})
local RADIUS = 160
local ROOT = "Game1LandscapeDecor"
local Index = require(script.Parent.Parent.actor:WaitForChild("PlayerSpatialIndex"))
local Root = require(script.Parent.Parent.actor:WaitForChild("ActorTargetRoot"))
local Profile = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("gathering"):WaitForChild("GatheringProfile"))
local random = Random.new()

local function targetFor(part: Instance?): Model?
    local current = part
    while current and current ~= Workspace do
        if current:IsA("Model") and current:GetAttribute("LandscapeAuthoringTool") == "Game1LandscapePainter"
            and current:GetAttribute("LandscapeSwayEnabled") == true
            and current:GetAttribute("LandscapeTetherEnabled") == true then
            return current
        end
        current = current.Parent
    end
    return nil
end

-- Indexed recipients for gathering; the existing pendulum path is unchanged.
local function publishGathering(model, contact, direction)
    if not remote then return end
    for _, player in ipairs(Index.Query(contact, RADIUS)) do
        local root = Root.Get(player.Character)
        if root and (root.Position - contact).Magnitude <= RADIUS then
            remote:FireClient(player, "gathering-impact", model, direction)
        end
    end
end

function Service.OreImpact(contact, color, direction)
    if not remote then return end
    for _,player in ipairs(Index.Query(contact,RADIUS)) do
        local root=Root.Get(player.Character)
        if root and (root.Position-contact).Magnitude<=RADIUS then remote:FireClient(player,"ore-impact",contact,color,direction) end
    end
end

function Service.GatheringImpact(model, contact, direction)
    if not remote or Profile.ImpactDegrees <= 0 or not model.Parent then return end
    -- One server-selected variation shared by all observing clients.
    local spread = math.rad(Profile.ImpactSpreadDegrees)
    local offset = spread > 0 and random:NextNumber(-spread, spread) or 0
    local varied = CFrame.fromAxisAngle(Vector3.yAxis, offset):VectorToWorldSpace(direction)
    publishGathering(model, contact, varied)
end

function Service.Impact(part: Instance?, contact: Vector3, direction: Vector3)
    local model = targetFor(part)
    if not model or typeof(contact) ~= "Vector3" or typeof(direction) ~= "Vector3" or direction.Magnitude < 0.01 then return end
    local now = os.clock()
    if now - (recent[model] or -100) < 0.18 then return end
    recent[model] = now
    if not remote then return end
    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        local root = character and (character:FindFirstChild("RootCollider")
            or character:FindFirstChild("HumanoidRootPart")
            or character:FindFirstChild("NavigationRoot"))
        if root and root:IsA("BasePart") and (root.Position - contact).Magnitude <= RADIUS then
            remote:FireClient(player, "impact", model, direction.Unit)
        end
    end
end

-- M358: server sector contact without weapon volume or client box transforms.
-- Sway proxies are immutable authoring output and queried with a bounded radius.
function Service.MeleeArc(root: BasePart, reach: number, arcAngle: number, facingDirection: Vector3?)
    if not remote or not root or not root.Parent then return end
    local decor = SystemFolders.Find(Workspace, ROOT)
    if not decor then return end
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = {decor}
    params.MaxParts = 24
    local chosen = facingDirection or root.CFrame.LookVector
    local forward = Vector3.new(chosen.X, 0, chosen.Z)
    if forward.Magnitude <= 1e-6 then return end
    local threshold = math.cos(math.rad(math.clamp(arcAngle, 1, 360)) * 0.5)
    for _, part in ipairs(Workspace:GetPartBoundsInRadius(root.Position, reach, params)) do
        if part.Name == "LandscapeSwayTarget" and part:GetAttribute("Game1LandscapeSwayTarget") == true then
            local delta = part.Position - root.Position
            local horizontal = Vector3.new(delta.X, 0, delta.Z)
            if horizontal.Magnitude < 0.01 or arcAngle >= 360
                or horizontal.Unit:Dot(forward.Unit) >= threshold then
                Service.Impact(part, part.Position, if delta.Magnitude > 0.01 then delta else forward)
            end
        end
    end
end

-- Weather system integration: call LandscapeSwayService.Wind(strength, seconds).
-- M797: client Environment → Events plays the configured approved Common group.
function Service.Wind(strength: number, seconds: number)
    if not remote then return end
    if type(strength) ~= "number" or strength ~= strength or type(seconds) ~= "number" or seconds ~= seconds then return end
    remote:FireAllClients("wind", math.clamp(strength, 0, 1), math.clamp(seconds, 0, 30))
end

function Service.Start()
    if started then return end
    started = true
    local folder = ReplicatedStorage:FindFirstChild("Game1Remotes")
    if not folder then folder = Instance.new("Folder"); folder.Name = "Game1Remotes"; folder.Parent = ReplicatedStorage end
    local existing = folder:FindFirstChild("LandscapeSwayEvent")
    if existing and not existing:IsA("RemoteEvent") then error("LandscapeSwayEvent must be RemoteEvent") end
    remote = existing or Instance.new("RemoteEvent")
    remote.Name = "LandscapeSwayEvent"
    remote.Parent = folder
end

return table.freeze(Service)
