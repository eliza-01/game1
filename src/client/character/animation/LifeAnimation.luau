local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local DeathAnimationPolicy = require(Shared:WaitForChild("combat"):WaitForChild("DeathAnimationPolicy"))
local AnimationResolver = require(script.Parent:WaitForChild("AnimationResolver"))

local LifeAnimation = {}
local LIFE_LOAD_SECONDS = 8
local RETRY_SECONDS = 0.25

function LifeAnimation.new(actions)
    local lifecycle = {}
    local character: Model? = nil
    local lifeTransition = false
    local lastLifeState = "Alive"
    local deathTrack: AnimationTrack? = nil
    local deathTerminalPoseHeld = false
    local deathTerminalReported = false
    local reviveTrack: AnimationTrack? = nil
    local reviveTerminalPoseHeld = false
    local lifeRequest = nil
    local revealAfterEvaluation = false
    local awaitingRevivePose = false
    local reviveReportPending = false

    function lifecycle.Bind(model: Model)
        character = model
        lifeTransition = tostring(model:GetAttribute("LifeState") or "Alive") ~= "Alive"
    end

    function lifecycle.Clear()
        character = nil
        lifeTransition = false
        lastLifeState = "Alive"
        deathTrack = nil
        deathTerminalPoseHeld = false
        deathTerminalReported = false
        reviveTrack = nil
        reviveTerminalPoseHeld = false
        lifeRequest = nil
        revealAfterEvaluation = false
        awaitingRevivePose = false
        reviveReportPending = false
    end

    function lifecycle.IsTransitioning(): boolean
        return lifeTransition
    end

    function lifecycle.HasHold(): boolean
        return deathTrack ~= nil or reviveTrack ~= nil
    end

    function lifecycle.IsTrack(track: AnimationTrack): boolean
        return track == deathTrack or track == reviveTrack
    end

    function lifecycle.ForgetTrack(track: AnimationTrack?)
        if track == deathTrack then deathTrack = nil end
        if track == reviveTrack then reviveTrack = nil end
    end

    function lifecycle.ReleaseHold()
        -- A new action may already own the action slot. Retire only the life hold.
        if deathTrack and deathTrack.IsPlaying then deathTrack:Stop(0.10) end
        if reviveTrack and reviveTrack.IsPlaying then reviveTrack:Stop(0.10) end
        deathTrack = nil
        reviveTrack = nil
        deathTerminalPoseHeld = false
        reviveTerminalPoseHeld = false
        print("[game1][animation-life] successor ready; life pose released")
    end

    local function notifyDeathTerminalReached(boundCharacter: Model)
        if deathTerminalReported or character ~= boundCharacter or not boundCharacter.Parent then return end
        local remotes = ReplicatedStorage:FindFirstChild("Game1Remotes")
        local event = remotes and remotes:FindFirstChild("DeathTerminalReached")
        if event and event:IsA("RemoteEvent") then
            deathTerminalReported = true
            event:FireServer(boundCharacter)
        end
    end

    local function notifyReviveAnimationFinished(boundCharacter: Model, visualReady: boolean): boolean
        if character ~= boundCharacter or tostring(boundCharacter:GetAttribute("LifeState") or "") ~= "Reviving" then return false end
        local remotes = ReplicatedStorage:FindFirstChild("Game1Remotes")
        local remote = remotes and remotes:FindFirstChild("ReviveAnimationFinished")
        if remote and remote:IsA("RemoteEvent") then
            remote:FireServer(boundCharacter, visualReady)
            return true
        end
        return false
    end

    local function playBaseLifeAction(slot: string)
        actions.StopSocial()
        -- Resolve once per life transition; no asynchronous Stopped callback can
        -- release the new character or retire a pose before its successor is ready.
        lifeRequest = { slot = slot, deadline = os.clock() + LIFE_LOAD_SECONDS, nextProbe = 0,
            waterDeath = slot == "death" and (character:GetAttribute("Swimming") == true or character:GetAttribute("DeathInWater") == true) }
    end

    local function playDeath()
        deathTerminalPoseHeld = false
        deathTerminalReported = false
        playBaseLifeAction("death")
    end

    local function stepLifeRequest(cache)
        local request = lifeRequest
        local boundCharacter = character
        if not request or not boundCharacter then return end
        local now = os.clock()
        if now < request.nextProbe then return end
        request.nextProbe = now + RETRY_SECONDS
        if cache then
            if not request.descriptor then
                if request.waterDeath or (request.slot == "death" and not request.waterFallback and boundCharacter:GetAttribute("DeathInWater") == true) then
                    request.descriptor = AnimationResolver.Resolve(boundCharacter, "base", nil, "swim_death")
                    request.waterDeath = request.descriptor ~= nil
                    if not request.descriptor then request.waterFallback = true end
                end
                request.descriptor = request.descriptor or AnimationResolver.Resolve(boundCharacter, "base", nil, request.slot)
            end
            request.track = request.track or (request.descriptor and cache:Get(request.descriptor))
        end
        local track = request.track
        if cache and cache:IsLoaded(track) then
            local slot = request.slot
            -- Start at full weight before retiring any existing pose. The same
            -- terminal latch is used for death and revive; no second pose owner.
            local oldAction, wasComposed = actions.GetCurrent()
            DeathAnimationPolicy.Start(track, actions.PlaybackScale(slot, track.Animation and track.Animation.AnimationId))
            if oldAction ~= track or wasComposed then actions.StopCurrent(0) end
            if deathTrack and deathTrack ~= track and deathTrack.IsPlaying then deathTrack:Stop(0) end
            if reviveTrack and reviveTrack ~= track and reviveTrack.IsPlaying then reviveTrack:Stop(0) end
            actions.Adopt(track, slot)
            boundCharacter:SetAttribute("AnimationActionEndsAt", nil)
            boundCharacter:SetAttribute("AnimationActionSlot", slot)
            boundCharacter:SetAttribute("AnimationActionClip", tostring(request.descriptor.clipId or ""))
            actions.PublishPlaybackPercent(slot)
            lifeRequest = nil
            if slot == "death" then
                deathTrack = track
                reviveTrack = nil
                boundCharacter:SetAttribute("DeathAnimationStartedAt", now)
                boundCharacter:SetAttribute("DeathTerminalPoseHeld", false)
            else
                deathTrack = nil
                reviveTrack = track
                reviveTerminalPoseHeld = false
                revealAfterEvaluation = true
            end
            print(("[game1][animation-life] %s ready · %s · length %.3f"):format(slot, tostring(request.descriptor.animationId), track.Length))
        elseif now >= request.deadline and not request.reported then
            if request.waterDeath and not request.waterFallback then
                -- Missing/failed water assets cannot stall the normal death flow.
                request.waterDeath, request.waterFallback = false, true
                request.descriptor, request.track = nil,nil
                request.deadline = now + LIFE_LOAD_SECONDS
                warn("[game1][swimming] swim_death unavailable; using ordinary death")
                return
            end
            request.reported = true
            warn(("[game1][animation-life] %s not ready after %ds · %s"):format(request.slot, LIFE_LOAD_SECONDS,
                tostring(request.descriptor and request.descriptor.animationId or "no descriptor/Animator")))
            if request.slot == "revive" then
                -- A failed visual may not indefinitely disable a returned player.
                lifeRequest = nil
                reviveReportPending = true
                if boundCharacter:GetAttribute("LifeState") == "Alive" then
                    lifeTransition = false
                    actions.RefreshLoop()
                end
            end
            -- Death keeps its prior pose and retries; never fabricate the terminal edge.
        end
    end

    local function maintainDeathTerminalPose(deltaTimeSim: number)
        local boundCharacter = character
        local track = deathTrack
        if not boundCharacter or not track then return end
        local state = boundCharacter:GetAttribute("LifeState")
        if state ~= "Dying" and state ~= "DeathIdle" then return end
        if not deathTerminalPoseHeld then
            local step = if state == "DeathIdle" then track.Length / math.max(0.01, track.Speed) else deltaTimeSim
            local reached, terminalTime = DeathAnimationPolicy.LatchVisibleTerminalPose(track, step)
            if not reached then return end
            deathTerminalPoseHeld = true
            boundCharacter:SetAttribute("DeathAnimationLength", track.Length)
            boundCharacter:SetAttribute("DeathAnimationTerminalTime", terminalTime)
            boundCharacter:SetAttribute("AnimationResolvedSlot", "death_idle")
            boundCharacter:SetAttribute("DeathTerminalPoseHeld", true)
            boundCharacter:SetAttribute("DeathTerminalPoseHeldAt", os.clock())
        end
        if state == "Dying" then notifyDeathTerminalReached(boundCharacter) end
    end

    function lifecycle.HandleState()
        if not character then return end
        local current = tostring(character:GetAttribute("LifeState") or "Alive")
        local previous = lastLifeState
        lastLifeState = current
        if current == "Dying" and previous ~= "Dying" then
            lifeTransition = true
            reviveReportPending = false
            -- Cancel composed attack immediately even while the death clip loads.
            -- Native locomotion remains underneath until Death actually starts.
            actions.InterruptAttack()
            playDeath()
        elseif current == "DeathIdle" then
            lifeTransition = true
            if not deathTrack and not lifeRequest then playDeath() end
        elseif current == "Reviving" and previous ~= "Reviving" then
            lifeTransition = true
            character:SetAttribute("RevivePoseReady", false)
            awaitingRevivePose = true
            reviveReportPending = false
            playBaseLifeAction("revive")
        elseif current == "Alive" and previous == "Reviving" then
            lifeRequest = nil
            reviveReportPending = false
            lifeTransition = false
            actions.RefreshLoop() -- releases the held revive pose ONLY when locomotion is ready
        elseif current == "Alive" and previous ~= "Alive" then
            lifeTransition = true
            playBaseLifeAction("revive")
        else
            actions.RefreshLoop()
        end
    end

    function lifecycle.RevealEvaluatedPose()
        local boundCharacter = character
        if revealAfterEvaluation then
            revealAfterEvaluation = false
            awaitingRevivePose = false
            boundCharacter:SetAttribute("RevivePoseReady", true)
        end
    end

    function lifecycle.Step(deltaTimeSim: number, cache)
        local boundCharacter = character
        stepLifeRequest(cache)
        maintainDeathTerminalPose(deltaTimeSim)
        if reviveTrack and actions.GetCurrent() == reviveTrack and lifeTransition and not reviveTerminalPoseHeld then
            local reached = DeathAnimationPolicy.LatchVisibleTerminalPose(reviveTrack, deltaTimeSim)
            if reached then
                reviveTerminalPoseHeld = true
                reviveReportPending = true
                print("[game1][animation-life] revive terminal held")
                if lastLifeState == "Alive" then lifeTransition = false; actions.RefreshLoop() end
            end
        end
        if reviveReportPending and lastLifeState == "Reviving" then
            if notifyReviveAnimationFinished(boundCharacter, reviveTerminalPoseHeld) then reviveReportPending = false end
        end
    end

    function lifecycle.AfterLoopProbe(loopPlaying: boolean)
        if awaitingRevivePose and lastLifeState == "Alive" and loopPlaying then
            -- Fallback revive: reveal only after the first evaluated locomotion pose.
            revealAfterEvaluation = true
        end
    end

    return lifecycle
end

return LifeAnimation
