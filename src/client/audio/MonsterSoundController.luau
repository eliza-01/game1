-- Sound observes animation playback. It never writes a Bone, track or AI state.
local RunService=game:GetService("RunService")
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local Workspace=game:GetService("Workspace")
local Shared=ReplicatedStorage:WaitForChild("Game1Shared")
local Audio=Shared:WaitForChild("audio")
local Data=require(Audio:WaitForChild("SoundCueData"))
local Clock=require(Audio:WaitForChild("SoundMarkerClock"))
local Index=require(script.Parent.Parent.actor:WaitForChild("MnpcClientSpatialIndex"))
local Visibility=require(script.Parent.Parent.actor:WaitForChild("ActorLocalVisibility"))
local Composition=require(script.Parent.Parent.monster:WaitForChild("MonsterAttackLocomotionController"))
local Pool=require(script.Parent:WaitForChild("SpatialSoundPool"))
local Controller={}
local records={}
local started=false
local radius=0
local hasEvents=false
local hasClips=false
local MAX_ACTORS=32
local function listener()
    local camera=Workspace.CurrentCamera
    return camera and camera.CFrame.Position or nil
end
local function rootOf(model)
    local root=model:FindFirstChild("HumanoidRootPart")
    return root and root:IsA("BasePart") and root or nil
end
local function remove(model)
    local record=records[model]
    if record then
        if record.played then record.played:Disconnect() end
        records[model]=nil
    end
end
local function assetOf(track)
    return track.Animation and tostring(track.Animation.AnimationId):match("(%d+)$") or ""
end
local function fullRig(model)
    local rig=model:FindFirstChild("ImportedRig")
    if not rig or not Visibility.Full(model) or model:GetAttribute("Game1MnpcRigReady")~=true then return nil end
    return rig
end
local function rememberTrack(record,track,played)
    local row=record.actor.clips[assetOf(track)]
    if row then
        record.tracks[track]=row
        if played then record.starts[track]=true end
    end
end
local function refresh(position)
    local candidates={}
    for model in pairs(Index.Query(position,radius)) do
        local actor=Data[model:GetAttribute("MonsterSlug") or ""]
        if actor and next(actor.clips) and model:GetAttribute("Game1MonsterRuntime")==true then
            local root=rootOf(model)
            local rig=fullRig(model)
            local animator=rig and rig:FindFirstChildWhichIsA("Animator",true)
            if root and animator then
                local distance=(root.Position-position).Magnitude
                if distance<=actor.clipRadius then candidates[#candidates+1]={model=model,actor=actor,root=root,rig=rig,animator=animator,distance=distance} end
            end
        end
    end
    table.sort(candidates,function(a,b) return a.distance<b.distance end)
    local keep={}
    for i=1,math.min(#candidates,MAX_ACTORS) do
        local candidate=candidates[i];local model=candidate.model
        keep[model]=true
        local record=records[model]
        if record and (record.animator~=candidate.animator or record.root~=candidate.root) then remove(model);record=nil end
        if not record then
            record=candidate;record.starts={};record.tracks={};record.main={};record.lower={};record.fresh=true
            record.played=record.animator.AnimationPlayed:Connect(function(track) rememberTrack(record,track,true) end)
            records[model]=record
        end
        -- Reconcile at the broad-phase cadence, never scan the skeleton or
        -- enumerate Animator tracks at the 30 Hz cue sampling cadence.
        for _, track in ipairs(record.animator:GetPlayingAnimationTracks()) do rememberTrack(record,track,false) end
    end
    for model in pairs(records) do if not keep[model] then remove(model) end end
end
local function matches(slot,state,life)
    if life=="Dying" or life=="DeathIdle" then return slot=="death" end
    if life~="Alive" then return false end
    if state=="idle" then return slot=="idle" or slot=="idle_special" end
    if state=="combat_idle" then return slot=="combat_idle" or slot=="idle" end
    if state=="run" or state=="walk" then return slot=="run" or slot=="walk" end
    return state=="attack" and slot=="attack"
end
local function sample(record, channel, track, row, dt, position, mode, terminal)
    if channel.track and channel.track~=track and channel.phase and channel.row and channel.speed>0
        and not channel.looped and channel.row.slot~="death" and not channel.track.IsPlaying
        and channel.phase + (dt+0.02)*channel.speed/channel.length>=1 then
        -- Natural terminal edge can fall between two sampling ticks. Never
        -- replay a whole interrupted clip or a fading old attack.
        Clock.Visit(channel.row.markers,channel.phase,1,false,1,false,function(marker)
            if channel.mode=="nonsteps" and marker.event=="step" then return end
            if channel.mode=="steps" and marker.event~="step" then return end
            Pool.Play(record.model,marker,position)
        end)
    end
    if not track or not row or track.Length<=0 then channel.track=nil;channel.phase=nil;return end
    local phase=math.clamp(track.TimePosition/track.Length,0,1)
    local previous=channel.track==track and channel.phase or nil
    local restarted=record.starts[track]==true or (previous==nil and not record.fresh and channel.track~=track)
    local travel=math.max(0,track.Speed)*dt/track.Length
    -- Terminal hold intentionally stops ~20ms before end. Only a client that
    -- observed this death may finish its remaining cues, never a late observer.
    if terminal and previous~=nil and channel.life=="Dying" and not restarted then phase=1;travel=1 end
    if terminal and previous==nil then restarted=false end
    Clock.Visit(row.markers,previous,phase,track.Looped and row.slot~="death",travel,restarted,function(marker)
        if mode=="steps" and marker.event~="step" then return end
        if mode=="nonsteps" and marker.event=="step" then return end
        Pool.Play(record.model,marker,position)
    end)
    channel.track=track;channel.phase=phase;channel.life=record.model:GetAttribute("LifeState")
    channel.row=row;channel.speed=track.Speed;channel.length=track.Length;channel.looped=track.Looped;channel.mode=mode
end
local function stepRecord(record,dt,position)
    local model=record.model
    if not model.Parent or fullRig(model)~=record.rig or not record.animator:IsDescendantOf(record.rig) or not record.root.Parent
        or (record.root.Position-position).Magnitude>record.actor.clipRadius then remove(model);return end
    local life=model:GetAttribute("LifeState")
    local state=model:GetAttribute("MonsterAnimationState")
    local lower,lowerId
    if life=="Alive" then lower,lowerId=Composition.GetSoundLowerTrack(model) end
    local best,row,weight=nil,nil,-1
    for track, clip in pairs(record.tracks) do
        if not track.IsPlaying then record.tracks[track]=nil
        elseif track~=lower and track.WeightTarget>0.01 and matches(clip.slot,state,life) and track.WeightCurrent>weight then
            best,row,weight=track,clip,track.WeightCurrent
        end
    end
    local lowerRow=lower and record.actor.clips[lowerId]
    sample(record,record.main,best,row,dt,position,lower and "nonsteps" or "all",life=="DeathIdle")
    sample(record,record.lower,lower,lowerRow,dt,position,"steps",false)
    record.fresh=false;table.clear(record.starts)
end
function Controller.Start()
    if started or not next(Data) then return end
    started=true
    for _, actor in pairs(Data) do
        if next(actor.clips) then hasClips=true;radius=math.max(radius,actor.clipRadius) end
        hasEvents=hasEvents or next(actor.events)~=nil
    end
    if hasEvents then
        task.spawn(function()
            local folder=ReplicatedStorage:WaitForChild("Game1Remotes",20)
            local remote=folder and folder:WaitForChild("MonsterSoundCue",20)
            if remote and remote:IsA("RemoteEvent") then
                remote.OnClientEvent:Connect(function(model,event)
                    if typeof(model)~="Instance" or not model:IsA("Model") then return end
                    local actor=Data[model:GetAttribute("MonsterSlug") or ""]
                    local cue=actor and actor.events[event]
                    if cue then Pool.Play(model,cue,listener()) end
                end)
            else warn("[game1][sounds] gameplay cue remote unavailable") end
        end)
    end
    local elapsed,untilScan=0,0
    RunService.Heartbeat:Connect(function(dt)
        elapsed=elapsed+dt
        if elapsed<1/30 then return end
        local delta=elapsed;elapsed=0
        local position=listener()
        Pool.Update(os.clock(),position)
        if not position then for model in pairs(records) do remove(model) end;return end
        if not hasClips then return end
        untilScan=untilScan-delta
        if untilScan<=0 then refresh(position);untilScan=0.25 end
        for _, record in pairs(records) do stepRecord(record,delta,position) end
    end)
end
return table.freeze(Controller)
