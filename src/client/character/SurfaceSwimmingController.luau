-- M771: called by the existing movement PreSimulation owner, not a scheduler.
-- The ordinary AirController supplies horizontal motion/upright balance;
-- only our own surface geometry and one mass-scaled vertical force float the rig.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterShared = Shared:WaitForChild("character")
local Policy = require(CharacterShared:WaitForChild("SurfaceSwimmingPolicy"))
local CharacterConfig = require(CharacterShared:WaitForChild("CharacterConfig"))
local MovementConfig = require(CharacterShared:WaitForChild("CharacterMovementConfig"))
local Options = require(Shared:WaitForChild("GameOptions"))
local Index = require(Shared:WaitForChild("world"):WaitForChild("WaterSwimIndex"))
local settings = Options.PlayerSwimmingSettings()
local Swim = {}
local force, attachment, boundAir, originalMomentum
local level, previousPosition, startedAt, immersion
local jumpOriginY, jumpSurfaceY, jumpImmersion

local function attribute(character, name, value)
    if character:GetAttribute(name) ~= value then character:SetAttribute(name,value) end
end

function Swim.Reset()
    if force then force:Destroy();force=nil end
    if attachment then attachment:Destroy();attachment=nil end
    if boundAir and boundAir.Parent then boundAir.MaintainLinearMomentum = originalMomentum end
    boundAir, originalMomentum = nil,nil
    level, previousPosition, startedAt, immersion = nil,nil,nil,nil
    jumpOriginY, jumpSurfaceY, jumpImmersion = nil,nil,nil
end

local function stop(character, position)
    if level ~= nil then Swim.Reset() end
    previousPosition = position
    attribute(character,"Swimming",false)
    return false
end

function Swim.IsJumpSuspended()
    return jumpOriginY ~= nil
end

function Swim.BeginJump(character, nav)
    local origin, surface, depth = nav.Position.Y, level, immersion
    Swim.Reset()
    jumpOriginY, jumpSurfaceY, jumpImmersion = origin, surface, depth
    attribute(character,"Swimming",false)
end

function Swim.Update(character, nav, manager, air, groundSensor, direction, dt)
    if not settings.enabled or nav.Anchored then
        Swim.Reset()
        return stop(character,nav.Position)
    end
    local position = nav.Position
    local velocity = nav.AssemblyLinearVelocity
    local offset = tonumber(character:GetAttribute("NavigationCenterOffset")) or CharacterConfig.NavigationCenterOffset
    local feet = position.Y - offset
    local floorY = nil
    if groundSensor.SensedPart and groundSensor.HitNormal.Y > 0.35 then floorY=groundSensor.HitFrame.Position.Y end
    local returnLevel, returnImmersion = nil,nil
    if jumpOriginY ~= nil then
        local landed = floorY ~= nil and feet <= floorY + Policy.ShoreTolerance and velocity.Y <= 0
        if Policy.JumpSuspended(position.Y,velocity.Y,jumpOriginY,landed) then
            return stop(character,position)
        end
        if not landed then returnLevel,returnImmersion = jumpSurfaceY,jumpImmersion end
        jumpOriginY,jumpSurfaceY,jumpImmersion = nil,nil,nil
    end
    local moving = direction.Magnitude > 0.001
    local desiredImmersion = if moving then settings.moveImmersionStuds else settings.idleImmersionStuds
    local nextImmersion = Policy.SmoothImmersion(immersion or returnImmersion,desiredImmersion,dt)
    local previousFeet = nil
    if previousPosition then
        local dx,dz = position.X-previousPosition.X,position.Z-previousPosition.Z
        -- Discard a prior sample after a teleport rather than acquire a layer
        -- that was never crossed at this XZ position.
        if dx*dx+dz*dz <= 64 and previousPosition.Y-position.Y <= 64 then previousFeet=previousPosition.Y-offset end
    end
    local predictedFeet = feet + math.min(0,velocity.Y*dt-Workspace.Gravity*dt*dt/2)
    local trackedLevel = level or returnLevel
    local lo,hi = Policy.EntryBand(feet,predictedFeet,previousFeet,trackedLevel,
        if trackedLevel ~= nil then math.max(Policy.ShoreImmersion,nextImmersion) else Policy.ShoreImmersion)
    if trackedLevel ~= nil then
        -- Signed depth may place the feet above the surface; retain contact
        -- only while tracking an acquired plane (including jump return).
        lo = math.min(lo,feet+math.min(0,nextImmersion)-Policy.EntryDepthSlack,
            trackedLevel-Policy.EntryTolerance)
    end
    previousPosition = position
    local nextLevel = Index.HeightAt(position,lo,hi)
    if not nextLevel then return stop(character,position) end
    if Policy.IsShallow(nextLevel,floorY,Policy.ShoreImmersion) then return stop(character,position) end
    if not force then
        attachment = Instance.new("Attachment")
        attachment.Name = "Game1SwimForceAttachment"
        attachment.Parent = nav
        force = Instance.new("VectorForce")
        force.Name = "Game1SwimBuoyancy"
        force.Attachment0 = attachment
        force.RelativeTo = Enum.ActuatorRelativeTo.World
        force.ApplyAtCenterOfMass = true
        force.Parent = nav
        boundAir,originalMomentum = air,air.MaintainLinearMomentum
        air.MaintainLinearMomentum = false
        startedAt = os.clock()
    end
    level,immersion = nextLevel,nextImmersion
    local target = Policy.TargetY(level,offset,immersion,settings.bobAmplitude,settings.bobPeriod,os.clock()-startedAt)
    local vy, acceleration = Policy.Vertical(position.Y,velocity.Y,target,Workspace.Gravity,dt)
    if vy ~= velocity.Y then nav.AssemblyLinearVelocity = Vector3.new(velocity.X,vy,velocity.Z) end
    force.Force = Vector3.new(0,nav.AssemblyMass*acceleration,0)
    manager.ActiveController = air
    manager.MovingDirection = direction
    manager.BaseMoveSpeed = MovementConfig.RobloxSpeedAtRunMultiplier(character:GetAttribute("CharacterArchetype"),
        character:GetAttribute("RunSpeed"),settings.speedMultiplier)
        * math.clamp(tonumber(character:GetAttribute("SkillMoveMultiplier")) or 1,0,1)
    if direction.Magnitude > 0.001 then manager.FacingDirection = direction.Unit end
    attribute(character,"AnimationAirborne",false)
    attribute(character,"AnimationMovementDirection","Forward")
    attribute(character,"Swimming",true)
    attribute(character,"MovementState",if moving then "SwimMove" else "SwimIdle")
    return true
end

return Swim
