-- Real clock/sampler and pool; deterministic track / Sound doubles.
table.freeze=function(t)return t end
typeof=type -- no fixed world points in this legacy fixture
math.clamp=function(x,a,b)return math.max(a,math.min(b,x))end
local clock=dofile('src/shared/audio/SoundMarkerClock.luau')
local node={}
node.WaitForChild=function(_,k)return k=='SoundMarkerClock' and k or node end
game={GetService=function()return node end}
require=function(k)assert(k=='SoundMarkerClock');return clock end
local Sampler=dofile('src/client/audio/TrackCueSampler.luau')
local run={slot='run',markers={{time=.2,event='step'},{time=.7,event='step'}}}
local function newTrack(speed,length,phase)
    return {Length=length,Speed=speed,TimePosition=length*(phase or 0),IsPlaying=true,Looped=true}
end
local function eq(a,b)assert(a==b,tostring(a)..' != '..tostring(b))end
local function sample(state,track,row,dt,fresh,started,out)
    Sampler.Step(state,track,row,dt,'all',fresh,started,function(m)out[#out+1]=m.time end)
end
-- Source length 0.8 s: the actual cycle becomes 8 s at 10% speed.
for _,speed in ipairs({.1,.25,.5,1,2}) do
    local len=.8;local track=newTrack(speed,len);local state={};local out={};local fired={}
    sample(state,track,run,0,true,false,out)
    local dt=1/60;local elapsed=0
    while elapsed < len/speed do
        elapsed=elapsed+dt;track.TimePosition=(elapsed*speed)%len
        local n=#out;sample(state,track,run,dt,false,false,out)
        if #out>n then fired[#fired+1]=elapsed end
    end
    eq(#out,2);eq(out[1],.2);eq(out[2],.7)
    for i,t in ipairs({.2,.7}) do
        local expected=t*len/speed
        assert(fired[i]>=expected-1e-8 and fired[i]<=expected+dt+1e-8,'early/late step at speed '..speed)
    end
end
-- Two close markers must not be retroactively emitted on startup or seek.
local near={slot='run',markers={{time=.02,event='step'},{time=.04,event='step'}}}
local track=newTrack(.1,1,.05);local state={};local out={}
sample(state,track,near,.033,false,true,out);eq(#out,0)
track.TimePosition=.01;state={};sample(state,track,near,.033,true,false,out)
track.TimePosition=.05;sample(state,track,near,.033,false,false,out);eq(#out,0)
-- False loop wrap when a slow track is moved from 96% to 2%.
local wrap={slot='run',markers={{time=0,event='step'},{time=.98,event='step'}}}
state={};track.TimePosition=.96;sample(state,track,wrap,.033,true,false,out)
track.TimePosition=.02;sample(state,track,wrap,.033,false,false,out);eq(#out,0)
-- Genuine wrap + two authored contacts in a normal tick => both preserved.
state={};track.Speed=1;track.TimePosition=.96;sample(state,track,wrap,.033,true,false,out)
track.TimePosition=.02;sample(state,track,wrap,.06,false,false,out);eq(#out,2);eq(out[1],.98);eq(out[2],0)
-- A frame hitch cannot replay a contact long since passed.
state={};out={};track.TimePosition=.1;sample(state,track,run,.03,true,false,out)
track.TimePosition=.95;sample(state,track,run,.85,false,false,out);eq(#out,0)
-- Hitch with recent contact retains only that contact.
state={};track.TimePosition=.1;sample(state,track,run,.03,true,false,out)
track.TimePosition=.72;sample(state,track,run,.62,false,false,out);eq(#out,1);eq(out[1],.7)
-- Pause / resume and physical reverse crossing.
state={};out={};track.Speed=.2;track.TimePosition=.19;sample(state,track,run,.03,true,false,out)
track.Speed=0;sample(state,track,run,1,false,false,out);eq(#out,0)
track.Speed=.2;track.TimePosition=.201;sample(state,track,run,.06,false,false,out);eq(#out,1)
track.Speed=-.2;track.TimePosition=.199;sample(state,track,run,.02,false,false,out);eq(#out,2)
-- A late observer never replays already-passed contacts.
state={};out={};track.Speed=.1;track.TimePosition=.75;sample(state,track,run,.033,true,false,out);eq(#out,0)

-- M798b: replicated phase arrives late, with a physically plausible
-- correction across a step. Old 20 ms slack lost the contact entirely.
state={};out={};track=newTrack(1,1,.15)
sample(state,track,run,.033,true,false,out)
track.TimePosition=.24;sample(state,track,run,.033,false,false,out);eq(#out,1);eq(out[1],.2)
sample(state,track,run,.033,false,false,out);eq(#out,1)
-- Fresh genuine contacts can be older than 80 ms (frame delivery jitter).
state={};out={};track=newTrack(1,1,.19)
sample(state,track,run,.033,true,false,out)
track.TimePosition=.31;sample(state,track,run,.12,false,false,out);eq(#out,1)
-- Known new owner can emit a time-zero step even if AnimationPlayed was missed.
state={};out={};track=newTrack(1,1,.01)
sample(state,track,wrap,.033,false,false,out);eq(#out,1);eq(out[1],0)
-- A late observer cannot replay the same initial marker.
state={};out={};sample(state,track,wrap,.033,true,false,out);eq(#out,0)
-- A real hitch may cross multiple recent contacts, but never bursts them.
state={};out={};track=newTrack(1,1,.01)
sample(state,track,near,.033,true,false,out)
track.TimePosition=.18;sample(state,track,near,.17,false,false,out);eq(#out,1);eq(out[1],.04)
-- Ordinary sample may contain multiple authored layers; no artificial limit.
state={};out={};track=newTrack(1,1,.01)
sample(state,track,near,.033,true,false,out)
track.TimePosition=.05;sample(state,track,near,.04,false,false,out);eq(#out,2)
-- Attacks retain the strict phase policy and reverse bounce suppression.
local attack={slot='attack',markers={{time=.2,event='attack'}}}
state={};out={};track=newTrack(1,1,.15);track.Looped=false
sample(state,track,attack,.033,true,false,out)
track.TimePosition=.24;sample(state,track,attack,.033,false,false,out);eq(#out,0)
track.Speed=-1;track.TimePosition=.19;sample(state,track,attack,.05,false,false,out);eq(#out,0)

-- Cold step voices must not queue Sound:Play or burst after loading.
warn=function()end
local now=0;os.clock=function()return now end
Random={new=function()return {NextInteger=function(_,a)return a end,NextNumber=function()return 0 end}end}
Enum={RollOffMode={Linear='Linear'}}
local made={};local loaded=false
Instance={new=function(kind)
    assert(kind=='Sound');local s={IsLoaded=loaded,IsPlaying=false,plays=0}
    function s:Play()self.IsPlaying=true;self.plays=self.plays+1 end
    function s:Stop()self.IsPlaying=false end
    made[#made+1]=s;return s
end}
local position=setmetatable({},{__sub=function()return {Magnitude=0}end})
local root={Parent=true,Position=position,IsA=function(_,k)return k=='BasePart'end}
local Pool=dofile('src/client/audio/SpatialSoundPool.luau');local pool=Pool.new({}, {Group=function()return {}end})
local step={event='step',group='boots',variants={{key='a',assetId='1',volume=1,pitch=0,distance=80,duration=.3}}}
local function play()assert(pool:Play(root,step,position,'Characters',2))end
local function tick(t)now=t;return pool:Update(now,position)end
play();eq(made[1].plays,0);tick(.04);eq(made[1].plays,0)
-- Old pending voice cancelled by a newer contact; reused within budget.
play();eq(#made,1);made[1].IsLoaded=true;tick(.07);eq(made[1].plays,1)
made[1].IsPlaying=false;tick(.08);made[1].IsLoaded=false;play()
made[1].IsLoaded=true;tick(.34);eq(made[1].plays,1);eq(made[1].Parent,nil)
-- Warm clip starts immediately at next marker.
play();eq(made[1].plays,2)
-- A genuinely cold step that takes 150 ms to load is now accepted.
made[1].IsPlaying=false;tick(.35);made[1].IsLoaded=false;play()
made[1].IsLoaded=true;tick(.50);eq(made[1].plays,3)
-- A second warm step can overlap a playing step, within the same cap.
loaded=true;play();eq(#made,2);eq(made[2].plays,1);eq(made[1].IsPlaying,true)
-- Two rotating assets retain their exact cached idle voices instead of
-- repeatedly replacing the first free SoundId and restarting load.
for _,sound in ipairs(made)do sound.IsPlaying=false end;tick(.51)
local other={event='step',group='boots_other',variants={{key='b',assetId='2',volume=1,pitch=0,distance=80,duration=.3}}}
assert(pool:Play(root,other,position,'Characters',2));eq(#made,3);eq(made[3].SoundId,'rbxassetid://2')
made[3].IsPlaying=false;tick(.52);play();eq(#made,3);eq(made[1].SoundId,'rbxassetid://1');eq(made[1].plays,4)
-- Two cold layers in one sampling tick are not cancelled by one another.
local layers=Pool.new({}, {Group=function()return {}end})
loaded=false;local n=#made
assert(layers:Play(root,step,position,'Characters',2))
assert(layers:Play(root,other,position,'Characters',2))
eq(#made,n+2);made[n+1].IsLoaded=true;made[n+2].IsLoaded=true
now=.62;layers:Update(now,position);eq(made[n+1].plays,1);eq(made[n+2].plays,1)
-- Separate test pool is no longer used; count original bank independently.
made[n+2].IsPlaying=false;made[n+1].IsPlaying=false;layers:Update(now,position)
loaded=true
-- Voice budget stays bounded even when all contacts overlap.
for i=1,23 do assert(pool:Play(root,step,position,'Characters',2)) end
assert(not pool:Play(root,step,position,'Characters',2));eq(#pool.banks.oneShot,24);eq(#made,26)
print('M798b actual clock/sampler/pool: slow 0.1x–2x, phase jitter, first step, layering, hitch, cold load, variant cache and voice cap PASS')

-- M799b: same real pool, exact local contact policy, warm before playback.
local warmParent={}
local strict=Pool.new(warmParent,{Group=function()return{}end})
local cue={event='step',group='local',variants={{key='a',assetId='11',volume=1,pitch=0,distance=80,duration=.3},{key='b',assetId='12',volume=1,pitch=0,distance=80,duration=.3}}}
loaded=false;strict:WarmSteps({cue,cue});eq(#strict.banks.oneShot,2)
local sa,sb=strict.banks.oneShot[1].sound,strict.banks.oneShot[2].sound
assert(sa.Parent==warmParent and sb.Parent==warmParent and sa.plays==0 and sb.plays==0)
sb.IsLoaded=true
local ok,why,id=strict:Play(root,cue,position,'Characters',4,nil,nil,true)
assert(ok and why=='play' and id=='rbxassetid://12' and sb.plays==1)
sb.IsPlaying=false;strict:Update(now+.04,position);eq(sb.Parent,warmParent)
-- Both cold: there is no deferred Play, even if they later finish loading.
sa.IsLoaded=false;sb.IsLoaded=false
ok,why=strict:Play(root,cue,position,'Characters',4,nil,nil,true)
assert(not ok and why=='cold')
sa.IsLoaded=true;sb.IsLoaded=true;strict:Update(now+.2,position)
eq(sa.plays,0);eq(sb.plays,1)
ok,why=strict:Play(root,cue,position,'Characters',4,nil,nil,true)
assert(ok and why=='play' and sa.plays==1)
-- Warm budget is bounded; duplicate IDs do not consume additional voices.
local many={};for i=1,40 do many[i]={variants={{assetId=tostring(100+i),volume=1}}} end
local bounded=Pool.new(warmParent,{Group=function()return{}end})
bounded:WarmSteps(many);eq(#bounded.banks.oneShot,16)
bounded:WarmSteps(many);eq(#bounded.banks.oneShot,16)
print('M799b warm variants, immediate local play, no queued late local step, 16-ID warm budget PASS')
