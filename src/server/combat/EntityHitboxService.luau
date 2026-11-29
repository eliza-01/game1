local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local HitboxBinding = require(script.Parent:WaitForChild("HitboxBinding"))
local HitboxAssetDefinitions = require(script.Parent:WaitForChild("HitboxAssetDefinitions"))
local CharacterHitboxComponents = require(script.Parent:WaitForChild("CharacterHitboxComponents"))
local HitboxSpatialQueries = require(script.Parent:WaitForChild("HitboxSpatialQueries"))
local HitboxRuntimeFrames = require(script.Parent:WaitForChild("HitboxRuntimeFrames"))

local EntityHitboxService = {}
local started = false
local frameSerial = 0
local NativePartSpatialIndex = require(Shared:WaitForChild("world"):WaitForChild("NativePartSpatialIndex"))
local index = NativePartSpatialIndex.new(Workspace)

local DEBUG_FOLDER_NAME = "CombatHitboxDebugData"

local function resolveRuntimeBox(binding: any, definitionBox: any): (any?, string?)
    local anchor = nil
    if definitionBox.kind == "head" then
        anchor = binding.headBone
    elseif definitionBox.kind == "bone" then
        local record = binding.records[definitionBox.recordIndex]
        anchor = record and (record.bonesByName[definitionBox.boneName] or binding.bonesByName[definitionBox.boneName]) or nil
    elseif definitionBox.kind == "mesh" then
        local record = binding.records[definitionBox.recordIndex]
        anchor = record and record.meshPart or nil
    end
    if not anchor or not anchor.Parent then
        return nil, ("cannot resolve hitbox anchor %s"):format(tostring(definitionBox.boneName or definitionBox.kind))
    end
    return {
        anchor = anchor,
        localCFrame = definitionBox.localCFrame,
        size = definitionBox.size,
    }, nil
end

local function publishDebugData(binding: any)
    if not RunService:IsStudio() then
        return
    end
    local previous = binding.entity:FindFirstChild(DEBUG_FOLDER_NAME)
    if previous then
        previous:Destroy()
    end

    local folder = Instance.new("Folder")
    folder.Name = DEBUG_FOLDER_NAME
    folder.Parent = binding.entity

    local function addRecord(name: string, zone: string, box: any)
        local item = Instance.new("Folder")
        item.Name = name
        item:SetAttribute("Zone", zone)
        item:SetAttribute("LocalCFrame", box.localCFrame)
        item:SetAttribute("Size", box.size)
        local anchor = Instance.new("ObjectValue")
        anchor.Name = "Anchor"
        anchor.Value = box.anchor
        anchor.Parent = item
        item.Parent = folder
    end

    if binding.headBox then
        addRecord("Head", "head", binding.headBox)
    end
    for index, box in ipairs(binding.bodyBoxes) do
        addRecord(("Body%03d"):format(index), "body", box)
    end
end

local function applyDefinition(binding: any, definition: any): (boolean, string?)
    local bodyBoxes = {}
    for _, definitionBox in ipairs(definition.bodyBoxes or {}) do
        local runtimeBox, runtimeError = resolveRuntimeBox(binding, definitionBox)
        if not runtimeBox then
            return false, runtimeError
        end
        table.insert(bodyBoxes, runtimeBox)
    end

    local headBox = nil
    if definition.headBox then
        local runtimeHead, runtimeError = resolveRuntimeBox(binding, definition.headBox)
        if not runtimeHead then
            return false, runtimeError
        end
        headBox = runtimeHead
    end

    binding.definition = definition
    binding.bodyBoxes = bodyBoxes
    binding.headBox = headBox
    binding.worldFrameSerial = -1
    binding.worldHeadCFrame = nil
    binding.worldBodyCFrames = {}
    publishDebugData(binding)
    return true, nil
end

local function clearAttributes(entity: Model)
    entity:SetAttribute("CombatHitboxError", nil)
    entity:SetAttribute("CombatHitboxMode", nil)
    entity:SetAttribute("CombatHitboxCount", nil)
    entity:SetAttribute("CombatHeadBoneName", nil)
    entity:SetAttribute("CombatTargetGeometry", nil)
    entity:SetAttribute("CombatHitboxDefinitionSource", nil)
end

function EntityHitboxService.Detach(entity: Model)
    index:Remove(entity)
    CollectionService:RemoveTag(entity, "Game1CombatHitbox")
    local debugFolder = entity:FindFirstChild(DEBUG_FOLDER_NAME)
    if debugFolder then
        debugFolder:Destroy()
    end
    clearAttributes(entity)
end

local function unavailable(entity, reason)
    entity:SetAttribute("Damageable", false)
    entity:SetAttribute("CombatHitboxMode", "unavailable")
    entity:SetAttribute("CombatHitboxCount", 0)
    entity:SetAttribute("CombatHitboxError", reason)
    warn(('[game1][combat-hitbox] %s: %s; capture hitboxes in Studio Edit'):format(entity:GetFullName(), reason))
    return { count = 0, headBoneName = "", hasHead = false, error = reason }
end

function EntityHitboxService.Attach(entity: Model, visual: Model): any
    EntityHitboxService.Detach(entity)
    local root = entity:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") then
        return unavailable(entity, "missing RootCollider")
    end
    local ok, binding = pcall(HitboxBinding.Build, entity, visual, root)
    if not ok then return unavailable(entity, tostring(binding)) end
    if #binding.records == 0 then return unavailable(entity, "missing visual MeshPart") end

    local definition, buildError
    local source
    local key = HitboxBinding.AssetKey(binding)
    if entity:GetAttribute("CharacterArchetype") then
        source = "component_asset"
        definition, buildError = CharacterHitboxComponents.Lookup(binding)
    else
        source = "asset"
        definition, buildError = HitboxAssetDefinitions.Lookup(binding, key, HitboxAssetDefinitions.Signature(binding))
    end
    if not definition then
        return unavailable(entity, "missing or incompatible authored hitboxes: " .. tostring(buildError))
    end
    local applied, applyError = applyDefinition(binding, definition)
    if not applied then return unavailable(entity, "authored definition could not bind: " .. tostring(applyError)) end

    if #binding.bodyBoxes == 0 and not binding.headBox then
        return unavailable(entity, "authored definition is empty")
    end
    binding.mode = "precomputed_bone_boxes"
    index:Register(entity, root, definition.broadRadius, binding)
    CollectionService:AddTag(entity, "Game1CombatHitbox")
    local count = #binding.bodyBoxes + (if binding.headBox then 1 else 0)
    entity:SetAttribute("CombatHitboxDefinitionSource", source)
    entity:SetAttribute("CombatHitboxMode", binding.mode)
    entity:SetAttribute("CombatHitboxCount", count)
    entity:SetAttribute("CombatHeadBoneName", binding.headBone and binding.headBone.Name or "")
    entity:SetAttribute("CombatTargetGeometry", "precomputed_mesh_bounds")

    return {
        count = count,
        headBoneName = binding.headBone and binding.headBone.Name or "",
        hasHead = binding.headBox ~= nil,
    }
end

function EntityHitboxService.QueryDamageablesInBox(
    exclude: Model?,
    boxCFrame: CFrame,
    boxSize: Vector3,
    excludedTargets: { [Model]: boolean }?
): { any }
    local results = {}
    local originPosition = nil
    if exclude then
        local root = exclude:FindFirstChild("RootCollider")
        if root and root:IsA("BasePart") then
            originPosition = root.Position
        end
    end

    for _, binding in ipairs(index:QueryBox(boxCFrame, boxSize)) do
        local entity = binding.entity
        if entity ~= exclude
            and (not excludedTargets or excludedTargets[entity] ~= true)
            and entity.Parent ~= nil
            and binding.visual.Parent ~= nil
            and entity:GetAttribute("Damageable") == true
        then
            local hit = HitboxSpatialQueries.BoxContact(binding, boxCFrame, boxSize, originPosition, frameSerial)
            if hit then
                table.insert(results, {
                    model = entity,
                    hit = hit,
                    mode = binding.mode,
                })
            end
        end
    end
    return results
end


-- M358: queries exactly the existing authored monster/NPC hitboxes.
-- Broad sphere keeps far entities cheap; the pure geometry module handles actual
-- sector vs OBB overlap (including large targets whose center is outside reach).
function EntityHitboxService.QueryDamageablesInArc(
    exclude: Model?, origin: Vector3, facing: Vector3,
    reach: number, angle: number, minY: number, maxY: number, geometry: any
): {any}
    local results = {}
    for _, binding in ipairs(index:QueryRadius(origin, reach)) do
        local entity = binding.entity
        if entity ~= exclude and entity.Parent and binding.visual.Parent
            and entity:GetAttribute("Damageable") == true then
            -- Squared distance is a conservative broadphase: no sqrt, no
            -- bone transform work for entities beyond this attack's reach.
            local delta = binding.root.Position - origin
            local broadReach = reach + binding.definition.broadRadius
            if delta:Dot(delta) <= broadReach * broadReach then
                HitboxRuntimeFrames.Refresh(binding, frameSerial)
                local point = nil
                for index, box in ipairs(binding.bodyBoxes) do
                    local frame = binding.worldBodyCFrames[index]
                    if frame then
                        point = geometry.Contact(frame, box.size, origin, facing, reach, angle, minY, maxY)
                        if point then break end
                    end
                end
                if not point and binding.headBox and binding.worldHeadCFrame then
                    point = geometry.Contact(binding.worldHeadCFrame, binding.headBox.size,
                        origin, facing, reach, angle, minY, maxY)
                end
                if point then
                    table.insert(results, {model=entity, hit={hitPosition=point, geometryRole="body"}, mode="melee_arc"})
                end
            end
        end
    end
    return results
end


function EntityHitboxService.RaycastAimRegions(
    exclude: Model?,
    rayOrigin: Vector3,
    rayDirection: Vector3,
    maxDistance: number,
    projectilePrecision: boolean?
): any?
    if typeof(rayOrigin) ~= "Vector3" or typeof(rayDirection) ~= "Vector3" then
        return nil
    end
    local distanceLimit = math.max(0, tonumber(maxDistance) or 0)
    local magnitude = rayDirection.Magnitude
    if distanceLimit <= 0 or magnitude <= 1e-6 then
        return nil
    end
    local direction = rayDirection / magnitude

    local best = nil
    local bestDistance = math.huge
    for _, binding in ipairs(index:QueryRay(rayOrigin, direction, distanceLimit)) do
        local entity = binding.entity
        if entity ~= exclude
            and entity.Parent ~= nil
            and binding.visual.Parent ~= nil
            and entity:GetAttribute("Damageable") == true
        then
            local hit = if projectilePrecision
                then HitboxSpatialQueries.AimContact(binding, rayOrigin, direction, distanceLimit, frameSerial, true)
                else HitboxSpatialQueries.AimContact(binding, rayOrigin, direction, distanceLimit, frameSerial)
            if hit and hit.distance < bestDistance then
                bestDistance = hit.distance
                best = {
                    model = entity,
                    zone = hit.zone,
                    boneName = hit.boneName,
                    hitPosition = hit.hitPosition,
                    distance = hit.distance,
                    mode = binding.mode,
                }
            end
        end
    end
    return best
end

function EntityHitboxService.Start()
    if started then
        return
    end
    started = true
    RunService.Heartbeat:Connect(function()
        frameSerial += 1
    end)
    print("[game1][combat-hitbox] precomputed bone-local mesh bounds ready")
end

return table.freeze(EntityHitboxService)
