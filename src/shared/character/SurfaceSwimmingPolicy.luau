-- M771: pure world-Y policy for custom surfaces. No Terrain swimming state.
local Policy = {}
Policy.MinimumUpY = 0.99 -- Water Tuner also supports decorative walls/steep faces.
Policy.EntryTolerance = 0.03
Policy.ShoreTolerance = 0.15
Policy.EntryDepthSlack = 0.6
Policy.LowerTolerance = 0.25
-- Pose tuning must not change the shallow-water transition or chatter at idle/move.
Policy.ShoreImmersion = 2.2

function Policy.SmoothImmersion(current, target, dt)
    if current == nil then return target end
    return current + (target-current)*(1-math.exp(-8*math.max(0,dt)))
end

function Policy.JumpVelocity(landVelocity, swimHeightMultiplier)
    return landVelocity * math.sqrt(swimHeightMultiplier)
end

function Policy.JumpSuspended(y, velocityY, originY, landed)
    return velocityY > 0 or (not landed and y > originY + Policy.EntryTolerance)
end

function Policy.SurfaceHeight(centerX, centerY, centerZ, nx, ny, nz, x, z)
    if ny < Policy.MinimumUpY then return nil end
    return centerY - (nx * (x-centerX) + nz * (z-centerZ)) / ny
end

function Policy.EntryBand(feetY, predictedFeetY, previousFeetY, activeLevel, immersion)
    local low = math.min(feetY, predictedFeetY) - Policy.EntryTolerance
    local high = math.max(feetY + immersion + Policy.EntryDepthSlack, previousFeetY or feetY)
    if activeLevel then
        -- Keep a previously acquired water plane during entry overshoot, but
        -- never acquire an unrelated surface far above the character.
        high = math.max(high, activeLevel + Policy.EntryDepthSlack)
    end
    return low, high
end

function Policy.IsShallow(level, floorY, immersion)
    return floorY ~= nil and floorY >= level - immersion + Policy.ShoreTolerance
end

function Policy.TargetY(level, navigationOffset, immersion, amplitude, period, seconds)
    return level + navigationOffset - immersion + amplitude * math.sin(seconds * 2 * math.pi / period)
end

function Policy.Vertical(y, vy, target, gravity, dt)
    -- Limit entry overshoot before physics; never move/pivot the rig per frame.
    -- Account for the next step's possible downward acceleration conservatively.
    dt = math.max(dt, 0.001)
    local lower = target - Policy.LowerTolerance
    local minVelocity = math.min(0, (lower-y)/dt)
    local limited = math.max(vy, minVelocity)
    local desired = math.max(-8, math.min(8, (target-y)*7))
    local acceleration = math.max(-gravity, math.min(gravity*2, (desired-limited)*10))
    if y <= lower or y+limited*dt+math.min(0,acceleration)*dt*dt/2 < lower then
        acceleration = math.max(0, acceleration)
    end
    return limited, gravity + acceleration
end

return Policy
