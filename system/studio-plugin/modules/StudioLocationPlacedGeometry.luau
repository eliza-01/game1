local Carrier = require(script.Parent.StudioLocationRigCarrier)
-- Location-only geometry placement policy, shared by row Sync and Place Registry.
-- The transaction itself belongs to StudioManagedRigSwap (also used by Estate).
-- Preserve manual per-part Size/CFrame on simple, unrigged published revisions;
-- preserve proven uniform visual scale for a single-visual carrier rig;
-- fail closed for ambiguous multipart/skinned geometry instead of losing edits.
local History = require(script.Parent.StudioPublishedMeshHistory)
local Physics = require(script.Parent.StudioMeshPhysicsCore)
local Geometry = {}

local function visuals(model: Model): {MeshPart}
    local result = {}
    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant:IsA("MeshPart") and not Carrier.IsCarrier(descendant) and not Physics.IsCollider(descendant.Name)
            and descendant:GetAttribute("Game1DecoPhysicsOnly") ~= true then
            table.insert(result, descendant)
        end
    end
    return result
end

local function simple(model: Model): boolean
    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant:IsA("Bone") or descendant:IsA("JointInstance")
            or descendant:IsA("Constraint") or descendant:IsA("WrapLayer")
            or descendant:IsA("WrapTarget") or descendant:IsA("Attachment") then
            return false
        end
    end
    return true
end

local function validRatio(value: number): boolean
    return value == value and value >= 0.001 and value <= 1000
end

local function sameSize(a: Vector3, b: Vector3): boolean
    return (a - b).Magnitude < 0.025
end

local function sameFrame(a: CFrame, b: CFrame): boolean
    return (a.Position - b.Position).Magnitude <= 0.025
        and a.LookVector:Dot(b.LookVector) >= 0.9999
        and a.UpVector:Dot(b.UpVector) >= 0.9999
end

local function uniformRatio(target: Vector3, source: Vector3): number?
    local ratio = Vector3.new(target.X / source.X, target.Y / source.Y, target.Z / source.Z)
    if not validRatio(ratio.X) or not validRatio(ratio.Y) or not validRatio(ratio.Z) then
        return nil
    end
    local average = (ratio.X + ratio.Y + ratio.Z) / 3
    local tolerance = math.max(0.001, average * 0.002)
    if math.abs(ratio.X - average) > tolerance
        or math.abs(ratio.Y - average) > tolerance
        or math.abs(ratio.Z - average) > tolerance then
        return nil
    end
    return average
end

local function sameRatio(a: number, b: number): boolean
    return math.abs(a - b) <= math.max(0.001, math.max(a, b) * 0.002)
end

local function alignUniformStage(stage: Model, placed: Model, source: MeshPart,
    target: MeshPart, newScale: number, expectedSize: Vector3): BasePart
    stage:ScaleTo(stage:GetScale() * newScale)
    local transform = target.CFrame * source.CFrame:Inverse()
    stage:PivotTo(transform * stage:GetPivot())
    source.PivotOffset = target.PivotOffset
    for _, part in ipairs(stage:GetDescendants()) do
        if part:IsA("BasePart") then part.Anchored = target.Anchored end
    end
    if not sameSize(source.Size, expectedSize) or not sameFrame(source.CFrame, target.CFrame)
        or not sameFrame(source:GetPivot(), target:GetPivot()) then
        error("не удалось сохранить uniform Scale/CFrame/PivotOffset rig; Place не изменён")
    end
    if placed.PrimaryPart == target then stage.PrimaryPart = source end
    return source
end

local function alignSingleVisualRig(stage: Model, placed: Model,
    oldVisual: MeshPart, source: MeshPart, target: MeshPart): BasePart?
    -- Legacy size-preserving policy, unchanged when both publications agree.
    local oldScale = uniformRatio(target.Size, oldVisual.Size)
    local newScale = uniformRatio(target.Size, source.Size)
    if oldScale == nil or newScale == nil then return nil end
    local scaleAgreement = math.max(0.001, oldScale * 0.002)
    if math.abs(oldScale - newScale) > scaleAgreement then return nil end
    return alignUniformStage(stage, placed, source, target, newScale, target.Size)
end

local function singleCarrier(model: Model, visual: MeshPart, published: boolean): MeshPart?
    local carrier = nil
    for _, item in ipairs(model:GetDescendants()) do
        if item:IsA("MeshPart") and item ~= visual then
            if carrier or not Carrier.IsCarrier(item) then return nil end
            carrier = item
        elseif published and item:IsA("BasePart") and item ~= visual then
            -- No additional published physical geometry in this narrow policy.
            return nil
        end
    end
    return carrier
end

local function alignResizedCarrierRig(stage: Model, previous: Model, placed: Model,
    oldVisual: MeshPart, source: MeshPart, target: MeshPart): BasePart?
    -- M768: the historical hierarchy and IDs have already been verified by
    -- the caller. A lone visible mesh can have a uniform Size override while
    -- the invisible carrier still follows the root Model scale. A different
    -- new FBX shape cannot be fitted to the old bounds without distorting it.
    local oldCarrier = singleCarrier(previous, oldVisual, true)
    local placedCarrier = singleCarrier(placed, target, false)
    local newCarrier = singleCarrier(stage, source, true)
    if not oldCarrier or not placedCarrier or not newCarrier then return nil end
    if History.Id(oldVisual.MeshId) == "" or History.Id(oldVisual.MeshId) ~= History.Id(target.MeshId)
        or History.Id(oldCarrier.MeshId) == "" or History.Id(oldCarrier.MeshId) ~= History.Id(placedCarrier.MeshId)
        or History.Id(oldVisual.MeshId) == History.Id(oldCarrier.MeshId) then return nil end
    local visualRatio = uniformRatio(target.Size, oldVisual.Size)
    local carrierRatio = uniformRatio(placedCarrier.Size, oldCarrier.Size)
    local rootRatio = placed:GetScale() / previous:GetScale()
    if not visualRatio or not carrierRatio or not validRatio(rootRatio)
        or sameRatio(visualRatio, rootRatio) then return nil end
    -- Accept only the native root-scaled carrier, or a carrier that already
    -- follows the effective visual scale after an earlier whole-rig Sync.
    -- Never infer a scale from the tiny carrier's absolute size tolerance.
    if not sameRatio(carrierRatio, rootRatio) and not sameRatio(carrierRatio, visualRatio) then return nil end
    local effectiveScale = previous:GetScale() * visualRatio
    local newScale = effectiveScale / stage:GetScale()
    if not validRatio(effectiveScale) or not validRatio(newScale) then return nil end
    local expectedSize = source.Size * newScale
    local carrierSize = newCarrier.Size
    local carrierAnchored = placedCarrier.Anchored
    local anchor = alignUniformStage(stage, placed, source, target, newScale, expectedSize)
    newCarrier.Anchored = carrierAnchored
    local actualCarrierRatio = uniformRatio(newCarrier.Size, carrierSize)
    local actualVisualRatio = uniformRatio(source.Size, expectedSize)
    if not actualCarrierRatio or not sameRatio(actualCarrierRatio, newScale)
        or not actualVisualRatio or not sameRatio(actualVisualRatio, 1) then
        error("uniform carrier rig scale was not applied; Place не изменён")
    end
    return anchor
end

local function verifyMultipart(previous: Model, placed: Model)
    -- In a nontrivial rig, ScaleTo only tracks Model scale, not manual Size
    -- modifications. Refuse the update if any part's real size differs.
    local expected, actual = {}, {}
    for _, group in ipairs({{previous, expected}, {placed, actual}}) do
        for _, part in ipairs(group[1]:GetDescendants()) do
            if part:IsA("MeshPart") then
                local mid = History.Id(part.MeshId)
                group[2][mid] = group[2][mid] or {}
                table.insert(group[2][mid], part.Size)
            end
        end
    end
    local function sortSizes(list: {Vector3})
        table.sort(list, function(a, b)
            if a.X ~= b.X then return a.X < b.X end
            if a.Y ~= b.Y then return a.Y < b.Y end
            return a.Z < b.Z
        end)
    end
    for meshId, sizes in pairs(expected) do
        local placedSizes = actual[meshId]
        if not placedSizes or #placedSizes ~= #sizes then
            error("разный состав исторического rig; Place не изменён")
        end
        sortSizes(sizes)
        sortSizes(placedSizes)
        for index, size in ipairs(sizes) do
            if not sameSize(size, placedSizes[index]) then
                error("ручной Size в многомешевом/скелетном rig: требуется отдельная миграция; Place не изменён")
            end
        end
    end
end

-- Called only after published Mesh IDs and the whole outgoing child hierarchy
-- have been verified against the immutable prior publication.
-- Returns the validated primary anchor of the incoming stage.
function Geometry.Align(stage: Model, previous: Model, placed: Model): BasePart?
    local oldVisuals, newVisuals, placedVisuals = visuals(previous), visuals(stage), visuals(placed)
    if #oldVisuals == 1 and #newVisuals == 1 and #placedVisuals == 1 then
        local resized = alignResizedCarrierRig(stage, previous, placed,
            oldVisuals[1], newVisuals[1], placedVisuals[1])
        if resized then return resized end
        local aligned = alignSingleVisualRig(stage, placed,
            oldVisuals[1], newVisuals[1], placedVisuals[1])
        if aligned then return aligned end
    end
    if #oldVisuals == 1 and #newVisuals == 1 and #placedVisuals == 1
        and simple(previous) and simple(stage) and simple(placed) then
        local source = newVisuals[1]
        local target = placedVisuals[1]
        local ratio = Vector3.new(target.Size.X / source.Size.X,
            target.Size.Y / source.Size.Y, target.Size.Z / source.Size.Z)
        if not validRatio(ratio.X) or not validRatio(ratio.Y) or not validRatio(ratio.Z) then
            error("неподдерживаемый Size размещённого MeshPart; Place не изменён")
        end
        local sourceFrame = source.CFrame
        local proposed = {}
        for _, part in ipairs(stage:GetDescendants()) do
            if part:IsA("BasePart") then
                local relative = sourceFrame:ToObjectSpace(part.CFrame)
                local offset = relative.Position
                proposed[part] = {
                    size = Vector3.new(part.Size.X * ratio.X, part.Size.Y * ratio.Y, part.Size.Z * ratio.Z),
                    frame = target.CFrame * CFrame.new(offset.X * ratio.X,
                        offset.Y * ratio.Y, offset.Z * ratio.Z) * relative.Rotation,
                }
            end
        end
        for part, value in pairs(proposed) do
            part.Size = value.size
            part.CFrame = value.frame
            part.Anchored = target.Anchored
        end
        -- Keep the precise authored mesh pivot as well as its visible CFrame:
        -- a published FBX may have a different PivotOffset than the old version.
        source.PivotOffset = target.PivotOffset
        if not sameSize(source.Size, target.Size) or not sameFrame(source.CFrame, target.CFrame)
            or not sameFrame(source:GetPivot(), target:GetPivot()) then
            error("не удалось сохранить CFrame/Size/PivotOffset; Place не изменён")
        end
        if placed.PrimaryPart == target then stage.PrimaryPart = source end
        return source
    end

    -- Historical complete rigs may have Bones, joints or multiple parts.
    -- Only Model scale and immutable authored geometry are transferable.
    previous:ScaleTo(placed:GetScale())
    verifyMultipart(previous, placed)
    stage:ScaleTo(placed:GetScale())
    local transform = History.Provenance(placed, previous)
    stage:PivotTo(transform * stage:GetPivot())
    return stage.PrimaryPart
end

return table.freeze(Geometry)
