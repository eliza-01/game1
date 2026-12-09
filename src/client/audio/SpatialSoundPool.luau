-- Shared bounded voice allocator. Spatial sources are existing BaseParts or
-- Attachments; local voices live in SoundService. No emitter instances.
local Pool = {}
Pool.__index = Pool
local random = Random.new()
local LOAD_TIMEOUT = 2
local CAPS = {oneShot=24, loop=6, music=2}
local function positionOf(source)
    if source:IsA("Attachment") then return source.WorldPosition end
    if source:IsA("BasePart") then return source.Position end
    return nil
end
local function release(voice)
    local sound=voice.sound
    if sound and sound.Parent then sound:Stop(); sound.Parent=nil
    elseif voice.busy then voice.sound=nil end -- destroyed with source
    voice.busy=false;voice.key=nil;voice.source=nil;voice.baseVolume=nil
end
function Pool.new(localParent, mixer)
    return setmetatable({localParent=localParent,mixer=mixer,banks={oneShot={},loop={},music={}},
        last=setmetatable({}, {__mode="k"}),warned={},localHistory={}},Pool)
end
function Pool:Update(now, listener)
    local active=false
    for _, bank in pairs(self.banks) do
        for _, voice in ipairs(bank) do
            if voice.busy then
                local sound=voice.sound
                local source=voice.source
                local position=source and source.Parent and positionOf(source)
                if not sound.Parent then release(voice)
                elseif source and (not position or not listener or (position-listener).Magnitude>=sound.RollOffMaxDistance) then release(voice)
                elseif sound.IsLoaded then
                    if not sound.IsPlaying or (not sound.Looped and now>voice.deadline) then release(voice) end
                elseif now-voice.started>voice.loadTimeout then
                    local id=sound.SoundId
                    if not self.warned[id] then self.warned[id]=true;warn("[game1][sounds] audio unavailable or not permitted: "..id) end
                    release(voice)
                end
                active=active or voice.busy
            end
        end
    end
    return active
end
function Pool:StopLoop(key)
    local voice=self:LoopVoice(key)
    if not voice then return false end
    release(voice);return true
end
function Pool:LoopVoice(key)
    for _, bankName in ipairs({"loop","music"}) do
        for _, voice in ipairs(self.banks[bankName]) do
            if voice.busy and voice.key==key then return voice end
        end
    end
end
function Pool:LoopState(key)
    local voice=self:LoopVoice(key)
    if not voice then return nil end
    return voice.sound.IsLoaded and "ready" or "loading"
end
function Pool:SetLoopGain(key,gain)
    local voice=self:LoopVoice(key)
    if not voice then return false end
    voice.sound.Volume=voice.baseVolume*math.clamp(gain,0,1)
    return true
end
function Pool:Play(source, cue, listener, channel, priority, key, initialGain)
    local position=source and source.Parent and positionOf(source)
    if source and (not position or not listener) then return false end
    if key~=nil and self:LoopVoice(key) then return true end
    local distance=position and (position-listener).Magnitude or 0
    local candidates={}
    for _, variant in ipairs(cue.variants) do
        if variant.volume>0 and (not source or distance<variant.distance) then candidates[#candidates+1]=variant end
    end
    if #candidates==0 then return false end
    local history=self.localHistory
    if source then
        history=self.last[source]
        if not history then history={};self.last[source]=history end
    end
    local index=random:NextInteger(1,#candidates)
    if #candidates>1 and history[cue.group]==candidates[index].key then index=index%#candidates+1 end
    local variant=candidates[index]
    local bankName=key~=nil and (channel=="Music" and "music" or "loop") or "oneShot"
    local bank=self.banks[bankName]
    local voice,weakest
    for _, v in ipairs(bank) do
        if not v.busy then voice=v;break end
        if not weakest or v.priority<weakest.priority or (v.priority==weakest.priority and v.started<weakest.started) then weakest=v end
    end
    if not voice and #bank<CAPS[bankName] then voice={};bank[#bank+1]=voice end
    -- Equal priority preserves the existing sound. Only higher priority steals.
    if not voice and weakest and priority>weakest.priority then voice=weakest;release(voice) end
    if not voice then return false end
    if not voice.sound then voice.sound=Instance.new("Sound");voice.sound.Name="Game1AudioVoice" end
    local sound=voice.sound
    sound.SoundId="rbxassetid://"..variant.assetId
    sound.SoundGroup=self.mixer.Group(channel)
    sound.Volume=variant.volume*(initialGain or 1)
    sound.RollOffMode=Enum.RollOffMode.Linear
    sound.RollOffMinDistance=0
    sound.RollOffMaxDistance=variant.distance
    sound.PlaybackSpeed=1+random:NextNumber(-variant.pitch,variant.pitch)/100
    sound.Looped=key~=nil
    sound.TimePosition=0
    sound.Parent=source or self.localParent
    local now=os.clock()
    voice.baseVolume=variant.volume;voice.busy=true;voice.source=source;voice.key=key;voice.priority=priority;voice.started=now
    voice.loadTimeout=bankName=="music" and 15 or bankName=="loop" and 8 or LOAD_TIMEOUT
    voice.deadline=now+voice.loadTimeout+variant.duration/sound.PlaybackSpeed+1
    history[cue.group]=variant.key
    sound:Play()
    return true
end
return table.freeze(Pool)
