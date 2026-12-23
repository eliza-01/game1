-- One bounded scheduled callback per active fishing session. No idle polling.
local Cycle={}
function Cycle.Create(profile, clock, hooks, animation, random)
    local running,timer,tugs=false,nil,0
    local targetTugs,firstBiteDelay
    local cycle={}
    local function stop(reason)
        if not running then return end
        running=false
        if timer then clock.cancel(timer);timer=nil end
        hooks.stop(reason)
    end
    local function nextStep(ms,callback)
        if not running then return end
        timer=clock.delay(ms/1000,function()
            timer=nil
            if not running then return end
            local ok,err=pcall(function()
                if not hooks.valid() then stop("interrupted");return end
                callback()
            end)
            if not ok then
                stop("error")
                warn("[game1][fishing] cycle failed: "..tostring(err))
            end
        end)
    end
    local cast,tug
    -- Delays are post-animation pauses. No phase can truncate another clip.
    tug=function()
        tugs+=1
        hooks.tug(tugs)
        if not running then return end
        hooks.phase("control")
        nextStep(animation.control.durationMs,function()
            if tugs>=targetTugs then
                hooks.phase("pull")
                nextStep(animation.pull.durationMs,function()
                    if not hooks.result() then stop("result_stopped");return end
                    hooks.phase("end")
                    nextStep(animation["end"].durationMs+profile.NextCastDelayMs,cast)
                end)
            else
                hooks.phase("wait")
                nextStep(profile.TugIntervalMs,tug)
            end
        end)
    end
    cast=function()
        tugs=0
        -- Sample both independently, only once per cast, including repeats.
        targetTugs=random:NextInteger(profile.TugCountMin,profile.TugCountMax)
        firstBiteDelay=random:NextInteger(profile.FirstBiteDelayMinMs,profile.FirstBiteDelayMaxMs)
        hooks.phase("fly")
        nextStep(animation.fly.durationMs,function()
            hooks.bobber()
            hooks.phase("wait")
            nextStep(firstBiteDelay,tug)
        end)
    end
    function cycle.Start()
        if running then return end
        running=true
        cast()
    end
    cycle.Stop=stop
    return table.freeze(cycle)
end
return table.freeze(Cycle)
