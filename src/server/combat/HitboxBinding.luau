-- Assembly identity and bone bindings; no vertex reads. Shared by runtime and Studio Edit.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local SkeletonHeadResolver = require(Shared:WaitForChild("combat"):WaitForChild("SkeletonHeadResolver"))
local Binding = {}
function Binding.MeshKey(meshPart: MeshPart): string
    local meshId = tostring(meshPart.MeshId or "")
    assert(string.match(meshId, "^rbxassetid://%d+$"), "unpublished mesh: " .. meshPart:GetFullName())
    return meshId
end

function Binding.MeshScale(meshPart: MeshPart): Vector3
    local meshSize = meshPart.MeshSize
    assert(typeof(meshSize) == "Vector3", "missing mesh size: " .. meshPart:GetFullName())
    -- A zero source axis is a planar mesh: preserve the v2 convention of
    -- unit scale on that axis (there is no extent to scale).
    return Vector3.new(
        if math.abs(meshSize.X) > 1e-6 then meshPart.Size.X / meshSize.X else 1,
        if math.abs(meshSize.Y) > 1e-6 then meshPart.Size.Y / meshSize.Y else 1,
        if math.abs(meshSize.Z) > 1e-6 then meshPart.Size.Z / meshSize.Z else 1
    )
end

function Binding.AssetKey(binding: any): string
    local chunks = {}
    for index, record in ipairs(binding.records) do
        local scale = record.scale
        table.insert(chunks, string.format(
            "%d:%s:%s:%.6f,%.6f,%.6f",
            index,
            record.path,
            record.geometryKey,
            scale.X,
            scale.Y,
            scale.Z
        ))
    end
    local headName = binding.headBone and binding.headBone.Name or ""
    local parentName = binding.headParentBone and binding.headParentBone.Name or ""
    local identity = tostring(
        binding.entity:GetAttribute("MonsterSlug")
        or binding.entity:GetAttribute("NpcSlug")
        or binding.entity:GetAttribute("CharacterArchetype")
        or binding.visual.Name
    )
    table.insert(chunks, string.format("identity:%s|head:%s|parent:%s", identity, headName, parentName))
    return table.concat(chunks, "|")
end

local function relativePath(instance: Instance, root: Instance): string
    local names = {}
    local cursor: Instance? = instance
    while cursor and cursor ~= root do
        table.insert(names, 1, cursor.Name)
        cursor = cursor.Parent
    end
    return table.concat(names, "/")
end

local function runtimeBones(container: Instance): { [string]: Bone }
    local result = {}
    for _, descendant in ipairs(container:GetDescendants()) do
        if descendant:IsA("Bone") and result[descendant.Name] == nil then
            result[descendant.Name] = descendant
        end
    end
    return result
end

local function meshPartsForVisual(visual: Model): { MeshPart }
    local result = {}
    for _, descendant in ipairs(visual:GetDescendants()) do
        if descendant:IsA("MeshPart")
            and descendant.Name ~= "RootCollider"
            and descendant.Name ~= "NavigationRoot"
            and descendant.Name ~= "GroundSensorPart"
        then
            table.insert(result, descendant)
        end
    end
    table.sort(result, function(left, right)
        return relativePath(left, visual) < relativePath(right, visual)
    end)
    return result
end

function Binding.Build(entity: Model, visual: Model, root: BasePart)
    local resolved = SkeletonHeadResolver.Resolve(visual)
    local records = {}
    for _, meshPart in ipairs(meshPartsForVisual(visual)) do
        table.insert(records, {
            meshPart = meshPart,
            path = relativePath(meshPart, visual),
            geometryKey = Binding.MeshKey(meshPart),
            scale = Binding.MeshScale(meshPart),
            bonesByName = runtimeBones(meshPart),
        })
    end

    return {
        entity = entity,
        visual = visual,
        root = root,
        records = records,
        bonesByName = runtimeBones(visual),
        headBone = resolved.headBone,
        headParentBone = resolved.headParentBone,
    }

end

return table.freeze(Binding)
