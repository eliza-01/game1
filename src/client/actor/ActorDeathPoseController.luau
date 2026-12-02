-- Server owns death/lifetime and terminal phase. Each observer preserves the
-- same native death pose on its real Animator: a replicated track may reach
-- natural stop before the server's pause arrives (M702 guard trace).
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Policy = require(Shared:WaitForChild("combat"):WaitForChild("DeathAnimationPolicy"))
local Visibility = require(script.Parent:WaitForChild("ActorLocalVisibility"))
local Controller = {}
local active, watched, folders = {}, {}, {}
local started = false
local RETRY_SECONDS = 0.1

local function clearTrack(record)
    -- Never destroy a replicated track. An observer-owned track exists only
    -- when the server's track was no longer discoverable (e.g. late streaming).
    if record.owned and record.track then
        pcall(function() record.track:Stop(0); record.track:Destroy() end)
    end
    record.track, record.owned, record.animator = nil, false, nil
    record.nextProbe, record.reported = 0, false
end

local function stepRecord(record, delta, now)
    local model = record.model
    local life = model:GetAttribute("LifeState")
    if life ~= "Dying" and life ~= "DeathIdle" then return end
    local rig = model:FindFirstChild("ImportedRig")
    if not rig or not Visibility.Full(model) or model:GetAttribute("Game1MnpcRigReady") ~= true then
        if record.track then clearTrack(record) end
        return
    end
    local asset = model:GetAttribute("DeathAnimationAssetId")
    if type(asset) ~= "string" or not asset:match("^rbxassetid://%d+$") then return end
    if record.rig ~= rig or record.asset ~= asset or (record.animator and not record.animator:IsDescendantOf(rig)) then
        clearTrack(record)
        record.rig, record.asset = rig, asset
    end
    local held = model:GetAttribute("DeathTerminalPoseHeld") == true
    local terminal = tonumber(model:GetAttribute("DeathAnimationTerminalTime"))
    local track = record.track
    if not track and now >= record.nextProbe then
        record.nextProbe = now + RETRY_SECONDS
        local animator = rig:FindFirstChildWhichIsA("Animator", true)
        if not animator then return end
        record.animator = animator
        -- Includes fading-out tracks, even when IsPlaying is false.
        for _, candidate in ipairs(animator:GetPlayingAnimationTracks()) do
            if candidate.Animation and candidate.Animation.AnimationId == asset then
                track = candidate
                break
            end
        end
        if not track and held and terminal then
            -- Late observer / evicted replicated track. Load once on the same
            -- Animator, no sampler and no writes to the server's life state.
            local animation = Instance.new("Animation")
            animation.AnimationId = asset
            local ok, result = pcall(function() return animator:LoadAnimation(animation) end)
            animation:Destroy()
            if ok then track = result; record.owned = true end
        end
        record.track = track
    end
    if record.owned and track and now >= record.nextProbe then
        -- Replication may arrive after the late-viewer recovery. Prefer the
        -- server's track and retire our local one instead of retaining two.
        record.nextProbe = now + RETRY_SECONDS
        local animator = record.animator
        for _, candidate in ipairs(animator:GetPlayingAnimationTracks()) do
            if candidate ~= track and candidate.IsPlaying and candidate.Length > 0
                and candidate.Animation and candidate.Animation.AnimationId == asset then
                clearTrack(record)
                track = candidate
                record.track, record.animator = candidate, animator
                break
            end
        end
    end
    if not track or track.Length <= 0 then return end
    if held and terminal then
        -- Exact server phase, bounded by the local clip. Do not write a healthy
        -- hold every frame. Reassert only if a late engine update broke it.
        terminal = math.clamp(terminal, 0, math.max(0, track.Length - math.min(Policy.TerminalSafetySeconds, track.Length * 0.05)))
        if not track.IsPlaying or track.Speed ~= 0 or not track.Looped
            or math.abs(track.TimePosition - terminal) > 0.001 or track.WeightTarget < 0.999
            or track.Priority ~= Enum.AnimationPriority.Action4 then
            Policy.HoldTerminalPose(track, terminal)
        end
        if not record.reported and track.IsPlaying and track.WeightCurrent >= 0.999 then
            record.reported = true
            if RunService:IsStudio() then
                print(string.format("[M702][actor-death] HELD %s · %s · %.3f/%.3f · local=%s · weight=%.3f",
                    model.Name, asset, track.TimePosition, track.Length, tostring(record.owned), track.WeightCurrent))
            end
        end
    elseif life == "Dying" and track.IsPlaying and track.Speed > 0 then
        -- Latch independently before the local Animator's natural stop. The
        -- server's final phase always supersedes this prediction when received.
        Policy.LatchVisibleTerminalPose(track, delta)
    end
end

local function remove(model)
    local record = watched[model]
    if not record then return end
    active[record] = nil
    watched[model] = nil
    record.connection:Disconnect()
    clearTrack(record)
end
local function add(model)
    if not model:IsA("Model") or watched[model] then return end
    local record = {model = model, nextProbe = 0}
    watched[model] = record
    local function refresh()
        local life = model:GetAttribute("LifeState")
        if life == "Dying" or life == "DeathIdle" then
            active[record] = true
        else
            active[record] = nil
            clearTrack(record)
        end
    end
    record.connection = model:GetAttributeChangedSignal("LifeState"):Connect(refresh)
    refresh()
end
local function watch(folder)
    if folders[folder] then return end
    local connections = {folder.ChildAdded:Connect(add), folder.ChildRemoved:Connect(remove)}
    folders[folder] = connections
    for _, model in ipairs(folder:GetChildren()) do add(model) end
end
local function unwatch(folder)
    local connections = folders[folder]
    if not connections then return end
    folders[folder] = nil
    for _, connection in ipairs(connections) do connection:Disconnect() end
    for _, model in ipairs(folder:GetChildren()) do remove(model) end
end
local function isActorFolder(folder)
    return folder:IsA("Folder") and (folder.Name == "NPCs" or folder.Name == "Monsters")
end
function Controller.Start()
    if started then return end
    started = true
    Workspace.ChildAdded:Connect(function(folder) if isActorFolder(folder) then watch(folder) end end)
    Workspace.ChildRemoved:Connect(unwatch)
    for _, folder in ipairs(Workspace:GetChildren()) do if isActorFolder(folder) then watch(folder) end end
    RunService.PreAnimation:Connect(function(delta)
        if next(active) == nil then return end
        local now = os.clock()
        for record in pairs(active) do stepRecord(record, delta, now) end
    end)
end
return table.freeze(Controller)
