-- Server checks the character navigation volume against collidable geometry.
local Workspace = game:GetService("Workspace")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("character"):WaitForChild("CharacterConfig"))
local Clearance = {}

local function supportAt(character, feet, above, depth)
    local ray = RaycastParams.new()
    ray.FilterType = Enum.RaycastFilterType.Exclude
    ray.FilterDescendantsInstances = {character}
    ray.RespectCanCollide = true
    local hit = Workspace:Raycast(feet + Vector3.new(0,above,0), Vector3.new(0,-depth,0), ray)
    return if hit and hit.Normal.Y >= 0.7 then hit else nil
end

local function preciseClear(frame, params)
    -- Bounded candidate meshes can surround a perfectly free arrival point.
    -- Query only their actual collision volume; never exempt the house or its colliders.
    local probe = Instance.new("Part")
    probe.Name = "Game1DestinationClearanceProbe"
    probe.Anchored = true
    probe.CanCollide = false
    probe.CanTouch = false
    probe.CanQuery = false
    probe.CastShadow = false
    probe.Archivable = false
    probe.Transparency = 1
    probe.Size = Config.NavigationRootSize
    probe.CFrame = frame
    probe.Parent = Workspace
    local ok, parts = pcall(Workspace.GetPartsInPart, Workspace, probe, params)
    probe:Destroy()
    if not ok then return false end
    for _, part in parts do
        if part.CanCollide then return false end
    end
    return true
end

local function volumeClear(character, frame, confirmGeometry)
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    params.RespectCanCollide = true
    local boxFrame = frame * CFrame.new(0,Config.NavigationCenterOffset-Config.RootAnchorOffset,0)
    for _, part in Workspace:GetPartBoundsInBox(boxFrame, Config.NavigationRootSize, params) do
        if part.CanCollide then return confirmGeometry and preciseClear(boxFrame, params) end
    end
    return true
end

function Clearance.IsClear(character, frame, allowAirborne)
    if not allowAirborne then
        local feet = frame.Position - Vector3.new(0,Config.RootAnchorOffset,0)
        local support = supportAt(character, feet, 0.5, 1.5)
        if not support or math.abs(support.Position.Y-feet.Y)>0.5 then return false end
    end
    return volumeClear(character, frame, false)
end

function Clearance.ResolveLand(character, frame)
    -- Preserve the authored socket X/Z and heading. A tilted placement can put
    -- its origin below the terrain; lift only within the navigation step height.
    local feet = frame.Position - Vector3.new(0,Config.RootAnchorOffset,0)
    local limit = Config.NavigationHipHeight
    local above = limit + 0.05
    local support = supportAt(character, feet, above, above + limit)
    if not support or support.Material == Enum.Material.Water
        or (support.Instance ~= Workspace.Terrain and not support.Instance.Anchored) then
        return nil, "destination_blocked"
    end
    local correction = support.Position.Y - feet.Y
    if math.abs(correction) > limit then return nil, "destination_blocked" end
    local grounded = frame + Vector3.new(0,correction,0)
    if not volumeClear(character, grounded, true) then return nil, "destination_blocked" end
    return grounded
end
return table.freeze(Clearance)
