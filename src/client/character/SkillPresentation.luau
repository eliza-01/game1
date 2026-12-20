-- Cast-start presentation for the owning client. Never drives gameplay.
local Presentation = {}

function Presentation.Create(player, clock, schedule, lookup, effects)
    local current = nil
    local latestSerial = 0

    local function clear()
        local session = current
        current = nil
        if session then
            for _, cleanup in ipairs(session.cleanups) do
                local ok, err = pcall(cleanup)
                if not ok then warn("[game1][skills] presentation cleanup: " .. tostring(err)) end
            end
        end
    end

    local function onState(packet)
        if type(packet) ~= "table" or type(packet.serial) ~= "number" or packet.serial <= 0 then return end
        if packet.status == "failed" or packet.status == "resolved" then
            if current and current.serial == packet.serial and current.actor == packet.character then clear() end
            return
        end
        if packet.status ~= "started" or type(packet.skillId) ~= "string" or packet.serial <= latestSerial
            or type(packet.endsAt) ~= "number" then return end
        local actor = packet.character
        if not actor or actor ~= player.Character or not actor.Parent then return end
        latestSerial = packet.serial
        clear()
        local remaining = packet.endsAt - clock()
        if remaining <= 0 or remaining ~= remaining or remaining > 3600 then return end
        local spec = lookup(packet.skillId)
        local cfg = spec and spec.presentation
        if type(cfg) ~= "table" then return end
        local session = {actor=actor, serial=packet.serial, cleanups={}}
        current = session
        for _, name in ipairs({"vfx", "animation", "sound"}) do
            local choice = cfg[name]
            if choice ~= nil then
                local ok, cleanup = pcall(effects[name], actor, choice, packet.serial, packet.skillId)
                if ok then
                    if type(cleanup) == "function" then
                        if current == session then table.insert(session.cleanups,cleanup) else pcall(cleanup) end
                    end
                else
                    warn("[game1][skills] " .. name .. " presentation: " .. tostring(cleanup))
                end
            end
        end
        schedule(remaining, function()
            if current == session then clear() end
        end)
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
    local shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    local workspace = game:GetService("Workspace")
    local owner = script.Parent.Parent
    local visuals = require(owner:WaitForChild("combat"):WaitForChild("BuffCastVisuals"))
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
            vfx=function(actor, preset)
                if preset == "cast-aura" then return visuals.Play(actor, Color3.fromRGB(185,150,255)) end
            end,
            animation=function(actor, row, serial, skillId)
                return animations.PlaySkillCast(actor, row, serial, skillId)
            end,
            sound=function(actor, key)
                local cue = type(key) == "string" and playable[key]
                if not cue then return end
                local root = actor:FindFirstChild("NavigationRoot") or actor:FindFirstChild("RootCollider")
                if root and root:IsA("BasePart") then audio.PlaySpatial(root.Position,cue,"Characters",audio.Priority.Character) end
            end,
        })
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
