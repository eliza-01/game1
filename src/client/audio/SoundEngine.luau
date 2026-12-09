-- Single 30 Hz client audio scheduler, asleep without voices or subscribers.
local RunService=game:GetService("RunService")
local Workspace=game:GetService("Workspace")
local SoundService=game:GetService("SoundService")
local Mixer=require(script.Parent:WaitForChild("SoundMixer"))
local Pool=require(script.Parent:WaitForChild("SpatialSoundPool")).new(SoundService,Mixer)
local Engine={}
Engine.Priority=table.freeze({Ambient=1, Character=2, Combat=3, Interface=3})
local subscribers={}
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
        if elapsed<1/30 then return end
        local delta=elapsed;elapsed=0
        local position=listener()
        local active=Pool:Update(os.clock(),position)
        local hadSubscribers=next(subscribers)~=nil
        for callback in pairs(subscribers) do
            local ok,err=pcall(callback,delta,position)
            if not ok then
                subscribers[callback]=nil
                warn("[game1][sounds] audio subscriber disabled: "..tostring(err))
            end
        end
        -- A subscriber may have started playback this tick before unsubscribing.
        if not active and not hadSubscribers and not next(subscribers) then connection:Disconnect();connection=nil end
    end)
end
function Engine.Subscribe(callback)
    subscribers[callback]=true;wake()
    return function() subscribers[callback]=nil end
end
function Engine.PlaySpatial(source,cue,channel,priority,position)
    if not source then return false end
    local played=Pool:Play(source,cue,position or listener(),channel,priority)
    if played then wake() end
    return played
end
function Engine.PlayLocal(cue,channel,priority,gain)
    if gain~=nil and gain<=0 then return false end
    local played=Pool:Play(nil,cue,nil,channel,priority,nil,gain)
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
