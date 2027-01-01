-- Local cosmetic shield response: no server replication, no remote or damage authority.
-- A four-ring lattice of 61 cells, only one short-lived burst at a time.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Grid = require(script.Parent:WaitForChild("BoundaryHexGrid"))
local Controller = {}
local TAG = "Game1WorldBoundaryForceField"
local RADIUS, GAP, RINGS = 0.72, 0.065, 4
local TILE_LAYOUT = Grid.Build(RINGS, RADIUS, GAP)
local RING_STEP, FADE, HOLD = 0.065, 0.45, 0.09
local LIFETIME = RINGS * RING_STEP + FADE + HOLD + 0.06
local MAX_DISTANCE = 85
local panels = {}
local pool = {}
local active = false
local started = false
local folder
local sampleElapsed = 0
local lastRoot, lastPosition
local lastImpact = -math.huge

local function getFolder()
    if folder and folder.Parent then return folder end
    folder = Instance.new("Folder")
    folder.Name = "Game1LocalBoundaryHexes"
    folder.Parent = Workspace
    return folder
end

local function makePlate()
    local p = Instance.new("Part")
    p.Name = "ShieldHexPlate"
    p.Anchored = true
    p.CanCollide = false
    p.CanQuery = false
    p.CanTouch = false
    p.CastShadow = false
    p.Material = Enum.Material.Neon
    p.Color = Color3.fromRGB(73, 219, 255)
    p.Size = Vector3.new(math.sqrt(3)*RADIUS, RADIUS, 0.045)
    p.Transparency = 1
    return p
end

local function rootPart()
    local player = Players.LocalPlayer
    local character = player and player.Character
    local root = character and (character:FindFirstChild("RootCollider")
        or character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("NavigationRoot"))
    return if root and root:IsA("BasePart") then root else nil
end

function Controller.Impact(panel, worldPosition)
    if not panel or not panel:IsA("BasePart") or not panel:IsDescendantOf(Workspace)
        or not CollectionService:HasTag(panel, TAG) or typeof(worldPosition) ~= "Vector3" then return false end
    local camera = Workspace.CurrentCamera
    local now = os.clock()
    if not camera or (camera.CFrame.Position-worldPosition).Magnitude > MAX_DISTANCE
        or active or now-lastImpact < 0.6 then return true end
    active = true
    lastImpact = now
    local localHit = panel.CFrame:PointToObjectSpace(worldPosition)
    local toward = panel.CFrame:PointToObjectSpace(camera.CFrame.Position)
    local side = if toward.Z >= 0 then 1 else -1
    local x = math.clamp(localHit.X, -panel.Size.X/2, panel.Size.X/2)
    local y = math.clamp(localHit.Y, -panel.Size.Y/2, panel.Size.Y/2)
    local plane = panel.CFrame * CFrame.new(x, y, side * (panel.Size.Z/2 + 0.11))
    local byRing = {}
    local parent = getFolder()
    for i, tile in ipairs(TILE_LAYOUT) do
        local group = byRing[tile.ring]
        if not group then group = {};byRing[tile.ring] = group end
        for j = 1, 3 do
            local index = (i-1)*3+j
            local plate = pool[index]
            if not plate then plate = makePlate();pool[index] = plate end
            plate.Transparency = 1
            plate.CFrame = plane * CFrame.new(tile.x, tile.y, side*j*0.003)
                * CFrame.Angles(0, 0, (j-1)*math.pi/3)
            table.insert(group, plate)
        end
    end
    -- Five scheduled ring starts; no render loop or continuously visible geometry.
    for ring = 0, RINGS do
        local plates = byRing[ring]
        task.delay(ring*RING_STEP, function()
            if not parent.Parent then return end
            for _, p in ipairs(plates) do
                p.Parent = parent
                p.Transparency = 0.08 + 0.04*ring
                TweenService:Create(p, TweenInfo.new(FADE, Enum.EasingStyle.Quad,
                    Enum.EasingDirection.Out, 0, false, HOLD), {Transparency = 1}):Play()
            end
        end)
    end
    task.delay(LIFETIME, function()
        for _, p in ipairs(pool) do p.Transparency = 1;p.Parent = nil end
        active = false
    end)
    return true
end

local function sample(dt)
    sampleElapsed += dt
    if sampleElapsed < 0.10 then return end
    sampleElapsed = 0
    local root = rootPart()
    if root ~= lastRoot then lastRoot = root;lastPosition = root and root.Position;return end
    if not root then return end
    local position = root.Position
    local previous = lastPosition
    lastPosition = position
    if not previous or active then return end
    local moved = (position-previous).Magnitude
    if moved < 0.07 or moved > 15 then return end
    local closest, contact, best = nil, nil, math.huge
    local radius = math.max(root.Size.X, root.Size.Z)/2
    for panel in pairs(panels) do
        if panel.Parent and panel:IsDescendantOf(Workspace)
            and (panel.Position-position).Magnitude <= panel.Size.Magnitude/2 + radius + 3 then
            local current = panel.CFrame:PointToObjectSpace(position)
            local before = panel.CFrame:PointToObjectSpace(previous)
            local distance = math.abs(current.Z)-panel.Size.Z/2
            if math.abs(current.X) <= panel.Size.X/2+radius
                and math.abs(current.Y) <= panel.Size.Y/2+root.Size.Y/2
                and distance <= radius+0.3 and math.abs(before.Z)-math.abs(current.Z) > 0.05
                and distance < best then
                best, closest = distance, panel
                contact = panel.CFrame:PointToWorldSpace(Vector3.new(
                    math.clamp(current.X,-panel.Size.X/2,panel.Size.X/2),
                    math.clamp(current.Y,-panel.Size.Y/2,panel.Size.Y/2), 0))
            end
        end
    end
    if closest and contact then Controller.Impact(closest,contact) end
end

function Controller.Start()
    if started then return end
    started = true
    local function add(panel) if panel:IsA("BasePart") then panels[panel] = true end end
    for _, panel in ipairs(CollectionService:GetTagged(TAG)) do add(panel) end
    CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
    CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(panel) panels[panel] = nil end)
    RunService.Heartbeat:Connect(sample)
end
return table.freeze(Controller)
