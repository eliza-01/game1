-- Server-only woodcutting. One observed node per authored tree; no Workspace
-- rescan, per-frame work, client hit request or per-tree script.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Shared = RS:WaitForChild("Game1Shared")
local Profile = require(Shared:WaitForChild("gathering"):WaitForChild("GatheringProfile"))
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local World = Shared:WaitForChild("world")
local Grid = require(World:WaitForChild("SpatialEnvelopeGrid"))
local Geometry = require(World:WaitForChild("SocketVolumeGeometry"))
local Environment = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("EnvironmentAssetService"))
local Inventory = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("ItemInventoryService"))
local NodeState = require(script.Parent:WaitForChild("GatheringState"))
local ContactAudio = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("CombatContactEvents"))
local Service = {}
local byModel = {}
local index = Grid.new(24)
local started = false

local function restore(node)
    if not node.hidden then return end
    for part, values in pairs(node.hidden) do
        if part.Parent then
            part.Transparency = values[1]
            part.CanCollide = values[2]
            part.CanTouch = values[3]
            part.CanQuery = values[4]
        end
    end
    node.hidden = nil
end
local function remove(model)
    local node = byModel[model]
    if not node then return end
    index:Remove(node)
    restore(node)
    if node.timer then task.cancel(node.timer) end
    model:SetAttribute("Game1GatheringProgress", nil)
    model:SetAttribute("Game1GatheringDepleted", nil)
    byModel[model] = nil
end
local function observe(model, definition)
    remove(model)
    if not definition or definition.slug ~= Profile.AssetSlug then return end
    if model:GetAttribute("Game1GatheringDisabled") == true then return end
    local mesh = model:FindFirstChild(Profile.AssetSlug, true)
    if not mesh or not mesh:IsA("MeshPart") then
        warn("[game1][gathering] missing tree mesh: " .. model:GetFullName()); return
    end
    -- Derive narrow trunk volume from the *placed* mesh, independent of its
    -- no-collision foliage. The first tree is a single combined mesh. This
    -- conservative lower-centre approximation needs native visual acceptance.
    local cf, size = model:GetBoundingBox()
    local x, y, z = cf.RightVector, cf.UpVector, cf.LookVector
    local worldX = math.abs(x.X)*size.X + math.abs(y.X)*size.Y + math.abs(z.X)*size.Z
    local worldY = math.abs(x.Y)*size.X + math.abs(y.Y)*size.Y + math.abs(z.Y)*size.Z
    local worldZ = math.abs(x.Z)*size.X + math.abs(y.Z)*size.Y + math.abs(z.Z)*size.Z
    local width = math.clamp(math.min(worldX, worldZ) * 0.18, 0.35, 3)
    local height = math.max(0.5, worldY * 0.45)
    local node = {model=model, mesh=mesh, frame=CFrame.new(cf.Position + Vector3.new(0, -worldY/2 + height/2, 0)),
        size=Vector3.new(width, height, width), state=NodeState.Create(Profile.HitsToDeplete, Profile.RewardQuantity)}
    byModel[model] = node
    model:SetAttribute("Game1GatheringProgress", 0)
    model:SetAttribute("Game1GatheringDepleted", false)
    index:SetBounds(node, Geometry.BoundsXZ(node.frame,node.size))
end
local function deplete(node)
    index:Remove(node)
    node.hidden = {}
    for _, part in ipairs(node.model:GetDescendants()) do
        if part:IsA("BasePart") then
            node.hidden[part] = {part.Transparency, part.CanCollide, part.CanTouch, part.CanQuery}
            part.Transparency, part.CanCollide, part.CanTouch, part.CanQuery = 1, false, false, false
        end
    end
    node.model:SetAttribute("Game1GatheringDepleted", true)
    -- One cancellable deadline per actually depleted node, no idle scheduler.
    node.timer = task.delay(Profile.RespawnSeconds, function()
        node.timer = nil
        if byModel[node.model] ~= node then return end
        restore(node)
        node.state.Reset()
        node.model:SetAttribute("Game1GatheringProgress", 0)
        node.model:SetAttribute("Game1GatheringDepleted", false)
        index:SetBounds(node, Geometry.BoundsXZ(node.frame,node.size))
    end)
end
function Service.Start()
    if started then return end
    local item = Catalog.Get(Profile.RewardItemId)
    assert(item and item.slug == "wood" and item.kind == "material", "Wood template missing")
    Environment.Observe(observe)
    started = true
end
function Service.TryHit(player, character, root, reach, arcAngle, facing)
    if not started or index.count == 0 or player.Character ~= character
        or character:GetAttribute("EquippedWeaponType") ~= Profile.RequiredTool
        or character:GetAttribute("Game1GameplayTestOwner") ~= nil
        or player:GetAttribute("Game1GameplayTestActive") == true then return false end
    local weapon = Balance.Weapon(tostring(character:GetAttribute("EquippedWeaponBalanceId") or ""))
    if not weapon or weapon.type ~= Profile.RequiredTool then return false end
    reach = math.min(reach, Profile.ReachStuds)
    local direction = Vector3.new(facing.X, 0, facing.Z)
    if direction.Magnitude < 0.01 then return false end
    local half = math.rad(math.min(arcAngle, 180) * 0.5)
    local origin = root.Position
    local nearby = index:QueryRadius(origin.X, origin.Z, reach)
    if not next(nearby) then return false end
    for _, fraction in ipairs({0, -0.5, 0.5, -1, 1}) do
        local ray = CFrame.fromAxisAngle(Vector3.yAxis, half * fraction):VectorToWorldSpace(direction.Unit)
        local node, distance = nil, reach
        for candidate in pairs(nearby) do
            if not candidate.hidden and candidate.model.Parent then
                local entry = Geometry.RayEntry(candidate.frame, candidate.size, origin, ray)
                if entry and entry <= reach and (not node or entry < distance
                    or (entry == distance and candidate.model:GetFullName() < node.model:GetFullName())) then
                    node, distance = candidate, entry
                end
            end
        end
        if node then
            local position = origin + ray * distance
            -- Do not harvest through a wall/door. Exclude target itself so an
            -- authored collidable trunk can still be harvested.
            local obstruction = RaycastParams.new()
            obstruction.FilterType = Enum.RaycastFilterType.Exclude
            obstruction.FilterDescendantsInstances = {character, node.model}
            obstruction.RespectCanCollide = true
            obstruction.IgnoreWater = true
            if distance < 1e-5 or not Workspace:Raycast(origin, position-origin, obstruction) then
                local accepted, depleted, progress = node.state.Hit(player, weapon.gatheringPower,
                    function(owner) return owner.Parent == Players end,
                    function(awards) return Inventory.GrantBatch(Profile.RewardItemId, awards) end)
                if not accepted then return false end
                node.model:SetAttribute("Game1GatheringProgress", progress)
                if depleted then deplete(node) end
                ContactAudio.World({part=node.mesh, position=position, material=node.mesh.Material})
                return true
            end
        end
    end
    return false
end
return table.freeze(Service)
