-- Local-only mobile target acquisition. No damage or server state is changed.
-- The canonical query-body center works across all skeletal conventions.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Isolation = require(Shared:WaitForChild("dev"):WaitForChild("GameplayTestTargetPolicy"))
local Spatial = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcClientSpatialIndex"))
local Targeting = {}
-- Folder membership is the canonical local monster identity, including cached
-- witnesses and an already acquired target. NPC combat state is irrelevant.
local function eligible(model: Model): boolean
    local folder = Workspace:FindFirstChild("Monsters")
    return folder ~= nil and model.Parent == folder
        and model:GetAttribute("LifeState") == "Alive"
        and model:GetAttribute("Damageable") == true
end

local function anchor(model: Model): BasePart?
    local root = model:FindFirstChild("RootCollider") or model:FindFirstChild("HumanoidRootPart")
    return if root and root:IsA("BasePart") then root else nil
end

-- Physical query-body center stays independent of neck animation and camera.
function Targeting.Point(model: Model, body: BasePart, character: Model?): Vector3?
    if not eligible(model) or not body:IsDescendantOf(model) or body ~= anchor(model)
        or (character and not Isolation.Allows(character, model)) then return nil end
    return body.Position
end

function Targeting.Origin(root: BasePart): Vector3
    return root.Position + Vector3.new(0, math.min(1, root.Size.Y * .25), 0)
end

-- Shared spatial candidates, with the original exact Monster-only predicate
-- and registration order for equal-distance target selection.
local function visit(character: Model, position: Vector3, radius: number, callback)
    for _, candidate in ipairs(Spatial.Ordered(position, radius)) do
        if candidate ~= character and eligible(candidate) and Isolation.Allows(character, candidate) then
            local root = anchor(candidate)
            if root and callback(candidate, root) then return true end
        end
    end
    return false
end

-- Validate only the currently locked model; never maintain a separate
-- in-range witness that can belong to a different target.
function Targeting.AttackAnchor(character: Model, candidate: Model?): BasePart?
    if not candidate or character == candidate or not eligible(candidate)
        or not Isolation.Allows(character, candidate) then return nil end
    return anchor(candidate)
end

function Targeting.Acquire(character: Model, maxDistance: number): (Model?, BasePart?)
    local playerRoot = anchor(character)
    if not playerRoot then return nil, nil end
    local best: Model? = nil
    local bestBody: BasePart? = nil
    local bestSquared = maxDistance * maxDistance
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.RespectCanCollide = false
    local position = playerRoot.Position
    local origin = Targeting.Origin(playerRoot)
    visit(character, position, maxDistance, function(candidate, root)
        local delta = root.Position - position
        local squared = delta:Dot(delta)
        if squared <= bestSquared then
            local point = Targeting.Point(candidate, root)
            if point then
                params.FilterDescendantsInstances = {character, candidate}
                local ray = point - origin
                local blocked = Workspace:Raycast(origin, ray, params)
                if not blocked then
                    best, bestBody, bestSquared = candidate, root, squared
                end
            end
        end
        return false
    end)
    return best, bestBody
end

return table.freeze(Targeting)
