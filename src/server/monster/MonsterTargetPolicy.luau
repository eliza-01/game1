-- Monster target acquisition and hit validation policy. No movement, state writes or attack timers.
-- The combat AI owns when to scan and when to act on a selected target.
local PlayerSpatialIndex = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("PlayerSpatialIndex"))
local ActorTargetRoot = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorTargetRoot"))
local Workspace = game:GetService("Workspace")

local Isolation = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("GameplayTestIsolation"))
local DeathChase = require(script.Parent:WaitForChild("MonsterDeathChasePolicy"))
local Geometry = require(script.Parent:WaitForChild("MonsterRecoveryGeometry"))
local Blocked = require(script.Parent:WaitForChild("MonsterBlockedPursuit"))
local MonsterTargetPolicy = {}
local VERTICAL_TOLERANCE = 5
-- Direct MoveTo can complete before its exact destination; keep the approach
-- endpoint inside attack reach without changing authoritative hit distance.
local CHASE_ARRIVAL_MARGIN = 1.25

local function finite(value: any, fallback: number): number
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback end
    return n
end

local function horizontalDelta(left: Vector3, right: Vector3): Vector3
    return Vector3.new(right.X - left.X, 0, right.Z - left.Z)
end

local function horizontalDistance(left: Vector3, right: Vector3): number
    return horizontalDelta(left, right).Magnitude
end

local rootOf = ActorTargetRoot.Get

local function navigationRootOf(model: Model): BasePart?
    local root = model:FindFirstChild("HumanoidRootPart")
    return if root and root:IsA("BasePart") then root else rootOf(model)
end

local function targetIsValid(target: Model?): boolean
    return target ~= nil
        and target.Parent ~= nil
        and target:GetAttribute("Damageable") == true
        and tostring(target:GetAttribute("LifeState") or "") == "Alive"
        and rootOf(target) ~= nil
end

local function meleeObstacleClear(agent: any, target: Model): boolean
    if agent.model:GetAttribute("MonsterCombatType") == "ranged" then return true end
    local targetRoot = rootOf(target)
    return targetRoot ~= nil and Geometry.MeleeClear(agent, targetRoot.Position)
end

local function hasLineOfSight(agent: any, target: Model): boolean
    local targetRoot = rootOf(target)
    if not targetRoot then return false end
    local origin = agent.root.Position + Vector3.new(0, 1, 0)
    local destination = targetRoot.Position + Vector3.new(0, 0.6, 0)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {agent.model}
    params.IgnoreWater = false
    -- Melee navigation already checks physical world obstacles (including a
    -- foot ray and body sweep). Query-only hitboxes and decor must not force
    -- a melee monster to walk through the target before it can swing.
    -- Ranged retains its original query-based sight policy.
    local melee = agent.model:GetAttribute("MonsterCombatType") == "melee"
    params.RespectCanCollide = melee
    if melee then params.CollisionGroup = agent.root.CollisionGroup end
    local result = Workspace:Raycast(origin, destination - origin, params)
    return (result == nil or result.Instance:IsDescendantOf(target)) and meleeObstacleClear(agent, target)
end

local function aggressive(agent: any): boolean
    return agent.model:GetAttribute("MonsterAggressive") == true
end
local function aggroRadius(agent: any): number
    return math.max(0, finite(agent.model:GetAttribute("MonsterAggroRadius"), 16))
end
local function attackRadius(agent: any): number
    return math.max(0, finite(agent.attackRadius or agent.model:GetAttribute("MonsterAttackRadius"), 3))
end

local function directChaseGoal(agent: any, destination: Vector3): Vector3
    -- Called only for direct movement, never for a recovery waypoint. NPC,
    -- ranged retreat, return-home and non-combat movement keep their goals.
    if agent.returning or not agent.target or agent.model:GetAttribute("Game1MnpcKind") ~= "Monster"
        or agent.model:GetAttribute("MonsterCombatType") ~= "melee" then
        return destination
    end
    local origin = agent.root.Position
    local delta = horizontalDelta(origin, destination)
    local distance = delta.Magnitude
    local reach = attackRadius(agent)
    -- In-range but blocked/vertically inaccessible: the existing navigation
    -- owner must remain free to find a valid attack position, not stall here.
    if distance <= reach or math.abs(destination.Y - origin.Y) > VERTICAL_TOLERANCE then
        return destination
    end
    local standOff = math.max(0, reach - CHASE_ARRIVAL_MARGIN)
    return destination - delta.Unit * standOff
end

local function allowsTarget(agent: any, target: Model): boolean
    local root = rootOf(target)
    return root ~= nil and Isolation.Allows(agent.model, target)
        and (if agent.targetAllowed then agent.targetAllowed(agent, root.Position) else DeathChase.AllowsPosition(agent.model, root.Position))
end

local function acquireNearestTarget(agent: any): Model?
    local closest: Model? = nil
    local closestDistance = aggroRadius(agent)
    for _, player in ipairs(PlayerSpatialIndex.Query(agent.root.Position, closestDistance)) do
        local character = player.Character
        local targetRoot = rootOf(character)
        -- Reject distant actors before life/territory/isolation checks. The
        -- selected target and equal-distance tie order remain unchanged.
        if targetRoot then
            local distance = horizontalDistance(agent.root.Position, targetRoot.Position)
            if distance <= closestDistance and targetIsValid(character) and allowsTarget(agent, character) then
                closestDistance = distance; closest = character
            end
        end
    end
    return closest
end

local function withinAttackRange(agent: any, target: Model): boolean
    local targetRoot = rootOf(target)
    if not targetIsValid(target) or not targetRoot or not allowsTarget(agent, target) then return false end
    local delta = horizontalDelta(agent.root.Position, targetRoot.Position)
    if delta.Magnitude > attackRadius(agent) or math.abs(targetRoot.Position.Y - agent.root.Position.Y) > VERTICAL_TOLERANCE then return false end
    return true
end

local function isRecovering(agent: any): boolean
    local state = agent.recoveryNavigation
    return state ~= nil and (state.plan ~= nil or state.climb ~= nil or state.mode == "Retry" or state.blockedPursuit ~= nil)
end

local function canBeginTargetedCast(agent: any, target: Model): boolean
    -- A selected recovery route owns movement until its verified exit.
    -- Stationary blocked waiting does not own combat: validate the live target.
    if isRecovering(agent) and not Blocked.IsWaiting(agent.recoveryNavigation) then return false end
    return withinAttackRange(agent, target) and hasLineOfSight(agent, target)
end

-- Ordinary committed monster strikes are target-locked after a verified start.
-- A moving target may leave the launch radius; walls, death and isolation still apply.
local function committedAttackConnects(agent: any, target: Model): boolean
    return targetIsValid(target) and allowsTarget(agent, target) and hasLineOfSight(agent, target)
end

local function attackStillConnects(agent: any, target: Model): boolean
    -- Normal monster attacks lock a single server-selected target. Physics yaw
    -- may lag the goal for a simulation step; it must not become an evasion roll.
    -- Keep the live distance, height, isolation and obstacle checks at Hit.
    if not withinAttackRange(agent, target) then return false end
    return hasLineOfSight(agent, target)
end

MonsterTargetPolicy.IsRecovering = isRecovering
MonsterTargetPolicy.MeleeObstacleClear = meleeObstacleClear
MonsterTargetPolicy.CanBeginTargetedCast = canBeginTargetedCast
MonsterTargetPolicy.AllowsTarget = allowsTarget
MonsterTargetPolicy.RootOf = rootOf
MonsterTargetPolicy.NavigationRootOf = navigationRootOf
MonsterTargetPolicy.IsValid = targetIsValid
MonsterTargetPolicy.HorizontalDelta = horizontalDelta
MonsterTargetPolicy.HorizontalDistance = horizontalDistance
MonsterTargetPolicy.IsAggressive = aggressive
MonsterTargetPolicy.AggroRadius = aggroRadius
MonsterTargetPolicy.AttackRadius = attackRadius
MonsterTargetPolicy.DirectChaseGoal = directChaseGoal
MonsterTargetPolicy.AcquireNearestTarget = acquireNearestTarget
MonsterTargetPolicy.AttackStillConnects = attackStillConnects
MonsterTargetPolicy.CommittedAttackConnects = committedAttackConnects

return table.freeze(MonsterTargetPolicy)
