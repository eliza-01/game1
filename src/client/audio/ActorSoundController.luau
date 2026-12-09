-- Character and NPC animation audio. Existing animation owners provide phase;
-- existing SoundEngine owns all voices and the only audio scheduler.
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Data = require(Shared:WaitForChild("audio"):WaitForChild("SoundCueData"))
local Client = script.Parent.Parent
local Animation = Client:WaitForChild("character"):WaitForChild("animation")
local Local = require(Animation:WaitForChild("CharacterAnimationController"))
local Remote = require(Animation:WaitForChild("RemotePlayerAttackController"))
local PlayerLod = require(Client.character:WaitForChild("RemoteCharacterLod"))
local Actor = Client:WaitForChild("actor")
local Index = require(Actor:WaitForChild("MnpcClientSpatialIndex"))
local Visibility = require(Actor:WaitForChild("ActorLocalVisibility"))
local NpcLower = require(Actor:WaitForChild("NpcAttackLocomotionController"))
local Engine = require(script.Parent:WaitForChild("SoundEngine"))
local Sampler = require(script.Parent:WaitForChild("TrackCueSampler"))
local Controller = {}
local records = {}
local started = false
local MAX_ACTORS = 32
local radius = 0
local hasPlayers, hasNpcs = false, false
local function rootOf(model)
    local root = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("RootCollider")
    return root and root:IsA("BasePart") and root or nil
end
local function subject(model, player)
    if player then
        if not PlayerLod.Visible(model) then return nil end
        return Data["character__" .. tostring(model:GetAttribute("AnimationProfileId") or model:GetAttribute("CharacterArchetype") or "")]
    end
    if model:GetAttribute("Game1NpcRuntime") ~= true or not Visibility.Full(model)
        or model:GetAttribute("Game1MnpcRigReady") ~= true then return nil end
    return Data["npc__" .. tostring(model:GetAttribute("NpcSlug") or "")]
end
local function rigOf(model, player)
    return model:FindFirstChild(player and "Visual" or "ImportedRig")
end
local function remove(model)
    local r = records[model]
    if not r then return end
    if r.played then r.played:Disconnect() end
    records[model] = nil
end
local function refresh(position)
    local candidates = {}
    local function add(model, player)
        if not model or not model.Parent then return end
        local actor = subject(model, player)
        if not actor or actor.clipRadius <= 0 then return end
        local root, rig = rootOf(model), rigOf(model, player)
        if not root or not rig then return end
        local distance = (root.Position - position).Magnitude
        local own = player == Players.LocalPlayer
        if distance > actor.clipRadius then return end
        local animator = rig:FindFirstChildWhichIsA("Animator", true)
        if not animator then return end
        candidates[#candidates+1] = {model=model, player=player, actor=actor, root=root, rig=rig,
            animator=animator, distance=own and -1 or distance}
    end
    if hasPlayers then for _, player in ipairs(Players:GetPlayers()) do add(player.Character, player) end end
    if hasNpcs then for model in pairs(Index.Query(position, radius)) do add(model, nil) end end
    table.sort(candidates, function(a,b) return a.distance < b.distance end)
    local keep = {}
    for i = 1, math.min(#candidates, MAX_ACTORS) do
        local c = candidates[i]
        local r = records[c.model]
        keep[c.model] = true
        if r and (r.animator ~= c.animator or r.actor ~= c.actor or r.root ~= c.root) then remove(c.model); r = nil end
        if not r then
            r = c; r.tracks = {}; r.starts = {}; r.main = {}; r.lower = {}; r.fresh = true
            r.played = r.animator.AnimationPlayed:Connect(function(track)
                if r.player ~= Players.LocalPlayer then r.tracks[track] = true end
                r.starts[track] = true
            end)
            records[c.model] = r
        end
        if r.player ~= Players.LocalPlayer then
            for _, track in ipairs(r.animator:GetPlayingAnimationTracks()) do r.tracks[track] = true end
        end
    end
    for model in pairs(records) do if not keep[model] then remove(model) end end
end
local function bestTrack(r, excluded, baseOnly)
    local best, rank, weight = nil, -1, -1
    for track in pairs(r.tracks) do
        if not track.IsPlaying then r.tracks[track] = nil
        elseif track ~= excluded and track.WeightTarget > .01 then
            local p = track.Priority == Enum.AnimationPriority.Core and -1 or track.Priority.Value
            if (not baseOnly or p <= Enum.AnimationPriority.Movement.Value) and (p > rank or p == rank and track.WeightCurrent > weight) then
                best, rank, weight = track, p, track.WeightCurrent
            end
        end
    end
    return best
end
local function sample(r, state, track, asset, dt, position, mode, playKey)
    local row = r.actor.clips[asset or Sampler.Asset(track)]
    Sampler.Step(state, track, row, dt, mode, r.fresh, r.starts[track] == true, function(marker)
        local combat = marker.event == "attack" or marker.event == "release"
        Engine.PlaySpatial(r.root, marker, combat and "Combat" or "Characters",
            combat and Engine.Priority.Combat or Engine.Priority.Character, position)
    end, playKey, r.model:GetAttribute("LifeState") == "DeathIdle")
end
local function step(r, dt, position)
    if not r.model.Parent or not r.root.Parent or subject(r.model,r.player) ~= r.actor or rigOf(r.model,r.player) ~= r.rig
        or (r.root.Position-position).Magnitude > r.actor.clipRadius then remove(r.model); return end
    local main, base, lowerId, composed, playKey
    if r.player == Players.LocalPlayer then
        local slot
        base, main, slot, playKey = Local.GetSoundTracks(r.model)
        composed = main ~= nil and slot == "attack"
        -- No Animator search for local source selection; the owner knows both tracks.
    elseif r.player then
        main, base, composed, playKey = Remote.GetSoundTracks(r.player,r.model)
        if composed then base = base or bestTrack(r, main, true)
        else main = bestTrack(r, nil, false) end
    else
        local excluded
        if r.model:GetAttribute("LifeState") == "Alive" then base, lowerId, excluded = NpcLower.GetSoundLowerTrack(r.model) end
        main = bestTrack(r, excluded, false)
        composed = base ~= nil
    end
    -- Keep one owner per channel. If the locomotion is the only selected
    -- track, keep it in the lower clock so attack transitions do not reset it.
    if base and base == main then base = nil end
    local row = r.actor.clips[Sampler.Asset(main)]
    if not base and row and (row.slot == "run" or row.slot == "walk") then base, main = main, nil end
    local baseRow = r.actor.clips[lowerId or Sampler.Asset(base)]
    local moving = composed and baseRow and (baseRow.slot == "walk" or baseRow.slot == "run")
    sample(r,r.main,main,nil,dt,position,moving and "nonsteps" or "all",playKey)
    sample(r,r.lower,base,lowerId,dt,position,composed and "steps" or "all")
    r.fresh=false;table.clear(r.starts)
end
function Controller.Start()
    if started then return end
    started=true
    for _, actor in pairs(Data) do
        if actor.subjectType and actor.clipRadius > 0 then
            radius=math.max(radius,actor.clipRadius)
            hasPlayers=hasPlayers or actor.subjectType=="characters"
            hasNpcs=hasNpcs or actor.subjectType=="npcs"
        end
    end
    if not hasPlayers and not hasNpcs then return end
    local untilScan=0
    Engine.Subscribe(function(dt,position)
        if not position then for model in pairs(records) do remove(model) end;untilScan=0;return end
        untilScan=untilScan-dt
        if untilScan<=0 then refresh(position);untilScan=.25 end
        for _,r in pairs(records) do step(r,dt,position) end
    end)
end
return table.freeze(Controller)
