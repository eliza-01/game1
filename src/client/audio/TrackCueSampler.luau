-- Read-only normalized clock for selected animation owners. No asset loads,
-- seeks or mutation of presentation. A handoff keeps the logical phase.
local Audio = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("audio")
local Clock = require(Audio:WaitForChild("SoundMarkerClock"))
local Sampler = {}
local STEP_PHASE_SLACK = .12 -- seconds, not a fraction of the clip
local STEP_MAX_AGE = .20
local STEP_HITCH = .12
function Sampler.Asset(track)
    return track and track.Animation and tostring(track.Animation.AnimationId):match("(%d+)$") or ""
end
function Sampler.Step(state, track, row, dt, mode, fresh, restarted, visit, playKey, terminal, weapon)
    -- Natural one-shot completion between ticks (never a full interrupted
    -- clip). The old owner and old filter are retained only for this edge.
    if state.track and state.row and state.phase and state.length > 0 and state.speed > 0
        and not state.looped and not state.track.IsPlaying
        and state.row.slot ~= "death" and state.row.slot ~= "swim_death"
        and state.phase + (dt + .02) * state.speed / state.length >= 1 then
        Clock.Visit(state.row.markers,state.phase,1,false,1,false,function(marker)
            if state.mode == "steps" and marker.event ~= "step" then return end
            if marker.event == "step" then return end -- never synthesize an unobserved foot contact
            visit(marker, state.weapon)
        end)
    end
    if not track or not row or not track.IsPlaying or track.Length <= 0 then
        state.track, state.row, state.phase, state.playKey, state.weapon = nil, nil, nil, nil, nil
        return
    end
    local phase = math.clamp(track.TimePosition / track.Length, 0, 1)
    local speed = track.Speed
    local same = state.row == row and state.phase ~= nil and state.playKey == playKey
    local previous = same and state.phase or nil
    local rate = speed / track.Length
    -- AdjustSpeed may have changed between samples. Use the larger observed
    -- rate in the same direction, and a small wall-time allowance for frame
    -- ordering, never a fixed percentage of the animation.
    local oldRate = same and state.length > 0 and state.speed / state.length or rate
    local magnitude = math.max(math.abs(rate), math.abs(oldRate))
    if not same or state.track ~= track or oldRate * rate < 0 then magnitude = math.abs(rate) end
    local travel = (rate < 0 and -1 or 1) * magnitude * dt
    local locomotion = track.Looped and (row.slot == "walk" or row.slot == "run")
    local tolerance = magnitude * .02 + .0001
    -- Replicated/quantized phase can arrive several frames late. Relax only
    -- continuous locomotion, not a new play or attack bounce. Large
    -- phase discontinuities still fail the speed-dependent bound.
    if locomotion and same and state.track == track and not restarted then
        tolerance = math.max(tolerance, math.min(magnitude * STEP_PHASE_SLACK, .10) + .0001)
    end
    local lastStep
    local function emit(marker)
        if mode == "steps" and marker.event ~= "step" then return end
        if marker.event == "step" then
            if mode ~= "nonsteps" then
                local age = rate < 0 and marker.time - phase or phase - marker.time
                if age < 0 and track.Looped then age = age + 1 end
                -- Discard contacts that are already too old after a frame hitch.
                if age >= 0 and age <= magnitude * STEP_MAX_AGE + .0001 then
                    if dt > STEP_HITCH then lastStep = marker else visit(marker) end
                end
            end
            return
        end
        visit(marker, weapon)
    end
    if terminal and (row.slot == "death" or row.slot == "swim_death") then
        if same and state.track == track and not fresh and previous < 1 then
            Clock.Visit(row.markers, previous, 1, false, 1, false, emit)
        end
        phase = 1
    elseif speed > 0 then
        -- Repeated native/sampler handoffs are not new plays. A genuinely
        -- restarted cached track can still emit its time-zero cue.
        local newPlay = not fresh and (restarted and (not same or state.track == track)
            or not same and (state.track ~= track or state.playKey ~= playKey))
        Clock.Visit(row.markers, previous, phase, track.Looped and row.slot ~= "death" and row.slot ~= "swim_death", travel, newPlay, function(marker)
            if not (newPlay and not restarted and marker.event == "step" and not locomotion) then emit(marker) end
        end, tolerance)
    elseif speed < 0 and track.Looped and (row.slot == "walk" or row.slot == "run") then
        -- Same crossing policy in reverse, only foot contacts, never bounce.
        Clock.Visit(row.markers, previous, phase, true, travel, false, function(marker)
            if marker.event == "step" then emit(marker) end
        end, tolerance)
    end
    -- After a real hitch keep only the newest fresh contact. During normal
    -- sampling every crossed fresh marker is allowed (including layers).
    if lastStep then visit(lastStep) end
    state.track, state.row, state.phase, state.playKey = track, row, phase, playKey
    state.length, state.speed, state.looped, state.mode, state.weapon = track.Length, speed, track.Looped, mode, weapon
end
return table.freeze(Sampler)
