-- Shared bounded voice allocator. Spatial sources are existing BaseParts or
-- Attachments; local voices live in SoundService. Fixed world contacts use
-- one reusable Attachment per admitted one-shot voice (never a per-hit Part).
local Pool = {}
Pool.__index = Pool
local random = Random.new()
local LOAD_TIMEOUT = 2
local STEP_LOAD_WINDOW = .25
local STEP_LAYER_WINDOW = 1/30
local IMPACT_LOAD_WINDOW = .18
local WORLD_ACTION_LOAD_WINDOW = .4
local CAPS = {oneShot=24, loop=6, music=2}
local STEP_WARM_CAP = 16
local function ensureSound(voice)
    if not voice.sound then voice.sound=Instance.new("Sound");voice.sound.Name="Game1AudioVoice" end
    return voice.sound
end
local function positionOf(source)
    if source:IsA("Attachment") then return source.WorldPosition end
    if source:IsA("BasePart") then return source.Position end
    return nil
end
local function release(voice)
    local sound=voice.sound
    if sound and sound.Parent then sound:Stop(); sound.Parent=voice.warmParent
    elseif voice.busy then voice.sound=nil;voice.warm=nil;voice.warmParent=nil end -- destroyed with source
    voice.busy=false;voice.key=nil;voice.source=nil;voice.baseVolume=nil;voice.pendingStep=nil;voice.pendingImpact=nil;voice.pendingEquipment=nil;voice.pendingLoad=nil;voice.event=nil
end
function Pool.new(localParent, mixer)
    return setmetatable({localParent=localParent,mixer=mixer,banks={oneShot={},loop={},music={}},
        last=setmetatable({}, {__mode="k"}),warned={},misses={},localHistory={}},Pool)
end
-- Bounded, actionable warnings for Observability (not one log per step).
function Pool:ReportMiss(reason,id,event,threshold)
    local key=reason..":"..id
    if self.warned[key] then return end
    local n=(self.misses[key] or 0)+1
    self.misses[key]=n
    if n >= (threshold or 1) then
        self.warned[key]=true;self.misses[key]=nil
        warn("[game1][sounds] "..reason.." · "..tostring(event or "cue").." · "..id)
    end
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
                elseif voice.pendingStep or voice.pendingImpact or voice.pendingEquipment or voice.pendingLoad then
                    -- Steps/impacts have short freshness windows; equipment cues
                    -- can finish loading independently of subsequent switches.
                    if now > (voice.pendingStep or voice.pendingImpact or voice.pendingEquipment or voice.pendingLoad) then
                        self:ReportMiss("load expired",sound.SoundId,voice.event,voice.pendingStep and 3 or 1)
                        release(voice)
                    elseif sound.IsLoaded then voice.pendingStep=nil;voice.pendingImpact=nil;voice.pendingEquipment=nil;voice.pendingLoad=nil;sound:Play() end
                elseif sound.IsLoaded then
                    if not sound.IsPlaying or (not sound.Looped and now>voice.deadline) then release(voice) end
                elseif now-voice.started>voice.loadTimeout then
                    self:ReportMiss("load expired",sound.SoundId,voice.event,voice.event=="step" and 3 or 1)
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
-- Warm actual reusable Sound objects, not a second pool. Keep one variant
-- per distinct group first, then additional variants. No playback or timer.
local function markWarm(bank,voice,parent)
    if not voice.warm then
        local count=0
        for _,other in ipairs(bank) do if other.warm then count=count+1 end end
        if count<STEP_WARM_CAP then voice.warm=true end
    end
    -- Keep even an unreserved cold voice loading, but do not protect it from
    -- reuse by other one-shots. The 8 non-reserved slots cannot disappear.
    voice.warmParent=parent
    voice.sound.Parent=parent
end
function Pool:WarmSteps(cues)
    local bank=self.banks.oneShot
    local ids,seen={},{}
    local depth=1
    while #ids<STEP_WARM_CAP do
        local more=false
        for _,cue in ipairs(cues) do
            local v=cue.variants[depth]
            if v then
                more=true
                local id="rbxassetid://"..v.assetId
                if v.volume>0 and not seen[id] then
                    seen[id]=true;ids[#ids+1]=id
                    if #ids>=STEP_WARM_CAP then break end
                end
            end
        end
        if not more then break end
        depth=depth+1
    end
    for _,id in ipairs(ids) do
        local found,free
        for _,voice in ipairs(bank) do
            if voice.sound and voice.sound.SoundId==id then
                found=voice;break
            elseif not voice.busy and not free and (not voice.sound or not seen[voice.sound.SoundId]) then free=voice end
        end
        if not found then
            if #bank<CAPS.oneShot then free={};bank[#bank+1]=free end
            if free then
                local sound=ensureSound(free)
                sound.SoundId=id;markWarm(bank,free,self.localParent)
            end
        elseif not found.busy then
            markWarm(bank,found,self.localParent)
        end
    end
end
-- Keep up to four selected hit variants resident in ordinary, stealable idle
-- voices. Never consume a protected footstep slot or reserve a second bank.
function Pool:WarmContacts(cues)
    local bank=self.banks.oneShot
    local seen,count={},0
    for _,cue in ipairs(cues) do
        for _,variant in ipairs(cue.variants) do
            local id="rbxassetid://"..variant.assetId
            if variant.volume>0 and not seen[id] then
                seen[id]=true
                local found,free
                for _,voice in ipairs(bank) do
                    if voice.sound and voice.sound.SoundId==id then found=voice;break end
                    if not free and not voice.busy and not voice.warm and (not voice.sound or not seen[voice.sound.SoundId]) then free=voice end
                end
                if not found then
                    if #bank<CAPS.oneShot then free={};bank[#bank+1]=free end
                    if free then
                        local sound=ensureSound(free)
                        sound.SoundId=id;free.warmParent=self.localParent;sound.Parent=self.localParent
                    end
                end
                if found or free then count=count+1 end
                if count>=4 then return end
            end
        end
    end
end
function Pool:Play(source, cue, listener, channel, priority, key, initialGain, immediateStep, mixEvent)
    local point = typeof(source)=="Vector3" and source or nil
    if point and key~=nil then return false end -- fixed positions are one-shot only
    if point then source=nil end
    local position=point or (source and source.Parent and positionOf(source))
    if (source or point) and (not position or not listener) then return false end
    if key~=nil and self:LoopVoice(key) then return true end
    local distance=position and (position-listener).Magnitude or 0
    local candidates={}
    for _, variant in ipairs(cue.variants) do
        if variant.volume>0 and (not (source or point) or distance<variant.distance) then candidates[#candidates+1]=variant end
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
    local footstep=bankName=="oneShot" and cue.event=="step" and source~=nil
    local equipmentCue=point~=nil and (cue.event=="equip" or cue.event=="unequip")
    local waterContact=point~=nil and (cue.event=="waterenter" or cue.event=="waterexit")
    local now=os.clock()
    -- Local steps and fixed impacts prefer a ready variant of the SAME group.
    -- Normal variation still applies when both are ready.
    if (footstep and immediateStep) or (point and cue.event=="hit") then
        local ready={}
        for _,v in ipairs(bank) do
            if not v.busy and v.sound and v.sound.IsLoaded then ready[v.sound.SoundId]=true end
        end
        if not ready["rbxassetid://"..variant.assetId] then
            for _,candidate in ipairs(candidates) do
                if ready["rbxassetid://"..candidate.assetId] then variant=candidate;break end
            end
        end
    end
    if footstep then
        for _, v in ipairs(bank) do
            -- Preserve layers emitted together, but a later contact
            -- supersedes a stale pending sound from this source.
            if v.busy and v.source==source and v.pendingStep and now-v.started>STEP_LAYER_WINDOW then release(v) end
        end
    end
    local soundId="rbxassetid://"..variant.assetId
    local voice,weakest,matching,empty,warmIdle,oldestEquipment,reusable
    for _, v in ipairs(bank) do
        if not v.busy then
            voice=voice or v
            if point then
                if v.sound and v.sound.SoundId==soundId then
                    matching=matching or v
                    if v.sound.IsLoaded then matching=v;break end
                end
                if not v.warm then
                    if not v.sound then empty=empty or v else reusable=reusable or v end
                else warmIdle=warmIdle or v end
            elseif not footstep then
                if not v.warm then voice=v;break end
                warmIdle=warmIdle or v;voice=nil
            end
            -- Retain the selected variant in the pool, even while cold.
            -- Prefer a ready exact match; never overwrite another cached
            -- footstep variant if the bounded bank still has room.
            if not v.sound then empty=empty or v
            elseif v.sound.SoundId==soundId then
                matching=matching or v
                if v.sound.IsLoaded then matching=v;break end
            end
        elseif not equipmentCue or not v.warm then
            if not weakest or v.priority<weakest.priority or (v.priority==weakest.priority and v.started<weakest.started) then weakest=v end
            if equipmentCue and (v.event=="equip" or v.event=="unequip") and v.priority<=priority and (not oldestEquipment or v.started<oldestEquipment.started) then oldestEquipment=v end
        end
    end
    if point then
        -- Never overwrite idle local-step warm IDs for an impact.
        voice=matching or empty or reusable
    elseif not footstep and not voice and #bank>=CAPS[bankName] then voice=warmIdle end
    if footstep then
        if matching or empty then voice=matching or empty
        elseif #bank<CAPS[bankName] then voice=nil end
    end
    if not voice and #bank<CAPS[bankName] then voice={};bank[#bank+1]=voice end
    -- Each equipment cue owns its own voice; only at saturation may a new cue
    -- replace an older equipment cue of equal/lower priority. Warm steps are protected.
    if not voice and weakest and priority>weakest.priority then voice=weakest;release(voice) end
    if not voice and equipmentCue and oldestEquipment then voice=oldestEquipment;release(voice) end
    if not voice then
        if immediateStep or equipmentCue or waterContact or cue.event=="death" or cue.event=="fall" then self:ReportMiss("pool rejected",soundId,cue.event,3) end
        return false,"pool",soundId
    end
    if point then
        if not voice.contactEmitter then
            local emitter=Instance.new("Attachment")
            emitter.Name="Game1AudioContact";emitter.Parent=workspace.Terrain
            voice.contactEmitter=emitter
        end
        voice.contactEmitter.WorldPosition=point
        source=voice.contactEmitter
    end
    local sound=ensureSound(voice)
    if sound.SoundId~=soundId then sound.SoundId=soundId;voice.warm=nil;voice.warmParent=nil end
    if footstep and immediateStep then
        sound.Parent=source
        if not sound.IsLoaded then
            -- Keep the object warming in SoundService, never a delayed Play.
            markWarm(bank,voice,self.localParent)
            self:ReportMiss("cold local step",soundId,cue.event,3)
            return false,"cold",soundId
        end
    end
    sound.SoundGroup=self.mixer.Group(channel,mixEvent or cue.event)
    sound.Volume=variant.volume*(initialGain or 1)
    sound.RollOffMode=Enum.RollOffMode.Linear
    sound.RollOffMinDistance=0
    sound.RollOffMaxDistance=variant.distance
    sound.PlaybackSpeed=1+random:NextNumber(-variant.pitch,variant.pitch)/100
    sound.Looped=key~=nil
    sound.TimePosition=0
    sound.Parent=source or self.localParent
    -- Keep a used impact asset loaded in its own existing idle voice.
    if point then voice.warmParent=self.localParent end
    voice.baseVolume=variant.volume;voice.busy=true;voice.source=source;voice.key=key;voice.priority=priority;voice.started=now;voice.event=cue.event
    voice.loadTimeout=bankName=="music" and 15 or bankName=="loop" and 8 or LOAD_TIMEOUT
    voice.deadline=now+voice.loadTimeout+variant.duration/sound.PlaybackSpeed+1
    history[cue.group]=variant.key
    if footstep and not sound.IsLoaded then
        if immediateStep then self:ReportMiss("cold local step",soundId,cue.event,3);release(voice);return false,"cold",soundId end
        voice.pendingStep=now+STEP_LOAD_WINDOW
        return true,"pending",soundId
    elseif equipmentCue and not sound.IsLoaded then
        voice.pendingEquipment=now+LOAD_TIMEOUT
        return true,"pending",soundId
    elseif waterContact and not sound.IsLoaded then
        -- Splash is a discrete movement event, not a millisecond-fresh hit.
        -- Reuse the normal bounded one-shot load deadline, never the impact window.
        voice.pendingLoad=now+LOAD_TIMEOUT
        return true,"pending",soundId
    elseif point and channel=="Objects" and not sound.IsLoaded then
        -- A hinge/lock contact is not combat timing. Drop it before the
        -- next normal interaction, rather than replaying a stale transition.
        voice.pendingLoad=now+WORLD_ACTION_LOAD_WINDOW
        return true,"pending",soundId
    elseif point and not sound.IsLoaded then
        voice.pendingImpact=now+IMPACT_LOAD_WINDOW
        return true,"pending",soundId
    elseif bankName=="oneShot" and not sound.IsLoaded then
        voice.pendingLoad=now+LOAD_TIMEOUT
        return true,"pending",soundId
    else sound:Play() end
    return true,"play",soundId
end
return table.freeze(Pool)
