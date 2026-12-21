-- Local approach intent. This plans only a short straight ordinary movement
-- step; the existing physics owner and server attack remain authoritative.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Combat = Shared:WaitForChild("combat")
local Config = require(Combat:WaitForChild("AttackConfig"))
local BowRange = require(Combat:WaitForChild("BowRangeGeometry"))
local Character = require(Shared:WaitForChild("character"):WaitForChild("CharacterConfig"))

local Approach = {}
local SAMPLE_INTERVAL = .10
local MAX_PREVIEW = 3

function Approach.New()
    local nextSample = 0
    local lastActor, lastTarget, lastWeapon, lastInRange
    local direction, canAttack = nil, false
    local travel = RaycastParams.new()
    travel.FilterType = Enum.RaycastFilterType.Exclude
    travel.RespectCanCollide = true
    local sight = RaycastParams.new()
    sight.FilterType = Enum.RaycastFilterType.Exclude

    local state = {}
    function state.Clear()
        nextSample = 0
        lastActor, lastTarget, lastWeapon, lastInRange = nil, nil, nil, nil
        direction, canAttack = nil, false
    end

    local function path(actor, target, delta)
        local body = actor:FindFirstChild("NavigationRoot")
        if not body or not body:IsA("BasePart") or body.Anchored then return nil end
        local flat = Vector3.new(delta.X,0,delta.Z)
        if flat.Magnitude <= .05 then return nil end
        local forward = flat.Unit
        local step = forward * math.min(flat.Magnitude, MAX_PREVIEW)
        travel.FilterDescendantsInstances = {actor,target}
        travel.CollisionGroup = body.CollisionGroup
        if Workspace:Blockcast(body.CFrame, body.Size, step, travel) then return nil end
        -- Missing/unstreamed floor is not permission to run into a gap.
        local floor = body.Position + step - Vector3.new(0,Character.NavigationCenterOffset,0)
        local rise = Character.NavigationHipHeight
        local ground = Workspace:Raycast(floor + Vector3.new(0,rise,0), Vector3.new(0,-2*rise,0), travel)
        if not ground or ground.Normal.Y < .7 or ground.Material == Enum.Material.Water then return nil end
        return forward
    end

    function state.Update(now, actor, target, root, targetRoot, point, allowTravel)
        local weapon = actor:GetAttribute("EquippedWeaponType")
        if actor ~= lastActor or target ~= lastTarget or weapon ~= lastWeapon then
            state.Clear()
            lastActor, lastTarget, lastWeapon = actor, target, weapon
        end
        local bow = string.lower(tostring(weapon or "")) == "bow"
        local radius = math.clamp(tonumber(actor:GetAttribute("AttackRadius")) or Config.Range, 1, Config.MaxAimDistance)
        local delta = targetRoot.Position - root.Position
        local horizontalSq = delta.X * delta.X + delta.Z * delta.Z
        local inRange = if bow then BowRange.Within(root.Position, point, radius)
            else horizontalSq <= radius * radius
                and math.abs(delta.Y) <= math.max(1.5,root.Size.Y*.5) + Config.MeleeVerticalPadding + targetRoot.Size.Y*.5
        -- Invalidate the prior permission at a real range/manual edge, but
        -- keep the same ray budget even if input jitters at the threshold.
        if inRange ~= lastInRange then
            lastInRange = inRange
            direction, canAttack = nil, false
        end
        if not allowTravel then direction = nil end
        if now >= nextSample then
            nextSample = now + SAMPLE_INTERVAL
            direction, canAttack = nil, false
            if inRange then
                local camera = Workspace.CurrentCamera
                local origin = if bow then (camera and camera.CFrame.Position)
                    else root.Position + Vector3.new(0,math.min(1,root.Size.Y*.25),0)
                if origin then
                    sight.FilterDescendantsInstances = {actor}
                    sight.RespectCanCollide = not bow
                    local contact = if bow then point else targetRoot.Position
                    local hit = Workspace:Raycast(origin, contact-origin, sight)
                    canAttack = hit == nil or hit.Instance:IsDescendantOf(target)
                end
            elseif allowTravel then
                direction = path(actor,target,delta)
            end
        end
        -- Recheck the cheap range each render: a stale sample cannot drive a
        -- near bow into melee or begin an attack after its target leaves range.
        if inRange then return nil,canAttack end
        return (if allowTravel then direction else nil),false
    end
    return state
end

return table.freeze(Approach)
