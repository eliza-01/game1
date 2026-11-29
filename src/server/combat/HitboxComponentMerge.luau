-- Union of precomputed component boxes; never reads source geometry.
local Bounds = require(script.Parent:WaitForChild("HitboxBounds"))
local Merge = {}
local HEAD_BOX_PADDING = 0.015
function Merge.Components(binding, components)
    local result = {bodyBoxes = {}, broadRadius = 0, sourceVertexCount = 0}
    local head = Bounds.New()
    for i, component in ipairs(components) do
        result.broadRadius = math.max(result.broadRadius, component.broadRadius)
        result.sourceVertexCount += component.sourceVertexCount
        for _, box in ipairs(component.bodyBoxes) do
            local copy = table.clone(box)
            copy.recordIndex = i
            table.insert(result.bodyBoxes, copy)
        end
        if component.rawHead then
            Bounds.Grow(head, component.rawHead.minimum)
            Bounds.Grow(head, component.rawHead.maximum)
        end
    end
    -- Preserve the exact oracle's lexicographic order, including index 10+.
    local function key(box)
        if box.kind == "bone" then return ("bone:%d:%s"):format(box.recordIndex, box.boneName) end
        return ("mesh:%d"):format(box.recordIndex)
    end
    table.sort(result.bodyBoxes, function(a,b) return key(a) < key(b) end)
    if head.count > 0 then
        assert(binding.headBone and binding.headParentBone, "missing component head anchor")
        local localCFrame, size = Bounds.Box(head, HEAD_BOX_PADDING)
        result.headBox = {kind = "head", boneName = binding.headBone.Name, localCFrame = localCFrame, size = size}
    end
    return result
end

return table.freeze(Merge)
