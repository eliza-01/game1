-- Placement-owned visual decorations attached to authored Bones / Parts. Accept either
-- leaf effects directly under a Bone or one Attachment under a Bone containing
-- ONLY leaf effects. Keep the Attachment as a unit: its CFrame/Axis and its
-- children's properties must survive the managed rig swap unchanged.
-- Arbitrary descendants, scripts and geometry are never portable.
local BoneEffects = {}

local MAX_EFFECTS_PER_RIG = 128

-- Campfire publications now use explicit semantic sockets. Keep one narrow,
-- backwards-compatible migration for already placed fire effects: the old
-- fire_bone decoration may follow the new fire_socket. No fuzzy or positional
-- matching is allowed; every other Bone rename remains a hard failure.
local BONE_ALIASES = table.freeze({
    fire_bone = "fire_socket",
})

local function isLeafEffect(item: Instance): boolean
    return #item:GetChildren() == 0
        and (item:IsA("Fire") or item:IsA("ParticleEmitter") or item:IsA("PointLight")
            or item:IsA("SpotLight") or item:IsA("SurfaceLight"))
end

-- Only top-level decorations are portable. An effect below an Attachment is
-- intentionally NOT portable on its own, so it is never cloned twice or
-- detached from the authored Attachment transform.
function BoneEffects.IsPortable(item: Instance): boolean
    if item.Parent == nil then return false end
    -- Only explicitly authored Part decorations may follow a managed rig swap.
    if item.Parent:IsA("BasePart") then
        if item:IsA("Light") and #item:GetChildren() == 0
            and item:GetAttribute("Game1PlacedPartLight") == true then return true end
        if item.ClassName ~= "Attachment" or item.Name ~= "Game1FireDirectionBlock" then return false end
        local flames = 0
        for _, child in ipairs(item:GetChildren()) do
            if not isLeafEffect(child) then return false end
            if child:IsA("ParticleEmitter") and child.Name == "Game1BlockFire"
                and child:GetAttribute("Game1BlockFire") == true then
                flames += 1
            end
        end
        return flames == 1
    end
    if not item.Parent:IsA("Bone") then return false end
    if isLeafEffect(item) then return true end
    -- Bone inherits Attachment in Roblox: accept only the concrete class.
    -- Otherwise a nested Bone with effects could be mistaken for decoration.
    if item.ClassName ~= "Attachment" then return false end
    for _, child in ipairs(item:GetChildren()) do
        if not isLeafEffect(child) then return false end
    end
    return true
end

local function boneKey(bone: Bone): string
    local names = {}
    local cursor: Instance? = bone
    while cursor and cursor:IsA("Bone") do
        table.insert(names, 1, cursor.Name)
        cursor = cursor.Parent
    end
    return table.concat(names, "\0")
end

local function bones(roots: {Instance}): {[string]: Bone}
    local result = {}
    for _, root in ipairs(roots) do
        for _, item in ipairs(root:GetDescendants()) do
            if item:IsA("Bone") then
                local key = boneKey(item)
                if result[key] then
                    error("ambiguous duplicated Bone path in Location rig: " .. item.Name)
                end
                result[key] = item
            end
        end
    end
    return result
end

-- Named physical part path within the staged roots, not MeshId (which changes
-- on publication). Duplicate or missing paths fail closed before commit.
local function partKey(part: Instance, roots: {Instance}): string?
    local names = {}
    local cursor: Instance? = part
    while cursor do
        table.insert(names, 1, cursor.ClassName .. ":" .. cursor.Name)
        if table.find(roots,cursor) then return table.concat(names,"\0") end
        cursor = cursor.Parent
    end
    return nil
end

local function partOwners(roots: {Instance})
    local result = {}
    local function add(item: Instance)
        if not item:IsA("BasePart") then return end
        local key = partKey(item,roots)
        if key then
            if result[key] ~= nil then result[key] = false else result[key] = item end
        end
    end
    for _, root in ipairs(roots) do
        add(root)
        for _, item in ipairs(root:GetDescendants()) do add(item) end
    end
    return result
end

-- Called only AFTER StudioPublishedMeshHistory.VerifyChildren has proved the
-- outgoing physical rig and its non-effect descendants. This clones, never
-- moves, each top-level effect/Attachment onto the staged rig. Until the
-- managed swap finalizes, old effects remain untouched for rollback. If a
-- Bone no longer exists, refuse the swap rather than losing or misplacing it.
function BoneEffects.CopyToIncoming(outgoing: {Instance}, incoming: {Instance}): number
    local portable = {}
    local nodeCount = 0
    for _, root in ipairs(outgoing) do
        for _, item in ipairs(root:GetDescendants()) do
            if BoneEffects.IsPortable(item) then
                table.insert(portable, item)
                -- Count both parent Attachments and their child effects.
                -- The rigid whitelist above limits attachment depth to one.
                nodeCount += 1 + #item:GetChildren()
                if nodeCount > MAX_EFFECTS_PER_RIG then
                    error("too many placed Bone decorations to transfer; no Place geometry modified")
                end
            end
        end
    end
    if #portable == 0 then return 0 end
    -- Do not inspect/match Bone paths for ordinary rigs without decorations.
    local oldBones = bones(outgoing)
    local newBones = bones(incoming)
    local oldParts, newParts
    local copied = 0
    for _, item in ipairs(portable) do
        local parent = item.Parent
        local destination
        if parent:IsA("BasePart") then
            if not oldParts then oldParts, newParts = partOwners(outgoing), partOwners(incoming) end
            local key = partKey(parent,outgoing)
            if not key or oldParts[key] ~= parent or not newParts[key] then
                error("missing or ambiguous placed Part effect owner: " .. parent.Name .. "; no Place geometry modified")
            end
            destination = newParts[key]
        else
            local key = boneKey(parent)
            if oldBones[key] ~= parent then
                error("ambiguous placed Bone effect owner: " .. parent.Name)
            end
            destination = newBones[key]
            if not destination then
                local alias = BONE_ALIASES[parent.Name]
                if alias then
                    local aliasMatches = {}
                    for candidateKey, candidate in pairs(newBones) do
                        if candidate.Name == alias then
                            table.insert(aliasMatches, {key = candidateKey, bone = candidate})
                        end
                    end
                    if #aliasMatches == 1 then
                        destination = aliasMatches[1].bone
                    elseif #aliasMatches > 1 then
                        error("ambiguous Bone alias " .. parent.Name .. " -> " .. alias
                            .. "; no Place geometry modified")
                    end
                end
            end
            if not destination then
                error("placed Bone decoration " .. item.Name .. " cannot follow missing Bone "
                    .. parent.Name .. "; no Place geometry modified")
            end
        end
        if destination:FindFirstChild(item.Name) then
            error("placed effect name conflicts with new publication: " .. item.Name
                .. "; no Place geometry modified")
        end
        copied += 1
        local clone = item:Clone()
        if not clone then
            error("placed effect is not cloneable: " .. item.Name
                .. "; no Place geometry modified")
        end
        clone.Parent = destination
    end
    return copied
end

return table.freeze(BoneEffects)
