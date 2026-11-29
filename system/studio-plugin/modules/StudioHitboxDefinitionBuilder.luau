-- Studio Edit geometry oracle, excluded from the game Rojo tree.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local SkeletonHeadResolver = require(Shared:WaitForChild("combat"):WaitForChild("SkeletonHeadResolver"))
local Combat = game:GetService("ServerScriptService"):WaitForChild("Game1Server"):WaitForChild("combat")
local Bounds = require(Combat:WaitForChild("HitboxBounds"))
local Builder = {}
local BODY_BOX_PADDING = 0.035
local HEAD_BOX_PADDING = 0.015
local BROAD_RADIUS_PADDING = 0.25
local function transformedBoneFrame(bone: Bone): CFrame
    return SkeletonHeadResolver.TransformedBoneFrame(bone)
end

local function scaleVector(value: Vector3, scale: Vector3): Vector3
    return Vector3.new(value.X * scale.X, value.Y * scale.Y, value.Z * scale.Z)
end

local function prepareRecord(record: any)
    local scale = record.scale
    local prepared = {}
    for _, source in pairs(record.geometry.vertices or {}) do
        local scaledPosition = scaleVector(source.position, scale)
        local influences = {}
        for _, influence in ipairs(source.influences or {}) do
            local bindCFrame = influence.bindCFrame
            local scaledBindFrame = CFrame.new(scaleVector(bindCFrame.Position, scale)) * bindCFrame.Rotation
            table.insert(influences, {
                boneName = influence.boneName,
                relative = scaledBindFrame:PointToObjectSpace(scaledPosition),
                weight = influence.weight,
            })
        end
        table.insert(prepared, {
            bindLocal = scaledPosition,
            influences = influences,
        })
    end
    return prepared
end

local function boneForInfluence(binding: any, record: any, boneName: string): Bone?
    return record.bonesByName[boneName] or binding.bonesByName[boneName]
end

local function vertexWorldPosition(binding: any, record: any, source: any): (Vector3?, string?)
    if #source.influences == 0 then
        return record.meshPart.CFrame:PointToWorldSpace(source.bindLocal), nil
    end

    local position = Vector3.zero
    for _, influence in ipairs(source.influences) do
        local bone = boneForInfluence(binding, record, influence.boneName)
        if not bone or not bone.Parent then
            return nil, ("mesh bone %s is missing from runtime rig"):format(tostring(influence.boneName))
        end
        position += transformedBoneFrame(bone):PointToWorldSpace(influence.relative) * influence.weight
    end
    return position, nil
end

local function strongestInfluence(source: any): any?
    local strongest = nil
    local strongestWeight = -1
    for _, influence in ipairs(source.influences or {}) do
        if influence.weight > strongestWeight then
            strongest = influence
            strongestWeight = influence.weight
        end
    end
    return strongest
end

local function buildDefinition(binding: any): (any?, string?, any?)
    local basis = binding.root.CFrame
    local headBone = binding.headBone
    local headParentBone = binding.headParentBone
    local hasHead = headBone ~= nil and headParentBone ~= nil
    local headFrame = if headBone then transformedBoneFrame(headBone) else nil
    local headCutoffY = math.huge
    if hasHead then
        headCutoffY = basis:PointToObjectSpace(transformedBoneFrame(headParentBone :: Bone).Position).Y
    end

    local broadRadius = 0
    local headBounds = Bounds.New()
    local bodyGroups = {}
    local totalVertices = 0

    for recordIndex, record in ipairs(binding.records) do
        for _, source in ipairs(prepareRecord(record)) do
            local worldPosition, positionError = vertexWorldPosition(binding, record, source)
            if not worldPosition then
                return nil, positionError
            end
            totalVertices += 1
            local bodyLocal = basis:PointToObjectSpace(worldPosition)
            broadRadius = math.max(broadRadius, (worldPosition - binding.root.Position).Magnitude)

            if hasHead and bodyLocal.Y >= headCutoffY then
                Bounds.Grow(headBounds, (headFrame :: CFrame):PointToObjectSpace(worldPosition))
            else
                local strongest = strongestInfluence(source)
                local groupKey = nil
                local group = nil
                local anchorFrame = nil
                if strongest then
                    local bone = boneForInfluence(binding, record, strongest.boneName)
                    if not bone or not bone.Parent then
                        return nil, ("dominant mesh bone %s is missing from runtime rig"):format(tostring(strongest.boneName))
                    end
                    groupKey = ("bone:%d:%s"):format(recordIndex, strongest.boneName)
                    group = bodyGroups[groupKey]
                    if not group then
                        group = {
                            kind = "bone",
                            recordIndex = recordIndex,
                            boneName = strongest.boneName,
                            bounds = Bounds.New(),
                        }
                        bodyGroups[groupKey] = group
                    end
                    anchorFrame = transformedBoneFrame(bone)
                else
                    groupKey = ("mesh:%d"):format(recordIndex)
                    group = bodyGroups[groupKey]
                    if not group then
                        group = {
                            kind = "mesh",
                            recordIndex = recordIndex,
                            bounds = Bounds.New(),
                        }
                        bodyGroups[groupKey] = group
                    end
                    anchorFrame = record.meshPart.CFrame
                end
                Bounds.Grow(group.bounds, (anchorFrame :: CFrame):PointToObjectSpace(worldPosition))
            end
        end
    end

    if totalVertices <= 0 then
        return nil, "visual mesh contains no render vertices"
    end

    local bodyBoxes = {}
    local groupKeys = {}
    for key in pairs(bodyGroups) do
        table.insert(groupKeys, key)
    end
    table.sort(groupKeys)
    for _, key in ipairs(groupKeys) do
        local group = bodyGroups[key]
        local localCFrame, size = Bounds.Box(group.bounds, BODY_BOX_PADDING)
        if localCFrame and size then
            table.insert(bodyBoxes, {
                kind = group.kind,
                recordIndex = group.recordIndex,
                boneName = group.boneName,
                localCFrame = localCFrame,
                size = size,
            })
        end
    end

    local headBox = nil
    if hasHead and headBounds.count > 0 then
        local localCFrame, size = Bounds.Box(headBounds, HEAD_BOX_PADDING)
        if localCFrame and size then
            headBox = {
                kind = "head",
                boneName = headBone.Name,
                localCFrame = localCFrame,
                size = size,
            }
        end
    end

    if #bodyBoxes == 0 and not headBox then
        return nil, "mesh bounds produced no combat hitboxes"
    end

    return {
        broadRadius = broadRadius + BROAD_RADIUS_PADDING,
        bodyBoxes = bodyBoxes,
        headBox = headBox,
        sourceVertexCount = totalVertices,
    }, nil, if headBounds.count > 0 then headBounds else nil
end

function Builder.Build(binding)
    assert(RunService:IsStudio() and not RunService:IsRunning(), "Studio Edit required")
    return buildDefinition(binding)
end
return table.freeze(Builder)
