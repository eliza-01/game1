-- Cosmetic-only deadband; damage aim is deliberately not a consumer.
local Policy = {}
local POSITION_EPSILON = 0.15
local DIRECTION_COS = math.cos(math.rad(0.35))
local KEEPALIVE = 0.5

function Policy.Changed(previousOrigin, previousDirection, origin, direction)
    return not previousOrigin or not previousDirection
        or (origin - previousOrigin).Magnitude >= POSITION_EPSILON
        or previousDirection:Dot(direction) < DIRECTION_COS
end

function Policy.ShouldSend(state, sequence, now, interval, origin, direction)
    if sequence ~= state.sequence then return true end
    local elapsed = now - state.sentAt
    if elapsed < interval then return false end
    return elapsed >= KEEPALIVE or Policy.Changed(state.origin, state.direction, origin, direction)
end

function Policy.Record(state, sequence, now, origin, direction)
    state.sequence, state.sentAt = sequence, now
    state.origin, state.direction = origin, direction
end
return table.freeze(Policy)
