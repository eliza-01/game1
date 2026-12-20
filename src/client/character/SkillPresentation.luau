-- Cast-start presentation for the owning client. Never drives gameplay.
local Presentation = {}
local ARRIVAL_GRACE_SECONDS = 2
function Presentation.Create(player, clock, schedule, lookup, effects, config)
    local current = nil
    local latestSerial = 0

    local function cleanup(fn)
        local ok, err = pcall(fn)
        if not ok then warn("[game1][skills] presentation cleanup: " .. tostring(err)) end
    end

    local function clearEffects(session)
        for _, fn in ipairs(session.cleanups) do cleanup(fn) end
        table.clear(session.cleanups)
    end

    local function close(session, key)
        local fn = session[key]
        session[key] = nil
        if fn then cleanup(fn) end
    end

    local function clear()
        local session = current
        current = nil
        if session then
            close(session, "stopProgress")
            clearEffects(session)
            close(session, "stopAnimation")
            close(session, "stopWeapon")
        end
    end

    local function arrive(session)
        session.arrived = true
        close(session, "stopProgress")
        clearEffects(session)
        local function finish(key)
            if current ~= session then return end
            close(session, key)
            if not session.stopAnimation and not session.stopWeapon then clear() end
        end

        local reverseWindow
        if session.reverseAnimation then
            local ok, duration = pcall(session.reverseAnimation)
            if ok and type(duration) == "number" and duration > 0 and duration < math.huge then
                reverseWindow = duration
            end
        end
        if reverseWindow then
            schedule(reverseWindow, function() finish("stopAnimation") end)
        else
            close(session, "stopAnimation")
        end
        if session.stopWeapon and session.propLingerSeconds > 0 then
            schedule(session.propLingerSeconds, function() finish("stopWeapon") end)
        else
            finish("stopWeapon")
        end
    end

    local function onState(packet)
        if type(packet) ~= "table" or type(packet.serial) ~= "number" or packet.serial <= 0 then return end
        if packet.status == "failed" or packet.status == "resolved" then
            local session = current
            if session and not session.arrived and session.serial == packet.serial and session.actor == packet.character then
                if packet.status == "resolved" and (session.stopWeapon or session.stopAnimation) then
                    arrive(session)
                else
                    clear()
                end
            end
            return
        end
        if packet.status ~= "started" or type(packet.skillId) ~= "string" or packet.serial <= latestSerial
            or type(packet.endsAt) ~= "number" then return end
        local actor = packet.character
        if not actor or actor ~= player.Character or not actor.Parent then return end
        latestSerial = packet.serial
        clear()
        local session = {actor=actor, serial=packet.serial, cleanups={}}
        current = session
        -- Both stamps come from the same accepted packet; their difference is
        -- the server's cast duration, not a local/server clock comparison.
        if effects.progress and type(packet.serverTime) == "number" then
            local durationMs = (packet.endsAt - packet.serverTime) * 1000
            if durationMs > 0 and durationMs <= 3600000 then
                local ok, stop = pcall(effects.progress, actor, durationMs)
                if ok then
                    if type(stop) == "function" then session.stopProgress = stop end
                else
                    warn("[game1][skills] progress presentation: " .. tostring(stop))
                end
            end
        end
        local remaining = packet.endsAt - clock()
        if remaining <= 0 or remaining ~= remaining or remaining > 3600 then return end
        local spec = lookup(packet.skillId)
        local cfg = spec and spec.presentation
        if type(cfg) ~= "table" then cfg = {} end
        local prop = config.CastProp(cfg)
        local reverseOnArrival, lingerSeconds = config.Arrival(cfg)
        session.propLingerSeconds = lingerSeconds
        -- The configured prop belongs to the cast, not the optional Animator clip.
        if prop and effects.weapon then
            local ok, stop = pcall(effects.weapon, actor, prop, cfg.vfxTuning)
            if ok and type(stop) == "function" then
                if current == session then session.stopWeapon = stop else cleanup(stop) end
            elseif not ok then
                warn("[game1][skills] cast sword presentation: " .. tostring(stop))
            end
        end
        if next(cfg) == nil and not session.stopWeapon then return end
        for _, name in ipairs({"vfx", "animation", "sound"}) do
            local choice = cfg[name]
            if choice ~= nil then
                local options
                if name=="vfx" then
                    options=cfg.vfxTuning
                elseif name=="animation" and not session.stopWeapon and cfg.animatedWeaponGrip==true then
                    options={pitch=cfg.animatedWeaponGripPitchDeg,yaw=cfg.animatedWeaponGripYawDeg,roll=cfg.animatedWeaponGripRollDeg}
                end
                local grace = if name == "animation" and reverseOnArrival then ARRIVAL_GRACE_SECONDS else nil
                local ok, stop, reverse = pcall(effects[name], actor, choice, packet.serial, packet.skillId, remaining, options, grace)
                if ok then
                    if type(stop) == "function" then
                        if current ~= session then
                            cleanup(stop)
                        elseif name == "animation" and reverseOnArrival and type(reverse) == "function" then
                            session.stopAnimation, session.reverseAnimation = stop, reverse
                        else
                            table.insert(session.cleanups, stop)
                        end
                    end
                else
                    warn("[game1][skills] " .. name .. " presentation: " .. tostring(stop))
                end
            end
        end
        schedule(remaining, function()
            if current == session and not session.arrived then clearEffects(session) end
        end)
        if session.stopWeapon or session.stopAnimation then
            -- Normally the matching terminal message wins. A lost terminal
            -- cannot leave the sword or pose owned indefinitely.
            schedule(remaining + ARRIVAL_GRACE_SECONDS, function()
                if current == session and not session.arrived then clear() end
            end)
        end
    end

    return {
        OnState=onState,
        RemoveCharacter=function(actor)
            if current and current.actor == actor then clear() end
        end,
        Reset=function() clear(); latestSerial = 0 end,
    }
end

function Presentation.Start(player, remotes, animations)
    local replicated = game:GetService("ReplicatedStorage")
    local shared = replicated:WaitForChild("Game1Shared")
    local workspace = game:GetService("Workspace")
    local owner = script.Parent.Parent
    local progress = require(script.Parent:WaitForChild("CastProgressView"))
    local visuals = require(owner:WaitForChild("combat"):WaitForChild("BuffCastVisuals"))
    local goldenSigil = require(script.Parent:WaitForChild("SweetHomeSigil"))
    local weaponVisual = require(script.Parent:WaitForChild("SkillCastWeaponVisual"))
    local visualConfig = require(shared:WaitForChild("skills"):WaitForChild("SkillPresentationConfig"))
    local sweetHomeSword = require(script.Parent:WaitForChild("SweetHomeSwordVisual"))
    local audio = require(owner:WaitForChild("audio"):WaitForChild("SoundEngine"))
    local cueData = require(shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
    local byId = {}
    local skills = shared:FindFirstChild("skills")
    local module = skills and skills:FindFirstChild("SkillCatalog")
    if module and module:IsA("ModuleScript") then
        local ok, catalog = pcall(require, module)
        if ok and type(catalog) == "table" and type(catalog.skills) == "table" then
            for _, row in ipairs(catalog.skills) do byId[row.id] = row end
        end
    end
    -- Keep approved asset variants, not their domain-specific pool policy.
    -- For example, an explicitly reused step sound is not a movement event.
    local soundEvents = {cast=true,release=true,equip=true,unequip=true,hit=true,step=true,waterenter=true,waterexit=true}
    local playable, warm = {}, {}
    for _, row in pairs(byId) do
        local key = type(row.presentation) == "table" and row.presentation.sound
        local source = type(key) == "string" and cueData.cues[key]
        if source and soundEvents[source.event] and not playable[key] then
            local cue = table.clone(source)
            cue.event = "cast"
            playable[key] = cue
            table.insert(warm,cue)
        end
    end
    if #warm > 0 then audio.WarmCues(warm,audio.Priority.Character) end
    local state = Presentation.Create(player, function() return workspace:GetServerTimeNow() end, task.delay,
        function(id) return byId[id] end, {
            progress=function(actor, durationMs) return progress.Play(player, actor, durationMs) end,
            vfx=function(actor, preset, _serial, _skillId, remaining, tuning)
                if preset == "cast-aura" then return visuals.Play(actor, Color3.fromRGB(185,150,255)) end
                if preset == "sweet-home-golden-sigil" then return goldenSigil.Play(player, actor, remaining, tuning) end
            end,
            weapon=function(actor, prop, tuning)
                local sources = replicated:FindFirstChild("Game1SkillVisuals")
                local model = sources and sources:FindFirstChild(prop.weaponSlug)
                return sweetHomeSword.Play(player, actor, model, goldenSigil.CoreColor(tuning), prop)
            end,
            animation=function(actor, row, serial, skillId, remaining, gripOffsets, grace)
                local startGrip = if gripOffsets then function() return weaponVisual.Play(player, actor, gripOffsets) end else nil
                return animations.PlaySkillCast(actor, row, serial, skillId, remaining, startGrip, grace)
            end,
            sound=function(actor, key)
                local cue = type(key) == "string" and playable[key]
                if not cue then return end
                local root = actor:FindFirstChild("NavigationRoot") or actor:FindFirstChild("RootCollider")
                if root and root:IsA("BasePart") then audio.PlaySpatial(root.Position,cue,"Characters",audio.Priority.Character) end
            end,
        }, visualConfig)
    local event, connection
    local function bind()
        local nextEvent = remotes:FindFirstChild("SkillState")
        if nextEvent == event then return end
        if connection then connection:Disconnect(); connection = nil end
        state.Reset()
        event = nextEvent
        if event and event:IsA("RemoteEvent") then connection = event.OnClientEvent:Connect(state.OnState) end
    end
    local function changed(child)
        if child.Name == "SkillState" then bind() end
    end
    remotes.ChildAdded:Connect(changed)
    remotes.ChildRemoved:Connect(changed)
    player.CharacterRemoving:Connect(state.RemoveCharacter)
    bind()
end
return table.freeze(Presentation)
