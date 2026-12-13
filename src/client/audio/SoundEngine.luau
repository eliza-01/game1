-- One client audio scheduler: 30 Hz general work, frame cadence for the local owner.
local RunService=game:GetService("RunService")
local Workspace=game:GetService("Workspace")
local SoundService=game:GetService("SoundService")
local Mixer=require(script.Parent:WaitForChild("SoundMixer"))
local Pool=require(script.Parent:WaitForChild("SpatialSoundPool")).new(SoundService,Mixer)
local Engine={}
local Preloader=require(script.Parent:WaitForChild("SoundContentPreloader"))
Engine.Priority=table.freeze({Ambient=1, Character=2, Combat=3, Interface=3, OwnEquipment=3.5, OwnWater=3.5, OwnStep=4})
local subscribers={}
local frameSubscribers={}
local connection=nil
local elapsed=0
local function listener()
    local camera=Workspace.CurrentCamera
    return camera and camera.CFrame.Position or nil
end
local function wake()
    if connection then return end
    elapsed=0
    connection=RunService.Heartbeat:Connect(function(dt)
        elapsed=elapsed+dt
        local position
        local hadSubscribers=next(subscribers)~=nil or next(frameSubscribers)~=nil
        local due=elapsed>=1/30
        if due or next(frameSubscribers) then position=listener() end
        local active=true
        if due then
            local delta=elapsed;elapsed=0
            active=Pool:Update(os.clock(),position)
            for callback in pairs(subscribers) do
                local ok,err=pcall(callback,delta,position)
                if not ok then
                    subscribers[callback]=nil
                    warn("[game1][sounds] audio subscriber disabled: "..tostring(err))
                end
            end
        end
        -- Only the local animation owner uses frame cadence. Spatial discovery,
        -- remote actors, zone checks and pool maintenance keep their old rates.
        for callback in pairs(frameSubscribers) do
            local ok,err=pcall(callback,dt,position)
            if not ok then
                frameSubscribers[callback]=nil
                warn("[game1][sounds] audio frame subscriber disabled: "..tostring(err))
            end
        end
        -- A subscriber may have started playback this tick before unsubscribing.
        if not active and not hadSubscribers and not next(subscribers) and not next(frameSubscribers) then connection:Disconnect();connection=nil end
    end)
end
function Engine.Subscribe(callback, frameAccurate)
    local bank=frameAccurate and frameSubscribers or subscribers
    bank[callback]=true;wake()
    return function() bank[callback]=nil end
end
function Engine.WarmCues(cues,priority) Preloader.WarmCues(cues,priority) end
function Engine.WarmContacts(cues)
    Pool:WarmContacts(cues)
    Preloader.WarmCues(cues,Engine.Priority.Combat)
end
function Engine.WarmSteps(cues)
    Pool:WarmSteps(cues)
    Preloader.WarmCues(cues,Engine.Priority.OwnStep)
end
function Engine.PlaySpatial(source,cue,channel,priority,position,gain,immediateStep,mixEvent)
    if not source or (gain~=nil and gain<=0) then return false end
    local played,reason,id=Pool:Play(source,cue,position or listener(),channel,priority,nil,gain,immediateStep,mixEvent)
    if id and (reason=="cold" or reason=="pending") then Preloader.Request(id,priority) end
    if played then wake() end
    return played,reason,id
end
function Engine.PlayLocal(cue,channel,priority,gain,mixEvent)
    if gain~=nil and gain<=0 then return false end
    local played,reason,id=Pool:Play(nil,cue,nil,channel,priority,nil,gain,nil,mixEvent)
    if id and reason=="pending" then Preloader.Request(id,priority) end
    if played then wake() end
    return played
end
function Engine.StartLoop(key,source,cue,channel,priority,initialGain)
    assert(type(key)=="string" and key~="","loop key required")
    local played=Pool:Play(source,cue,listener(),channel,priority,key,initialGain)
    if played then wake() end
    return played
end
function Engine.LoopState(key) return Pool:LoopState(key) end
function Engine.SetLoopGain(key,gain) return Pool:SetLoopGain(key,gain) end
function Engine.StopLoop(key) return Pool:StopLoop(key) end
return table.freeze(Engine)
