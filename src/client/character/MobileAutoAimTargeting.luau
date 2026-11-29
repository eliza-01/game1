-- Local-only mobile target acquisition. No damage or server state is changed.
-- Monsters with no literal neck bone (including the current Gremlin) use
-- their authored upper-neck chain spine.003, then head if needed.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Config = require(Shared:WaitForChild("combat"):WaitForChild("AttackConfig"))
local BowRange = require(Shared:WaitForChild("combat"):WaitForChild("BowRangeGeometry"))
local Targeting = {}
local FOLDERS = {"Monsters", "NPCs"}

local function anchor(model: Model): BasePart?
    local root = model:FindFirstChild("RootCollider") or model:FindFirstChild("HumanoidRootPart")
    return if root and root:IsA("BasePart") then root else nil
end

local function findBone(model: Model): Bone?
    local upperSpine: Bone? = nil
    local head: Bone? = nil
    for _, item in ipairs(model:GetDescendants()) do
        if item:IsA("Bone") then
            local name = item.Name:lower()
            if name == "neck" then return item end
            if name == "spine.003" or name == "spine_03" then upperSpine = item end
            if name == "head" then head = item end
        end
    end
    return upperSpine or head
end

function Targeting.Point(model: Model, bone: Bone): Vector3?
    if not model.Parent or not bone:IsDescendantOf(model)
        or model:GetAttribute("LifeState") ~= "Alive" then return nil end
    return bone.TransformedWorldCFrame.Position
end

-- One bounded folder walk, no per-frame workspace/rig scans. A predicate
-- can stop at the first valid target (auto attack range) or retain the nearest.
local function visit(character: Model, callback)
    for _, name in ipairs(FOLDERS) do
        local folder = Workspace:FindFirstChild(name)
        if folder then
            for _, candidate in ipairs(folder:GetChildren()) do
                if candidate ~= character and candidate:IsA("Model") and candidate:GetAttribute("LifeState") == "Alive"
                    and candidate:GetAttribute("Damageable") == true then
                    local root = anchor(candidate)
                    if root and callback(candidate, root) then return true end
                end
            end
        end
    end
    return false
end

-- Cache the last positive witness, not an entire candidate list. Most ticks
-- check a single root; a new folder walk is needed only when it leaves range.
local rangeWitness: Model? = nil
function Targeting.ClearAttackWitness() rangeWitness = nil end
function Targeting.HasAttackTarget(character: Model): boolean
    local root = anchor(character)
    if not root then rangeWitness = nil; return false end
    local radius = math.clamp(tonumber(character:GetAttribute("AttackRadius")) or Config.Range, 1, Config.MaxAimDistance)
    local bow = string.lower(tostring(character:GetAttribute("EquippedWeaponType") or "")) == "bow"
    local squared = radius * radius
    local position = root.Position
    local function within(targetRoot: BasePart): boolean
        if bow then return BowRange.Within(position, targetRoot.Position, radius) end
        local delta = targetRoot.Position - position
        return delta:Dot(delta) <= squared
    end
    local witness = rangeWitness
    local parent = witness and witness.Parent
    if witness and parent and parent.Parent == Workspace and (parent.Name == "Monsters" or parent.Name == "NPCs")
        and witness ~= character and witness:GetAttribute("LifeState") == "Alive" and witness:GetAttribute("Damageable") == true then
        local targetRoot = anchor(witness)
        if targetRoot and within(targetRoot) then return true end
    end
    rangeWitness = nil
    return visit(character, function(candidate, targetRoot)
        if not within(targetRoot) then return false end
        rangeWitness = candidate
        return true
    end)
end

function Targeting.Acquire(character: Model, maxDistance: number): (Model?, Bone?)
    local playerRoot = anchor(character)
    local camera = Workspace.CurrentCamera
    if not playerRoot or not camera then return nil, nil end
    local best: Model? = nil
    local bestBone: Bone? = nil
    local bestSquared = maxDistance * maxDistance
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.RespectCanCollide = false
    local position = playerRoot.Position
    visit(character, function(candidate, root)
        local delta = root.Position - position
        local squared = delta:Dot(delta)
        if squared <= bestSquared then
            local bone = findBone(candidate)
            local point = bone and Targeting.Point(candidate, bone)
            if bone and point then
                params.FilterDescendantsInstances = {character, candidate}
                local ray = point - camera.CFrame.Position
                local blocked = Workspace:Raycast(camera.CFrame.Position, ray, params)
                if not blocked then
                    best, bestBone, bestSquared = candidate, bone, squared
                end
            end
        end
        return false
    end)
    return best, bestBone
end

return table.freeze(Targeting)
