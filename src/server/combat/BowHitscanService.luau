-- Server-authoritative instant bow contact. One final camera sample, one Release,
-- one validated hit record. Flying and embedded arrows are purely client visuals.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CombatShared = Shared:WaitForChild("combat")
local Policy = require(CombatShared:WaitForChild("BowProjectileConfig"))
local Geometry = require(CombatShared:WaitForChild("BowAimGeometry"))
local Range = require(CombatShared:WaitForChild("BowRangeGeometry"))
local AttackConfig = require(CombatShared:WaitForChild("AttackConfig"))
local Factory = require(CombatShared:WaitForChild("ArrowVisualFactory"))
local Contact = require(CombatShared:WaitForChild("BowContactPolicy"))
local EntityHitboxService = require(script.Parent:WaitForChild("EntityHitboxService"))
local DamageService = require(script.Parent:WaitForChild("DamageService"))
local Ammo = require(script.Parent:WaitForChild("BowAmmoService"))
local CombatFeedbackService = require(script.Parent:WaitForChild("CombatFeedbackService"))
local HitEffectService = require(script.Parent:WaitForChild("HitEffectService"))
local ContactCues = require(Shared:WaitForChild("audio"):WaitForChild("CombatContactCues"))
local Surface = require(script.Parent:WaitForChild("ArrowSurfaceContact"))

local swayOk, swayModule = pcall(function()
    return require(script.Parent.Parent:WaitForChild("world"):WaitForChild("LandscapeSwayService"))
end)
local LandscapeSwayService = if swayOk then swayModule else nil

local TestIsolation = require(script.Parent.Parent:WaitForChild("dev"):WaitForChild("GameplayTestIsolation"))
local Service = {}
local remote: RemoteEvent? = nil
local started = false
local shotSerial = 0

local function rayParams(character: Model): RaycastParams
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    params.RespectCanCollide = false
    params.IgnoreWater = false
    return params
end

-- World obstruction is geometry, not an actor's queryable shell. Exclude an
-- entire encountered actor once (even a corpse or temporarily invulnerable rig).
-- Retain the nearest actor-shell contact for Miss feedback only. A bounded
-- filter budget fails closed rather than shooting through unexamined walls.
local function worldContact(character: Model, origin: Vector3, displacement: Vector3): (any?, any?, boolean)
    if displacement.Magnitude <= 1e-6 then return nil, nil, false end
    local params = rayParams(character)
    local excluded = params.FilterDescendantsInstances
    local proxyContact = nil
    local actorContact = nil
    for _ = 1, 12 do
        local hit = Workspace:Raycast(origin, displacement, params)
        if not hit then return proxyContact, actorContact, false end
        if proxyContact and proxyContact.Distance <= hit.Distance then
            return proxyContact, actorContact, false
        end
        local owner = Contact.ActorAncestor(hit.Instance)
        if owner then
            if not actorContact and owner:GetAttribute("LifeState") == "Alive"
                and owner:GetAttribute("Damageable") == true and TestIsolation.Allows(character, owner) then
                actorContact = hit
            end
            table.insert(excluded, owner)
        elseif hit.Instance.Name == "LandscapeSwayTarget"
            and hit.Instance:GetAttribute("Game1LandscapeSwayTarget") == true then
            local surface = Surface.Resolve(hit.Instance, origin, displacement)
            if surface and not Contact.ActorAncestor(surface.Instance)
                and (not proxyContact or surface.Distance < proxyContact.Distance) then
                proxyContact = surface
            end
            table.insert(excluded, hit.Instance)
        else
            return hit, actorContact, false
        end
        params.FilterDescendantsInstances = excluded
    end
    return nil, actorContact, true
end

local function aimedState(character: Model, root: BasePart, candidate: any, range: number): string?
    if not candidate or not candidate.model or candidate.model:GetAttribute("LifeState") ~= "Alive"
        or candidate.model:GetAttribute("Damageable") ~= true
        or not TestIsolation.Allows(character, candidate.model) then return nil end
    if Range.Within(root.Position, candidate.hitPosition, range) then return "in_range" end
    if candidate.model:GetAttribute("Game1MonsterRuntime") == true then return "out_of_range_monster" end
    return nil
end

-- Only an otherwise empty near shot needs the existing long-distance Far
-- check. Query the remaining segment, not the already tested near hitboxes.
-- If no distant hitbox is found, no additional world ray is necessary.
local function distantOutcome(character: Model, root: BasePart, origin: Vector3,
    direction: Vector3, castDistance: number, range: number): string?
    local remaining = math.min(AttackConfig.MaxAimDistance, Policy.MaxDistance) - castDistance
    if remaining <= 1e-6 then return nil end
    local farOrigin = origin + direction * castDistance
    local candidate = EntityHitboxService.RaycastAimRegions(character, farOrigin, direction, remaining, true)
    local state = aimedState(character, root, candidate, range)
    if not state then return nil end
    local world, _, exhausted = worldContact(character, farOrigin, direction * candidate.distance)
    if exhausted or (world and world.Distance < candidate.distance - Policy.OcclusionTolerance) then return nil end
    return state
end

local function safeLocalContact(part: BasePart?, position: Vector3?): Vector3?
    if not part or not part.Parent or typeof(position) ~= "Vector3" then return nil end
    return part.CFrame:PointToObjectSpace(position)
end

-- This immutable-style record contains NO arrow Instance and does not move or
-- follow the enemy. Hitbox = gameplay; COL/MeshPart = optional cosmetic contact.
function Service.Capture(character: Model, cameraOrigin: Vector3,
    cameraDirection: Vector3, launchCandidate: any): any?
    local root = character:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") then return nil end
    local origin, direction = Geometry.Validate(root, cameraOrigin, cameraDirection)
    if not origin or not direction then return nil end
    local range = math.clamp(tonumber(character:GetAttribute("AttackRadius")) or Policy.MaxDistance,
        1, Policy.MaxDistance)
    -- Camera and nock can be behind the character: neither offset consumes the
    -- advertised AttackRadius. Cast far enough to find a surface, then gate
    -- gameplay contact against the authoritative character-centered radius.
    local castDistance = Range.CastDistance(root.Position, origin, range, Policy.MaxDistance)
    local world, shell, exhausted = worldContact(character, origin, direction * castDistance)
    if exhausted then return nil end
    local actor = EntityHitboxService.RaycastAimRegions(character, origin, direction, castDistance, true)
    -- Keep out-of-range walls for line-of-sight blocking. Actor shells are
    -- already excluded, so only a real world surface can occlude a hitbox.
    local worldWithinRange = world ~= nil and Range.Within(root.Position, world.Position, range)
    local blocked = if world then world.Distance else castDistance
    if actor and actor.distance > blocked + Policy.OcclusionTolerance then actor = nil end
    local feedback = aimedState(character, root, actor, range)
    if not actor and not world then
        feedback = distantOutcome(character, root, origin, direction, castDistance, range)
    end
    if actor and feedback ~= "in_range" then actor = nil end
    -- Shell evidence is strictly presentation feedback, never hit authorization.
    if not feedback and shell and shell.Distance <= blocked + Policy.OcclusionTolerance
        and Range.Within(root.Position, shell.Position, range) then
        feedback = "in_range"
    end

    local point = if actor then actor.hitPosition elseif worldWithinRange then world.Position else origin + direction * range
    local surface = nil
    if actor then
        -- One geometry refinement at capture time; never cast to target geometry
        -- during the visual flight. If no believable surface exists, no stuck arrow.
        surface = Surface.ResolveEntity(actor.model, origin, direction,
            actor.distance, math.min(castDistance, actor.distance + Policy.VisualSurfaceSearchAhead))
    elseif worldWithinRange then
        surface = world
    end
    local part = surface and surface.Instance or nil
    if part and (not part:IsA("BasePart") or not Contact.CanEmbed(part, actor and actor.model)) then
        part = nil
    end
    local localContact = if part and part:IsA("BasePart") then safeLocalContact(part, surface.Position) else nil
    -- Preserve the impacted hitbox bone, not the nearest bone chosen AFTER
    -- Death moved the skeleton. This avoids head arrows reattaching to legs.
    local impactBone = nil
    local boneLocal = nil
    if actor and part and localContact and type(actor.boneName) == "string"
        and actor.boneName ~= "" then
        local visual = actor.model:FindFirstChild("Visual") or actor.model:FindFirstChild("ImportedRig") or actor.model
        local found = visual:FindFirstChild(actor.boneName, true)
        if found and found:IsA("Bone") then
            impactBone = found
            boneLocal = found.TransformedWorldCFrame:PointToObjectSpace(surface.Position)
        end
    end
    local launch = Geometry.ValidateLaunch(root, launchCandidate)
    if RunService:IsStudio() and AttackConfig.DebugLogs then
        print(("[game1][bow] hitscan_capture target=%s zone=%s surface=%s")
            :format(if actor then actor.model.Name elseif world then "world" else "none",
                if actor then actor.zone else "none", part and part.Name or "none"))
    end
    return {
        point = point,
        aimedState = feedback,
        target = if actor then actor.model else nil,
        zone = if actor then actor.zone else nil,
        contactPart = part,
        contactLocal = localContact,
        contactBone = impactBone,
        contactBoneLocal = boneLocal,
        -- For a World hit, the camera chooses an actual collision surface.
        worldHit = worldWithinRange and actor == nil,
        worldAudio = worldWithinRange and not actor and ContactCues.World("pierce",world.Instance,world.Material) or nil,
        launchLocal = if launch then root.CFrame:PointToObjectSpace(launch) else nil,
    }
end

local function releaseOrigin(character: Model, root: BasePart, localPoint: any): Vector3
    local candidate = if typeof(localPoint) == "Vector3"
        then Geometry.ValidateLaunch(root, root.CFrame:PointToWorldSpace(localPoint)) else nil
    if candidate then
        local weapon = character:FindFirstChild("EquippedWeapon")
        local name = weapon and tostring(weapon:GetAttribute("WeaponTargetBoneName") or "") or ""
        local visual = character:FindFirstChild("Visual") or character
        local bone = if name ~= "" then visual:FindFirstChild(name, true) else nil
        if bone and bone:IsA("Bone") and
            (candidate - bone.TransformedWorldCFrame.Position).Magnitude > Policy.MaxLaunchSocketError then
            candidate = nil
        end
        if candidate then
            local safeStart = root.Position + Vector3.yAxis * 1.3
            if (candidate - safeStart).Magnitude > 0.01 then
                local blocking, _, exhausted = worldContact(character, safeStart, candidate - safeStart)
                if blocking or exhausted then candidate = nil end
            end
        end
    end
    return candidate or root.Position + root.CFrame.LookVector * Policy.MinSpawnDistance + Vector3.yAxis * 1.3
end

local function canReach(character: Model, from: Vector3, point: Vector3, target: Model?,
    expectedPart: BasePart?): (boolean, any?)
    local delta = point - from
    if delta.Magnitude < 0.01 then return false, nil end
    local blocking, _, exhausted = worldContact(character, from, delta)
    if exhausted then return false, nil end
    if not blocking or blocking.Distance >= delta.Magnitude - Policy.OcclusionTolerance then
        return true, nil
    end
    -- The same static surface may be seen from a different offset by the bow.
    if expectedPart and blocking.Instance == expectedPart and not target then
        return true, nil
    end
    return false, blocking
end

local function publish(payload: any, shooter: Player)
    if not remote then return end
    local center = payload.origin
    local finish = payload.point
    local radius = math.max(Policy.VisualReplicationRadius, ContactCues.Radius(payload.contactAudio) + 16)
    local rangeSquared = radius * radius
    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        local root = character and (character:FindFirstChild("RootCollider") or character:FindFirstChild("NavigationRoot"))
        if player == shooter then
            remote:FireClient(player, payload) -- confirmation is never distance culled
        elseif root and root:IsA("BasePart") then
            local d0 = (root.Position - center).Magnitude
            local d1 = (root.Position - finish).Magnitude
            if math.min(d0 * d0, d1 * d1) <= rangeSquared then
                remote:FireClient(player, payload)
            end
        end
    end
end

-- Server applies damage immediately at the authored Release; the visual arrow
-- subsequently flies toward the FROZEN point with no collision polling.
function Service.Release(player: Player, character: Model, snapshot: any, clientAttackId: number): (boolean, number?, string?)
    local root = character:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") or player.Character ~= character
        or character:GetAttribute("LifeState") ~= "Alive"
        or string.lower(tostring(character:GetAttribute("EquippedWeaponType") or "")) ~= "bow"
        or type(snapshot) ~= "table" or typeof(snapshot.point) ~= "Vector3" then
        return false
    end
    local from = releaseOrigin(character, root, snapshot.launchLocal)
    local delta = snapshot.point - from
    if delta.Magnitude <= 0.01 then return false end
    local bowRange = math.clamp(tonumber(character:GetAttribute("AttackRadius")) or Policy.MaxDistance,
        1, Policy.MaxDistance)
    local withinRange = Range.Within(root.Position, snapshot.point, bowRange)
    local endPoint = from + delta.Unit * math.min(delta.Magnitude, bowRange)
    if withinRange then endPoint = snapshot.point end
    local target: Model? = if withinRange and snapshot.target and snapshot.target.Parent
        and snapshot.target:GetAttribute("Damageable") == true
        and snapshot.target:GetAttribute("LifeState") == "Alive"
        then snapshot.target else nil
    local allowed, blocker = canReach(character, from, endPoint, target,
        if snapshot.contactPart and snapshot.contactPart:IsA("BasePart") then snapshot.contactPart else nil)
    if not allowed and not blocker then return false end
    if not allowed and blocker then
        endPoint = blocker.Position
        target = nil
    end
    if not withinRange then target = nil end
    if target and not TestIsolation.Allows(character, target) then target = nil end

    local hitPart: BasePart? = if allowed and withinRange and snapshot.contactPart
        and snapshot.contactPart:IsA("BasePart") and snapshot.contactPart.Parent
        then snapshot.contactPart else nil
    local localPoint = if hitPart then snapshot.contactLocal else nil
    if target and (not hitPart or not hitPart:IsDescendantOf(target)) then
        -- Head/body damage still occurs; never fake an arrow on the hitbox.
        hitPart = nil
        localPoint = nil
    end
    if not target and not snapshot.worldHit then
        hitPart = nil
        localPoint = nil
    end
    if not allowed and blocker then
        hitPart = if blocker.Instance:IsA("BasePart") then blocker.Instance else nil
        localPoint = if hitPart then safeLocalContact(hitPart, blocker.Position) else nil
    end

    -- Final ownership guard covers world contacts and bow-side blockers alike.
    if hitPart and not Contact.CanEmbed(hitPart, target) then
        hitPart = nil
        localPoint = nil
    end

    -- A valid shot, including a miss or world contact, consumes exactly one
    -- arrow. No damage, visual or contact audio exists before this debit.
    local slug, arrowRow, speed = Factory.ActiveDefinition()
    local spent, reason = Ammo.Spend(player, character)
    if not spent then return false, nil, reason end
    shotSerial += 1
    local flightSeconds = math.max(0.02, (endPoint - from).Magnitude / speed)
    local payload = {
        schemaVersion = 1,
        shotId = shotSerial,
        shooterUserId = player.UserId,
        clientAttackId = clientAttackId,
        origin = from,
        point = endPoint,
        launchedAt = Workspace:GetServerTimeNow(),
        duration = flightSeconds,
        arrowSlug = slug,
        penetrationStuds = if arrowRow then arrowRow.penetrationStuds else 0.12,
        hitPart = hitPart,
        hitLocal = localPoint,
        hitBone = if target then snapshot.contactBone else nil,
        hitBoneLocal = if target then snapshot.contactBoneLocal else nil,
        target = target,
        zone = if target then snapshot.zone else nil,
    }
    -- Coordinates and hit bone were captured before damage can initiate Death.
    -- Publish actor attachment only after the damage authority accepts contact.
    local damageDealt = 0
    local accepted = false
    if target then
        local headshot = snapshot.zone == "head"
        local damage = math.max(0, tonumber(character:GetAttribute("Damage")) or 0)
        local _killed
        damageDealt, _killed, accepted = DamageService.Apply(character, target,
            damage * (if headshot then AttackConfig.HeadshotDamageMultiplier else 1), headshot, false, true)
        if accepted then
            payload.contactAudio = ContactCues.Actor("pierce")
            target:SetAttribute("LastHitZone", if headshot then "head" else "body")
            target:SetAttribute("LastHeadshot", headshot)
            HitEffectService.Publish(character, target, target:GetAttribute("LastCritical") == true, snapshot.point)
        else
            target = nil
            hitPart = nil
            payload.target = nil
            payload.zone = nil
            payload.hitPart = nil
            payload.hitLocal = nil
            payload.hitBone = nil
            payload.hitBoneLocal = nil
        end
    end
    -- Never publish sound for a miss, rejected actor or an out-of-range surface.
    if not allowed and blocker then
        payload.contactAudio = ContactCues.World("pierce",blocker.Instance,blocker.Material)
    elseif allowed and withinRange and snapshot.worldHit and not target then
        payload.contactAudio = snapshot.worldAudio
    end
    publish(payload, player)
    if not accepted then
        CombatFeedbackService.PublishAttackOutcome(character, snapshot.aimedState, true)
    end
    if not target and hitPart and LandscapeSwayService then
        task.delay(flightSeconds, function()
            if hitPart and hitPart.Parent then
                LandscapeSwayService.Impact(hitPart, endPoint, delta.Unit)
            end
        end)
    end
    if RunService:IsStudio() and AttackConfig.DebugLogs then
        print(("[game1][bow] hitscan_release id=%d result=%s zone=%s visual=%s")
            :format(shotSerial, if target then target.Name else "world", tostring(payload.zone),
                if hitPart then hitPart.Name else "no-embedded-arrow"))
    end
    return true, damageDealt
end

function Service.Start()
    if started then return end
    started = true
    Factory.PublishActiveTemplate()
    local folder = ReplicatedStorage:FindFirstChild("Game1Remotes")
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = "Game1Remotes"
        folder.Parent = ReplicatedStorage
    end
    local existing = folder:FindFirstChild("BowShotVisual")
    if existing and not existing:IsA("RemoteEvent") then error("BowShotVisual must be RemoteEvent") end
    remote = existing or Instance.new("RemoteEvent")
    remote.Name = "BowShotVisual"
    remote.Parent = folder
end

return table.freeze(Service)
