-- One client-local, bounded pool. Source root is stable across FULL/DUMMY swaps.
-- No emitter Parts, no replication, no loading or changing actor rigs.
local Pool = {}
local voices = {}
local last = setmetatable({}, {__mode="k"})
local warned = {}
local random = Random.new()
local MAX_VOICES = 24
local LOAD_TIMEOUT = 2
local function rootOf(model)
    local root = model and model:FindFirstChild("HumanoidRootPart")
    return root and root:IsA("BasePart") and root or nil
end
local function release(voice)
    local sound = voice.sound
    if sound and sound.Parent then sound:Stop(); sound.Parent=nil
    elseif voice.busy then
        -- A source root was destroyed; the parented Sound was destroyed too.
        voice.sound=nil
    end
    voice.busy=false
end
function Pool.Update(now, listener)
    for _, voice in ipairs(voices) do
        if voice.busy then
            local sound = voice.sound
            if not sound.Parent then release(voice)
            elseif not listener or (sound.Parent.Position-listener).Magnitude >= sound.RollOffMaxDistance then release(voice)
            elseif sound.IsLoaded then
                if not sound.IsPlaying or now > voice.deadline then release(voice) end
            elseif now-voice.started > LOAD_TIMEOUT then
                local id=sound.SoundId
                if not warned[id] then warned[id]=true; warn("[game1][sounds] audio unavailable or not permitted: "..id) end
                release(voice)
            end
        end
    end
end
function Pool.Play(model, cue, listener)
    if not listener or not model or not model.Parent then return end
    local root = rootOf(model)
    if not root then return end
    local distance=(root.Position-listener).Magnitude
    local candidates={}
    for _, variant in ipairs(cue.variants) do
        if variant.volume>0 and distance<variant.distance then candidates[#candidates+1]=variant end
    end
    if #candidates==0 then return end
    local history=last[model]
    if not history then history={};last[model]=history end
    local index=random:NextInteger(1,#candidates)
    if #candidates>1 and history[cue.group]==candidates[index].key then index=index%#candidates+1 end
    local variant=candidates[index]
    local voice
    for _, v in ipairs(voices) do if not v.busy then voice=v;break end end
    if not voice and #voices<MAX_VOICES then voice={};voices[#voices+1]=voice end
    -- Preserve current audio; do not allocate another Sound when saturated.
    if not voice then return end
    if not voice.sound then voice.sound=Instance.new("Sound");voice.sound.Name="Game1MonsterCue" end
    local sound=voice.sound
    sound.SoundId="rbxassetid://"..variant.assetId
    sound.Volume=variant.volume
    -- Native linear falloff: full gain at origin, zero at configured range.
    -- Do not multiply by distance again in the client scheduler.
    sound.RollOffMode=Enum.RollOffMode.Linear
    sound.RollOffMinDistance=0
    sound.RollOffMaxDistance=variant.distance
    sound.PlaybackSpeed=1+random:NextNumber(-variant.pitch,variant.pitch)/100
    sound.Looped=false
    sound.Parent=root
    local now=os.clock()
    voice.busy=true;voice.started=now;voice.deadline=now+LOAD_TIMEOUT+variant.duration/sound.PlaybackSpeed+1
    history[cue.group]=variant.key
    sound:Play()
end
return table.freeze(Pool)
