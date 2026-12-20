-- Local owner for one non-looped accepted cast clip, using the existing Animator.
local Playback = {}

function Playback.Create(track, speed, seconds, clock, onStarted, terminalGrace)
    if track.IsPlaying or type(seconds)~="number" or not (seconds>0 and seconds<=3600)
        or type(speed)~="number" or not (speed>0 and speed<math.huge) then return nil end
    local endsAt=clock()+seconds
    local expiresAt=endsAt+(terminalGrace or 0)
    local startAt, terminal, stopVisual, reverseEndsAt
    local held, stopped = false, false

    local function step(delta)
        local now=clock()
        if stopped then return false end
        if reverseEndsAt then return now < reverseEndsAt and track.IsPlaying end
        if now>=expiresAt then return false end
        if held then return track.IsPlaying end
        if not startAt then
            if now>=endsAt then return true end -- do not start a late load after the cast
            if track.IsPlaying then return false end -- another owner claimed it while loading
            local length=track.Length
            if not (length>.01 and length<math.huge) then return true end
            terminal=length-math.min(.001,length*.05)
            track.Looped=false
            track:Play(.06,1,speed)
            if not track.IsPlaying then return false end
            startAt=now
            if onStarted then
                local ok, stop = pcall(onStarted)
                if ok then
                    if type(stop)=="function" then stopVisual=stop end
                else
                    warn("[game1][skills] cast animation visual: " .. tostring(stop))
                end
            end
            return true
        end

        local playing=track.IsPlaying
        local time=math.max(0,track.TimePosition)
        if (playing and time+math.max(0,delta)*speed >= terminal)
            or now-startAt >= terminal/speed then
            -- Sample inside the clip boundary; the exact length can make Roblox
            -- naturally stop a non-looped track on the same animator step.
            if not playing then track:Play(0,1,0) end
            track:AdjustSpeed(0)
            track.TimePosition=terminal
            track:AdjustWeight(1,0)
            held=true
            return true
        end
        return playing
    end

    return {
        Step=step,
        Reverse=function()
            if stopped or not terminalGrace or not startAt or reverseEndsAt or clock()>=expiresAt then return nil end
            -- Continue from the visible pose, normally the held final sample.
            -- Do not reset the existing Animator track on arrival.
            local position = if held then terminal else math.clamp(track.TimePosition,0,terminal)
            if position<=0.001 then return nil end
            if not track.IsPlaying then track:Play(0,1,0) end
            if not track.IsPlaying then return nil end
            track.TimePosition=position
            track:AdjustSpeed(-speed)
            local window=position/speed + .12
            reverseEndsAt=clock()+window
            return window
        end,
        Stop=function(fade)
            if stopped then return end
            stopped=true
            if stopVisual then
                local close = stopVisual
                stopVisual=nil
                local ok, err=pcall(close)
                if not ok then warn("[game1][skills] cast animation visual cleanup: " .. tostring(err)) end
            end
            if startAt and track.IsPlaying then track:Stop(fade) end
        end,
    }
end

return table.freeze(Playback)
