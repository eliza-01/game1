-- Serialize and roundtrip through the actual runtime decoder.
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Combat = game:GetService("ServerScriptService"):WaitForChild("Game1Server"):WaitForChild("combat")
local Definitions = require(Combat:WaitForChild("HitboxAssetDefinitions"))
local Codec = {}
local function vector(v) return {v.X, v.Y, v.Z} end
local function encodeBox(box)
    return {kind = box.kind, recordIndex = box.recordIndex, boneName = box.boneName,
        center = vector(box.localCFrame.Position), size = vector(box.size)}
end

local function encodeDefinition(definition)
    local body = {}
    for _, box in ipairs(definition.bodyBoxes) do table.insert(body, encodeBox(box)) end
    return {broadRadius = definition.broadRadius, sourceVertexCount = definition.sourceVertexCount,
        bodyBoxes = body, headBox = definition.headBox and encodeBox(definition.headBox) or nil}
end

function Codec.AuthoringRow(binding, key, definition, componentNames, rawHead)
    assert(RunService:IsStudio() and not RunService:IsRunning(), "hitbox authoring is Studio-only")
    local sig = HttpService:JSONEncode(assert(Definitions.Signature(binding, componentNames), "unpublished or ambiguous mesh/bone identity"))
    local encoded = encodeDefinition(definition)
    -- Test the actual serialized representation through the production decoder.
    local decoded = assert(Definitions.Decode(HttpService:JSONDecode(HttpService:JSONEncode(encoded)), binding), "hitbox roundtrip failed")
    local function compare(a, b)
        assert(a.kind == b.kind and a.recordIndex == b.recordIndex and a.boneName == b.boneName
            and (a.size - b.size).Magnitude <= 0.00001
            and (a.localCFrame.Position - b.localCFrame.Position).Magnitude <= 0.00001,
            "hitbox roundtrip mismatch")
    end
    assert(math.abs(decoded.broadRadius - definition.broadRadius) <= 0.00001 and decoded.sourceVertexCount == definition.sourceVertexCount
        and #decoded.bodyBoxes == #definition.bodyBoxes and (decoded.headBox ~= nil) == (definition.headBox ~= nil),
        "hitbox roundtrip metadata mismatch")
    for i, box in ipairs(definition.bodyBoxes) do compare(box, decoded.bodyBoxes[i]) end
    if definition.headBox then compare(definition.headBox, decoded.headBox) end
    local row = {key = key, signature = sig, definition = encoded}
    if componentNames then
        row.component = {dependencies = componentNames}
        if rawHead then
            row.component.rawHead = {minimum = vector(rawHead.minimum), maximum = vector(rawHead.maximum)}
        end
    end
    return row
end

function Codec.ComponentDependencies(record)
    local names, seen = {}, {}
    for _, vertex in pairs(record.geometry.vertices) do
        for _, influence in ipairs(vertex.influences) do
            if not seen[influence.boneName] then
                seen[influence.boneName] = true
                table.insert(names, influence.boneName)
            end
        end
    end
    table.sort(names)
    return names
end

return table.freeze(Codec)
