-- Detached Studio Edit authoring only. Never registers combat targets.
local RunService = game:GetService("RunService")
local Capture = {}
local function prepare(entity, visual, character)
    assert(RunService:IsStudio() and not RunService:IsRunning() and entity.Parent == nil, "detached Studio Edit required")
    local root = entity:FindFirstChild("RootCollider")
    assert(root and root:IsA("BasePart"), "missing authoring collider")
    local Combat = game:GetService("ServerScriptService"):WaitForChild("Game1Server"):WaitForChild("combat")
    local Binding = require(Combat:WaitForChild("HitboxBinding"))
    local Merge = require(Combat:WaitForChild("HitboxComponentMerge"))
    local Definitions = require(Combat:WaitForChild("HitboxAssetDefinitions"))
    local Geometry = require(script.Parent.StudioHitboxMeshGeometryCache)
    local Builder = require(script.Parent.StudioHitboxDefinitionBuilder)
    local Codec = require(script.Parent.StudioHitboxAssetCodec)
    local function key(single) return "component|" .. Binding.AssetKey(single) end
    local function compareBox(a,b)
        assert(a.kind == b.kind and a.recordIndex == b.recordIndex and a.boneName == b.boneName
            and (a.localCFrame.Position - b.localCFrame.Position).Magnitude <= 0.00001
            and (a.size - b.size).Magnitude <= 0.00001, "component oracle box mismatch")
    end

    local function captureComponents(binding, oracle)
        assert(Definitions.Signature(binding), "unpublished or ambiguous character assembly")
        local rows, definitions = {}, {}
        for index, record in ipairs(binding.records) do
            local single = Definitions.ComponentBinding(binding, index)
            local definition, reason, rawHead = Builder.Build(single)
            assert(definition, reason or "component oracle failed")
            definition.rawHead = rawHead
            table.insert(definitions, definition)
            table.insert(rows, Codec.AuthoringRow(single, key(single), definition,
                Codec.ComponentDependencies(record), rawHead))
        end
        local merged = Merge.Components(binding, definitions)
        assert(#merged.bodyBoxes == #oracle.bodyBoxes and merged.sourceVertexCount == oracle.sourceVertexCount
            and math.abs(merged.broadRadius - oracle.broadRadius) <= 0.00001
            and (merged.headBox ~= nil) == (oracle.headBox ~= nil), "component oracle metadata mismatch")
        for i, box in ipairs(merged.bodyBoxes) do compareBox(box, oracle.bodyBoxes[i]) end
        if merged.headBox then compareBox(merged.headBox, oracle.headBox) end
        return rows
    end

    local binding = Binding.Build(entity, visual, root)
    assert(#binding.records > 0, "missing authoring meshes")
    local acquired = {}
    local ok, result = xpcall(function()
        for _, record in ipairs(binding.records) do
            local geometry = Geometry.Read(record.meshPart)
            table.insert(acquired, geometry)
            assert(geometry.state == "ready", "mesh unavailable: " .. tostring(geometry.error))
            record.geometry = geometry
        end
        local definition, reason = Builder.Build(binding)
        assert(definition, reason or "hitbox oracle failed")
        if character then return captureComponents(binding, definition) end
        return Codec.AuthoringRow(binding, Binding.AssetKey(binding), definition)
    end, debug.traceback)
    for _, geometry in ipairs(acquired) do Geometry.Release(geometry) end
    for _, record in ipairs(binding.records) do record.geometry = nil end
    if not ok then error(result) end
    return result
end
function Capture.CaptureAsset(entity, visual)
    return prepare(entity, visual, false)
end
function Capture.CaptureCharacterComponents(entity, visual)
    assert(entity:GetAttribute("CharacterArchetype"), "missing character identity")
    return prepare(entity, visual, true)
end
return table.freeze(Capture)
