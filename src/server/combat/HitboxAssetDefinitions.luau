-- Versioned authoring contract. No vertex reads, no attack-time work.
-- Runtime decoder for Studio Edit captures; no session-generated definitions.
local HttpService = game:GetService("HttpService")
local registryOk, Registry = pcall(require, script.Parent:WaitForChild("HitboxAssetRegistry"))
local Definitions = {}
local VERSION = 2
local warned, accepted = {}, {}
local byKey = {}
-- One quantization unit is 0.0001 studs / matrix coefficient. The
-- bone-local pose and rotations retain the same strict two-unit tolerance.
local FRAME_TOLERANCE = 2

local function path(instance, root)
    local names = {}
    while instance and instance ~= root do
        table.insert(names, 1, instance.Name)
        instance = instance.Parent
    end
    return names
end

local function vector(v)
    return {v.X, v.Y, v.Z}
end

-- Quantize root-relative frames, not absolute position or world yaw. A
-- different assembly/pose is a cache miss, never a guessed scaled box.
local function frame(cf)
    local values = {cf:GetComponents()}
    for i, value in ipairs(values) do
        local rounded = math.round(value * 10000)
        values[i] = rounded == 0 and 0 or rounded
    end
    return values
end

local function boneMapping(mapping, root)
    local rows = {}
    for name, bone in pairs(mapping) do
        table.insert(rows, {name, path(bone, root)})
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    return rows
end

-- Compare the mesh-local hierarchy directly. TransformedWorldCFrame loses
-- sub-millistud precision when a rig is translated thousands of studs away,
-- even when its authored Bone.CFrame and Transform are unchanged.
local function relativePartFrame(basis, part)
    if basis == part then return CFrame.identity end
    local a, b = basis.CFrame, part.CFrame
    return CFrame.new(a:VectorToObjectSpace(b.Position - a.Position))
        * a.Rotation:ToObjectSpace(b.Rotation)
end

local function localPose(node, basis, cache)
    local previous = cache[node]
    if previous then return previous end
    local value
    if node:IsA("Bone") then
        value = localPose(node.Parent, basis, cache) * node.CFrame * node.Transform
    elseif node:IsA("Attachment") then
        value = localPose(node.Parent, basis, cache) * node.CFrame
    elseif node:IsA("BasePart") then
        value = relativePartFrame(basis, node)
    else
        error("Unsupported bone parent: " .. node.ClassName)
    end
    cache[node] = value
    return value
end

local function signature(binding, componentNames)
    local basisPart = binding.records[1].meshPart
    local basis = basisPart.CFrame
    local poseCache = {}
    local parts, seen = {}, {}
    for _, record in ipairs(binding.records) do
        -- Non-published or ambiguous identities cannot be persisted safely.
        if not string.match(record.geometryKey, "^rbxassetid://%d+$") or seen[record.path] then
            return nil
        end
        seen[record.path] = true
        table.insert(parts, {path(record.meshPart, binding.visual), record.geometryKey,
            frame(relativePartFrame(basisPart, record.meshPart)), frame(CFrame.new(record.scale)),
            boneMapping(record.bonesByName, binding.visual)})
    end
    local bones, bonePaths = {}, {}
    local candidates = binding.visual:GetDescendants()
    local mapping = binding.bonesByName
    if componentNames then
        candidates, mapping = {}, {}
        local included = {}
        local function add(bone)
            if bone and not included[bone] then
                included[bone] = true
                table.insert(candidates, bone)
            end
        end
        for _, name in ipairs(componentNames) do
            local bone = binding.records[1].bonesByName[name] or binding.bonesByName[name]
            if not bone or not bone.Parent then return nil end
            mapping[name] = bone
            add(bone)
        end
        add(binding.headBone)
        add(binding.headParentBone)
    end
    for _, bone in ipairs(candidates) do
        if bone:IsA("Bone") then
            local namePath = path(bone, binding.visual)
            local encoded = HttpService:JSONEncode(namePath)
            if bonePaths[encoded] then return nil end
            bonePaths[encoded] = true
            table.insert(bones, {encoded, frame(localPose(bone, basisPart, poseCache))})
        end
    end
    table.sort(bones, function(a, b) return a[1] < b[1] end)
    -- The exact oracle uses the root center (broad radius) and its up axis
    -- (head split), not the root AABB dimensions or horizontal axes.
    local rootCenter = basis:VectorToObjectSpace(binding.root.Position - basis.Position)
    local rootUp = basis:VectorToObjectSpace(binding.root.CFrame.UpVector)
    return {parts, bones, binding.headBone and path(binding.headBone, binding.visual) or {},
        binding.headParentBone and path(binding.headParentBone, binding.visual) or {},
        boneMapping(mapping, binding.visual), {frame(CFrame.new(rootCenter)), frame(CFrame.new(rootUp))}}
end

local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
end

local function readVector(v, positive)
    if type(v) ~= "table" or #v ~= 3 then return nil end
    for _, n in ipairs(v) do
        if not finite(n) or (positive and n <= 0) then return nil end
    end
    return Vector3.new(v[1], v[2], v[3])
end

local function decodeBox(row, binding, head)
    if type(row) ~= "table" then return nil end
    local center, size = readVector(row.center, false), readVector(row.size, true)
    if not center or not size then return nil end
    if head then
        if row.kind ~= "head" or not binding.headBone or not binding.headParentBone
            or row.boneName ~= binding.headBone.Name then return nil end
    else
        if row.kind ~= "mesh" and row.kind ~= "bone" then return nil end
        if not finite(row.recordIndex) or row.recordIndex % 1 ~= 0 then return nil end
        local record = binding.records[row.recordIndex]
        if not record then return nil end
        if row.kind == "bone" then
            if type(row.boneName) ~= "string" then return nil end
            local bone = record.bonesByName[row.boneName] or binding.bonesByName[row.boneName]
            if not bone or not bone.Parent then return nil end
        end
    end
    return {kind = row.kind, recordIndex = row.recordIndex, boneName = row.boneName,
        localCFrame = CFrame.new(center), size = size}
end

local function decode(row, binding)
    if type(row) ~= "table" or not finite(row.broadRadius) or row.broadRadius <= 0
        or not finite(row.sourceVertexCount) or row.sourceVertexCount < 1 or row.sourceVertexCount % 1 ~= 0
        or type(row.bodyBoxes) ~= "table" then return nil end
    local result = {broadRadius = row.broadRadius, sourceVertexCount = row.sourceVertexCount, bodyBoxes = {}}
    for _, box in ipairs(row.bodyBoxes) do
        local decoded = decodeBox(box, binding, false)
        if not decoded then return nil end
        table.insert(result.bodyBoxes, decoded)
    end
    if row.headBox ~= nil then
        result.headBox = decodeBox(row.headBox, binding, true)
        if not result.headBox then return nil end
    end
    if #result.bodyBoxes == 0 and not result.headBox then return nil end
    return result
end

-- Compare the decoded contract structurally, independent of JSON whitespace
-- and empty array encoding. Numeric tolerance is restricted to spatial frames.
local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function nearFrame(a, b, positionalSlack)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= 12 or #b ~= 12 then return false end
    for i = 1, 12 do
        local tolerance = FRAME_TOLERANCE
        if i <= 3 then tolerance = tolerance + (positionalSlack or 0) end
        if not finite(a[i]) or not finite(b[i]) or math.abs(a[i] - b[i]) > tolerance then return false end
    end
    return true
end

-- Only a relative frame between distinct BaseParts still relies on world
-- translation values. Their stored float32 positions have an unavoidable
-- one-ULP difference bound per coordinate. Project that bound through the
-- orthonormal basis; never widen rotation or same-part bone comparisons.
local function partPositionSlack(basis, part)
    if basis == part then return 0 end
    local a, b = basis.Position, part.Position
    local magnitude = math.max(1, math.abs(a.X), math.abs(a.Y), math.abs(a.Z),
        math.abs(b.X), math.abs(b.Y), math.abs(b.Z))
    local ulp = 2 ^ (math.floor(math.log(magnitude, 2)) - 23)
    return math.ceil(math.sqrt(3) * ulp * 10000)
end

local function translationSlack(binding)
    local basis = binding.records[1].meshPart
    local parts, byPart = {}, {}
    local bones = nil
    local function slack(part)
        if byPart[part] == nil then byPart[part] = partPositionSlack(basis, part) end
        return byPart[part]
    end
    for i, record in ipairs(binding.records) do parts[i] = slack(record.meshPart) end
    local function boneSlack(encoded)
        -- The ordinary exact/near comparison needs no second traversal.
        -- Build this lookup only for a candidate with translation drift.
        if not bones then
            bones = {}
            for _, bone in ipairs(binding.visual:GetDescendants()) do
                if bone:IsA("Bone") then
                    local parent = bone.Parent
                    while parent and not parent:IsA("BasePart") do parent = parent.Parent end
                    if parent then bones[HttpService:JSONEncode(path(bone, binding.visual))] = slack(parent) end
                end
            end
        end
        return bones[encoded] or 0
    end
    return {parts = parts, bone = boneSlack}
end

local function compareSignature(a, b, slack)
    if type(a) ~= "table" or #a ~= 6 or type(a[1]) ~= "table" or type(a[2]) ~= "table"
        or type(a[6]) ~= "table" or #a[6] ~= 2 then return nil, "invalid signature" end
    if #a[1] ~= #b[1] then return nil, "mesh count" end
    for i, part in ipairs(a[1]) do
        local live = b[1][i]
        if not same(part[1], live[1]) or part[2] ~= live[2] then return nil, "mesh identity" end
        if not same(part[4], live[4]) then return nil, "mesh scale" end
        if not same(part[5], live[5]) then return nil, "mesh bone mapping" end
        if not nearFrame(part[3], live[3], slack.parts[i]) then return nil, "mesh frame " .. i end
    end
    if #a[2] ~= #b[2] then return nil, "bone count" end
    for i, bone in ipairs(a[2]) do
        local live = b[2][i]
        if bone[1] ~= live[1] then return nil, "bone path" end
        if not nearFrame(bone[2], live[2]) and not nearFrame(bone[2], live[2], slack.bone(bone[1])) then
            return nil, "bone pose " .. tostring(bone[1])
        end
    end
    for i = 3, 5 do if not same(a[i], b[i]) then return nil, "head/bone mapping " .. i end end
    if not nearFrame(a[6][2], b[6][2]) then return nil, "root up" end
    -- Root center cancels out of the head-plane comparison. It only affects
    -- the broad sphere. Keep local boxes unchanged and conservatively enlarge
    -- that sphere by the center displacement (triangle inequality).
    local old, new = a[6][1], b[6][1]
    if type(old) ~= "table" or #old ~= 12 or type(new) ~= "table" or #new ~= 12 then return nil, "root center" end
    local squared = 0
    for i = 1, 3 do
        if not finite(old[i]) or not finite(new[i]) then return nil, "root center" end
        squared = squared + (old[i] - new[i])^2
    end
    return math.sqrt(squared) / 10000
end

local function insertRow(buckets, key, sig, row, serialized, component)
    local bucket = buckets[key] or {}
    buckets[key] = bucket
    if bucket[serialized] ~= nil then
        bucket[serialized].ambiguous = true -- ambiguous authoring data must not win
    else
        bucket[serialized] = {signature = sig, definition = row, component = component}
    end
end

if registryOk and type(Registry) == "table" and Registry.schemaVersion == VERSION and type(Registry.entries) == "table" then
    for _, row in ipairs(Registry.entries) do
        if type(row) == "table" and type(row.key) == "string" and type(row.signature) == "string" then
            local ok, parsed = pcall(function() return HttpService:JSONDecode(row.signature) end)
            if ok and type(parsed) == "table" then
                insertRow(byKey, row.key, parsed, row.definition, row.signature, row.component)
            else
                warn("[game1][hitbox-assets] malformed signature; ignored")
            end
        else
            warn("[game1][hitbox-assets] malformed registry entry; ignored")
        end
    end
else
    warn("[game1][hitbox-assets] incompatible registry schema; capture assets in Studio Edit")
end

local function lookup(bucket, binding, sig)
    if not bucket or not sig then return nil, "uncaptured or ambiguous assembly" end
    local serialized = HttpService:JSONEncode(sig)
    local exact = bucket[serialized]
    if exact and exact.ambiguous then return nil, "duplicate signature" end
    if exact then return decode(exact.definition, binding), "invalid bounds" end
    local matched, delta, reason = nil, nil, "signature mismatch"
    local slack = translationSlack(binding)
    for _, row in pairs(bucket) do
        if row then
            local distance, why = compareSignature(row.signature, sig, slack)
            if distance then
                if row.ambiguous then return nil, "duplicate nearby signature" end
                if matched then return nil, "ambiguous nearby signatures" end
                matched, delta = row, distance
            else
                reason = why
            end
        end
    end
    if not matched then return nil, reason end
    local definition = decode(matched.definition, binding)
    if not definition then return nil, "invalid bounds" end
    -- Include quantization slack in the broad phase only; narrow boxes remain
    -- byte-for-byte the captured bounds. No change to hit or headshot tests.
    definition.broadRadius = definition.broadRadius + delta + 0.005
    return definition
end

function Definitions.Signature(binding, componentNames)
    local ok, result = pcall(signature, binding, componentNames)
    if ok then return result end
    warn("[game1][hitbox-assets] signature failed: " .. tostring(result))
    return nil
end

function Definitions.Lookup(binding, key, sig)
    sig = sig or Definitions.Signature(binding)
    local ok, definition, reason = pcall(lookup, byKey[key], binding, sig)
    if not ok then reason, definition = tostring(definition), nil end
    if definition and not accepted[key] then
        accepted[key] = true
        print("[game1][hitbox-assets] asset definition accepted: " .. key)
    end
    if not definition and not warned[key] then
        warned[key] = true
        warn("[game1][hitbox-assets] " .. tostring(reason) .. "; capture hitboxes in Studio Edit: " .. key)
    end
    return definition, reason
end

function Definitions.Decode(row, binding)
    return decode(row, binding)
end

-- Character components share the same versioned registry, decoder and
-- compatibility rules. No whole-appearance combinatorial key is persisted.
function Definitions.ComponentBinding(binding, index)
    local single = table.clone(binding)
    single.records = {binding.records[index]}
    return single
end

local function lookupComponent(binding, bucket)
    if not bucket then return nil, "uncaptured component" end
    local exact, nearby, reason = nil, {}, nil
    local slack = translationSlack(binding)
    for _, row in pairs(bucket) do
        local component = row.component
        if type(component) == "table" and type(component.dependencies) == "table" then
            local sig = signature(binding, component.dependencies)
            local delta, why
            if sig then delta, why = compareSignature(row.signature, sig, slack) end
            if delta then
                local candidate = {row = row, delta = delta}
                if same(row.signature, sig) then
                    if exact then return nil, "ambiguous exact component signature" end
                    exact = candidate
                else
                    table.insert(nearby, candidate)
                end
            else reason = why or "missing component bone" end
        end
    end
    if not exact and #nearby > 1 then return nil, "ambiguous nearby component signatures" end
    local candidate = exact or nearby[1]
    if not candidate then return nil, reason or "invalid component metadata" end
    local row = candidate.row
    if row.ambiguous then return nil, "duplicate component signature" end
    local decoded = decode(row.definition, binding)
    if not decoded then return nil, "invalid component bounds" end
    local component = row.component
    if component.rawHead then
        local minimum = readVector(component.rawHead.minimum, false)
        local maximum = readVector(component.rawHead.maximum, false)
        if not minimum or not maximum or not decoded.headBox or minimum.X > maximum.X
            or minimum.Y > maximum.Y or minimum.Z > maximum.Z then return nil, "invalid raw head bounds" end
        decoded.rawHead = {minimum = minimum, maximum = maximum}
    elseif decoded.headBox then return nil, "missing raw head bounds" end
    decoded.broadRadius = decoded.broadRadius + candidate.delta + 0.005
    return decoded
end

function Definitions.LookupComponent(binding, key)
    local ok, definition, reason = pcall(lookupComponent, binding, byKey[key])
    if not ok then return nil, tostring(definition) end
    return definition, reason
end

return table.freeze(Definitions)
