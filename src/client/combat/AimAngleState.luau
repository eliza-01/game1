-- Presentation only: live tracking and a finite, monotone return to neutral.
-- No Bone, Animator, attack deadline, input, or networking ownership here.
local Angles = {}

function Angles.New()
    return {yaw = 0, pitch = 0, tracking = false}
end

function Angles.Reset(state)
    state.yaw, state.pitch, state.tracking = 0, 0, false
    state.releaseAt, state.releaseYaw, state.releasePitch = nil, nil, nil
end

function Angles.Step(state, now, dt, desiredYaw, desiredPitch, active, response, exitSeconds)
    if active then
        -- An accepted next attack interrupts the return from the CURRENT value.
        -- Never restore the previously captured attack angle.
        state.releaseAt = nil
        state.tracking = true
        local blend = 1 - math.exp(-math.max(1, response) * math.max(0, dt))
        -- This is a bounded joint offset, not a circular world heading.
        -- Crossing +135/-135 through 180 would twist the torso backwards.
        -- Linear interpolation stays inside the allowed joint envelope.
        state.yaw = state.yaw + (desiredYaw - state.yaw) * blend
        state.pitch = state.pitch + (desiredPitch - state.pitch) * blend
    else
        if state.tracking then
            state.tracking = false
            -- Use the last actually applied angle, not a bone snapshot. Anchor
            -- at the first inactive sample, even if a gameplay timer ran late.
            state.releaseAt = now
            state.releaseYaw = math.atan2(math.sin(state.yaw), math.cos(state.yaw))
            state.releasePitch = state.pitch
        end
        if state.releaseAt then
            local alpha = exitSeconds > 0 and math.clamp((now - state.releaseAt) / exitSeconds, 0, 1) or 1
            local remaining = 1 - alpha * alpha * (3 - 2 * alpha)
            state.yaw = state.releaseYaw * remaining
            state.pitch = state.releasePitch * remaining
            if alpha >= 1 then
                state.releaseAt = nil
                state.releaseYaw, state.releasePitch = nil, nil
            end
        end
    end
    return state.yaw, state.pitch
end

return Angles
