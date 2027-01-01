-- Server-only woodcutting. One observed node per authored tree; no Workspace
-- rescan, per-frame work, client hit request or per-tree script.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Game1Shared")
local Profile = require(Shared:WaitForChild("gathering"):WaitForChild("GatheringProfile"))
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Catalog = require(Shared:WaitForChild("items"):WaitForChild("ItemCatalog"))
local World = Shared:WaitForChild("world")
local Grid = require(World:WaitForChild("SpatialEnvelopeGrid"))
local Geometry = require(World:WaitForChild("SocketVolumeGeometry"))
local Arc = require(Shared:WaitForChild("combat"):WaitForChild("MeleeArcGeometry"))
local MeleeTargetQuery = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("MeleeTargetQuery"))
local Environment = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("EnvironmentAssetService"))
local Inventory = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("ItemInventoryService"))
local Sway = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LandscapeSwayService"))
local NodeState = require(script.Parent:WaitForChild("GatheringState"))
local Fall = require(script.Parent:WaitForChild("TreeFallPresentation"))
local ContactAudio = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("CombatContactEvents"))
local Service = {}
local byModel = {}
local index = Grid.new(24)
local started = false
local Ore = require(script.Parent:WaitForChild("OreGatheringService"))

local function restore(node)
    if not node.hidden then return end
    if node.fallCancel then node.fallCancel(); node.fallCancel = nil end
    if node.startPivot then
        if node.model.Parent then node.model:PivotTo(node.startPivot) end
        node.startPivot = nil
    end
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
    model:SetAttribute("Game1GatheringHP", nil)
    model:SetAttribute("Game1GatheringMaxHP", nil)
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
    -- Full visual mesh OBB: no inferred trunk, physical Part or collider dependency.
    -- This registration has one combined visual mesh; rig_carrier/colliders are excluded.
    local node = {model=model, mesh=mesh, frame=mesh.CFrame, size=mesh.Size,
        state=NodeState.Create(Profile.ResourceHP, Profile.RewardQuantity)}
    byModel[model] = node
    model:SetAttribute("Game1GatheringHP", Profile.ResourceHP)
    model:SetAttribute("Game1GatheringMaxHP", Profile.ResourceHP)
    model:SetAttribute("Game1GatheringDepleted", false)
    index:SetBounds(node, Geometry.BoundsXZ(node.frame,node.size))
end
local function deplete(node, direction)
    index:Remove(node)
    node.startPivot = node.model:GetPivot()
    node.hidden = {}
    for _, part in ipairs(node.model:GetDescendants()) do
        if part:IsA("BasePart") then
            node.hidden[part] = {part.Transparency, part.CanCollide, part.CanTouch, part.CanQuery}
            -- Immediately disable physical/query contacts but keep the tree visible.
            part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
        end
    end
    node.model:SetAttribute("Game1GatheringDepleted", true)
    local function finished()
        node.fallCancel = nil
        if byModel[node.model] ~= node then return end
        for part in pairs(node.hidden) do
            if part.Parent then part.Transparency = 1 end
        end
        -- Respawn is the time spent absent, after the fall and sink.
        node.timer = task.delay(Profile.RespawnSeconds, function()
            node.timer = nil
            if byModel[node.model] ~= node then return end
            restore(node)
            node.state.Reset()
            node.model:SetAttribute("Game1GatheringHP", Profile.ResourceHP)
            node.model:SetAttribute("Game1GatheringDepleted", false)
            index:SetBounds(node, Geometry.BoundsXZ(node.frame,node.size))
        end)
    end
    node.fallCancel = Fall.Begin(node.model, node.mesh, direction, finished)
end
function Service.Start()
    if started then return end
    local item = Catalog.Get(Profile.RewardItemId)
    assert(item and item.slug == "wood" and item.kind == "material", "Wood template missing")
    Environment.Observe(observe)
    Ore.Start()
    started = true
end
function Service.TryHit(player, character, root, reach, arcAngle, padding, facing)
    if started and tostring(character:GetAttribute("EquippedWeaponType") or "") == "" then
        return Ore.TryHit(player, character, root, reach, arcAngle, padding, facing)
    end
    if not started or index.count == 0 or player.Character ~= character
        or character:GetAttribute("EquippedWeaponType") ~= Profile.RequiredTool
        or character:GetAttribute("Game1GameplayTestOwner") ~= nil
        or player:GetAttribute("Game1GameplayTestActive") == true then return false end
    local weapon = Balance.Weapon(tostring(character:GetAttribute("EquippedWeaponBalanceId") or ""))
    if not weapon or weapon.type ~= Profile.RequiredTool then return false end
    local direction = Vector3.new(facing.X, 0, facing.Z)
    if direction.Magnitude < 0.01 then return false end
    local origin = root.Position
    local nearby = index:QueryRadius(origin.X, origin.Z, reach)
    if not next(nearby) then return false end
    local minY, maxY = MeleeTargetQuery.Height(root, padding)
    local node, position, bestDistance = nil, nil, math.huge
    local obstruction = RaycastParams.new()
    obstruction.FilterType = Enum.RaycastFilterType.Exclude
    obstruction.FilterDescendantsInstances = {character}
    obstruction.RespectCanCollide = true
    obstruction.IgnoreWater = false
    for candidate in pairs(nearby) do
        if not candidate.hidden and candidate.model.Parent then
            -- Identical sector, weapon reach and vertical envelope as actor melee.
            local contact = Arc.Contact(candidate.frame, candidate.size, origin, facing, reach, arcAngle, minY, maxY)
            if contact then
                local dx, dz = contact.X-origin.X, contact.Z-origin.Z
                local distance = dx*dx + dz*dz
                if (not node or distance < bestDistance or (distance == bestDistance
                    and candidate.model:GetFullName() < node.model:GetFullName()))
                    and MeleeTargetQuery.IsUnobstructed(character, candidate.model, root, contact, obstruction) then
                    node, position, bestDistance = candidate, contact, distance
                end
            end
        end
    end
    if not node then return false end
    local accepted, depleted, progress = node.state.Hit(player, weapon.gatheringPower,
        function(owner) return owner.Parent == Players end,
        function(awards) return Inventory.GrantBatch(Profile.RewardItemId, awards) end)
    if not accepted then return false end
    node.model:SetAttribute("Game1GatheringHP", Profile.ResourceHP - progress)
    if depleted then
        local away = node.frame.Position - origin
        away = Vector3.new(away.X, 0, away.Z)
        if away.Magnitude < 0.01 then away = direction end
        deplete(node, away.Unit)
    elseif Profile.ImpactDegrees > 0 then
        local impactDirection = Vector3.new(position.X-origin.X, 0, position.Z-origin.Z)
        if impactDirection.Magnitude < 0.01 then impactDirection = direction end
        Sway.GatheringImpact(node.model, position, impactDirection.Unit)
    end
    ContactAudio.World({part=node.mesh, position=position, material=node.mesh.Material}, Profile.RequiredTool)
    return true
end
return table.freeze(Service)
