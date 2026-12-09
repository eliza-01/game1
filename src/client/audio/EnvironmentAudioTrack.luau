-- At most two voices per channel. Equal groups retain playback position.
local Track={}
Track.__index=Track
function Track.new(engine,channel)
    return setmetatable({engine=engine,channel=channel,serial=0,retry=0,fade=2,target=1},Track)
end
local function stop(self,voice)
    if voice then self.engine.StopLoop(voice.key) end
end
local function ramp(voice,target)
    if voice and voice.target~=target then
        voice.from=voice.gain;voice.target=target;voice.elapsed=0
    end
end
local function advance(self,voice,dt)
    if voice.gain==voice.target then return end
    voice.elapsed=voice.elapsed+dt
    local alpha=self.fade>0 and math.min(1,voice.elapsed/self.fade) or 1
    local value=voice.from+(voice.target-voice.from)*alpha
    if value~=voice.gain then
        voice.gain=value;self.engine.SetLoopGain(voice.key,value)
    end
end
function Track:Set(cue,fade,gain)
    self.fade=fade;self.target=gain or 1
    if self.target==0 then cue=nil end
    local group=cue and cue.group
    if group==(self.desired and self.desired.group) then
        ramp(self.current,self.target);return
    end
    self.desired=cue;self.retry=0
    if self.outgoing and self.outgoing.group==group then
        -- Re-entering a zone during its fade reverses the existing voices.
        self.current,self.outgoing=self.outgoing,self.current
        ramp(self.current,self.target);ramp(self.outgoing,0);return
    end
    -- Preserve the louder tail on rapid transitions; never keep a third voice.
    if self.current and (not self.outgoing or self.current.gain>=self.outgoing.gain) then
        stop(self,self.outgoing);self.outgoing=self.current
    else stop(self,self.current) end
    self.current=nil;ramp(self.outgoing,0)
end
function Track:Update(dt)
    local engine=self.engine
    self.retry=math.max(0,self.retry-dt)
    local state=self.current and engine.LoopState(self.current.key)
    if self.current and not state then self.current=nil;self.retry=10 end
    if self.outgoing and not engine.LoopState(self.outgoing.key) then self.outgoing=nil end
    if self.desired and not self.current and self.retry==0 then
        self.serial=self.serial+1
        local key="environment:"..self.channel..":"..self.serial
        if engine.StartLoop(key,nil,self.desired,self.channel,engine.Priority.Ambient,0) then
            self.current={key=key,group=self.desired.group,gain=0,target=0}
            ramp(self.current,self.target)
            state=engine.LoopState(key)
        else self.retry=10 end
    end
    local ready=self.current and state=="ready"
    -- Old audio continues during loading. Failed loads release the tail and retry with backoff.
    if ready then advance(self,self.current,dt) end
    if self.outgoing and (ready or not self.current) then
        advance(self,self.outgoing,dt)
        if self.outgoing.gain==0 then stop(self,self.outgoing);self.outgoing=nil end
    end
end
return Track
