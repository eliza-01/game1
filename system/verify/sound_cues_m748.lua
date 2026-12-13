-- Run the real pure crossing policy and the controller against Roblox doubles.
table.freeze=function(t)return t end
table.clear=function(t)for k in pairs(t)do t[k]=nil end end
math.clamp=function(x,lo,hi)return math.max(lo,math.min(hi,x))end
local Clock=dofile('src/shared/audio/SoundMarkerClock.luau')
local function crossed(prev,now,looped,travel,restart)
    local out={}
    Clock.Visit({{time=0},{time=.2},{time=.5},{time=.98}},prev,now,looped,travel,restart,function(m)out[#out+1]=m.time end)
    return table.concat(out,',')
end
assert(crossed(nil,.4,true,.05,false)=='')
assert(crossed(nil,.03,true,.05,true)=='0')
assert(crossed(.19,.21,true,.03,false)=='0.2')
assert(crossed(.95,.03,true,.08,false)=='0.98,0')
assert(crossed(.1,.8,true,.05,false)=='')
assert(crossed(.8,.3,false,.04,false)=='')
assert(crossed(.5,.4,true,2,false)=='')
assert(crossed(.5,.5,true,.1,false)=='')
local function signal()
    local listeners={}
    return {Connect=function(_,f)listeners[f]=true;return{Disconnect=function()listeners[f]=nil end}end,
            Fire=function(_,...)for f in pairs(listeners)do f(...)end end}
end
local Vec={};Vec.__index=function(self,k)if k=='Magnitude'then return math.abs(self.x)end end
Vec.__sub=function(a,b)return setmetatable({x=a.x-b.x},Vec)end
local function vec(x)return setmetatable({x=x},Vec)end
local position=vec(0)
local root={Parent=true,Position=vec(1),IsA=function(_,s)return s=='BasePart'end}
local attributes={MonsterSlug='guardian',Game1MonsterRuntime=true,Game1MnpcRigReady=true,LifeState='Alive',MonsterAnimationState='run'}
local playing={}
local animator={AnimationPlayed=signal(),GetPlayingAnimationTracks=function()return playing end,IsDescendantOf=function()return true end}
local rig={FindFirstChildWhichIsA=function()return animator end}
local model={Parent=true,IsA=function(_,kind)return kind=='Model'end,GetAttribute=function(_,k)return attributes[k]end,FindFirstChild=function(_,name)return name=='ImportedRig'and rig or name=='HumanoidRootPart'and root end}
local function track(id,p,looped)
    return {Animation={AnimationId='rbxassetid://'..id},Length=1,TimePosition=p,Speed=1,WeightTarget=1,WeightCurrent=1,IsPlaying=true,Looped=looped}
end
local run=track('10',.1,true);playing={run}
local lower=nil;local lowerId=nil
local heard={};local scans=0
local heartbeat=signal()
local workspace={CurrentCamera={CFrame={Position=position}}}
local marker=function(t,e)return {time=t,event=e,group=e,variants={{}}}end
local remote={OnClientEvent=signal(),IsA=function(_,kind)return kind=='RemoteEvent'end}
local data={guardian={radius=50,clipRadius=50,events={hit={group='hit',variants={{}}}},clips={['10']={slot='run',markers={marker(0,'step'),marker(.2,'step'),marker(.98,'step')}},['20']={slot='attack',markers={marker(.2,'attack'),marker(.2,'step')}},['30']={slot='death',markers={marker(.2,'death'),marker(.99,'fall')}}}}}
local modules={SoundCueData=data,SoundMarkerClock=Clock,MnpcClientSpatialIndex={Query=function()scans=scans+1;return{[model]=true}end},ActorLocalVisibility={Full=function()return true end},MonsterAttackLocomotionController={GetSoundLowerTrack=function()return lower,lowerId end},SoundEngine={Priority={Character=2,Combat=3},Subscribe=function(callback)heartbeat:Connect(function(dt)callback(dt,workspace.CurrentCamera.CFrame.Position)end)end,PlaySpatial=function(source,m,channel,priority,_,_,_,mixEvent)assert(source==root);if not m.event then assert(mixEvent==m.group)end;local combat=m.event=="attack" or not m.event;assert(channel==(combat and "Combat" or "Characters"));assert(priority==(combat and 3 or 2));heard[#heard+1]=m.event or m.group end}}
local lookup=setmetatable({},{__index=function(_,k)return k end});lookup.WaitForChild=function(_,k)return k end
local parent={actor=lookup,monster=lookup};script={Parent={Parent=parent,WaitForChild=lookup.WaitForChild}}
local shared={WaitForChild=function(_,k)if k=='audio'then return lookup else return k end end}
local replicated={WaitForChild=function(_,k)if k=='Game1Shared'then return shared elseif k=='Game1Remotes'then return {WaitForChild=function(_,name)assert(name=='MonsterSoundCue');return remote end} else return k end end}
task={spawn=function(fn)fn()end};typeof=function(v)return v==model and 'Instance' or type(v)end
game={GetService=function(_,k)return ({Workspace=workspace,RunService={Heartbeat=heartbeat},ReplicatedStorage=replicated})[k]end}
require=function(name)return assert(modules[name],name)end
modules.RunSurfaceSound={ForSample=function()return nil end,Radius=function(actor)return actor.clipRadius end}
modules.TrackCueSampler=dofile('src/client/audio/TrackCueSampler.luau')
modules.SoundEngine.WarmCues=function(cues,priority)assert(#cues==2 and priority==3 and cues[1].event=="death")end
local controller=dofile('src/client/audio/MonsterSoundController.luau');controller.Start()
local function step(dt)heartbeat:Fire(dt or .04)end
local function check(want)assert(table.concat(heard,',')==want,table.concat(heard,',')..' != '..want);heard={}end
step();check('');run.TimePosition=.15;step(.05);run.TimePosition=.21;step(.06);check('step')
-- A loop and initial marker are driven by actual phase, not time since spawn.
run.TimePosition=.95;step(.04);check('');run.TimePosition=.02;step(.08);check('step,step') -- two authored end/start contacts
local attack=track('20',.15,false);run.IsPlaying=false;playing={attack};attributes.MonsterAnimationState='attack';animator.AnimationPlayed:Fire(attack)
lower=track('10',.15,true);lowerId='10';step(.04);check('');attack.TimePosition=.21;lower.TimePosition=.21;step(.06);check('attack,step')
-- Death interrupts the lower composition, and the known terminal hold finishes only the remaining cue.
attack.IsPlaying=false;lower=nil;attributes.LifeState='Dying';attributes.MonsterAnimationState='death'
local death=track('30',.15,false);playing={death};animator.AnimationPlayed:Fire(death);step();death.TimePosition=.21;step(.06);check('death')
death.TimePosition=.97;step(.04);check('');attributes.LifeState='DeathIdle';death.TimePosition=.98;death.Speed=0;death.Looped=true;step(.04);check('fall');step(.04);check('')
attributes.Game1MnpcRigReady=false;step(.3);attributes.Game1MnpcRigReady=true;step(.3);check('')
remote.OnClientEvent:Fire(model,'hit');check('hit');remote.OnClientEvent:Fire(model,'unbound');check('');remote.OnClientEvent:Fire({},'hit');check('')
assert(scans<15)
print('M748 actual marker clock/controller: loop, seek, lower ownership, death terminal, late LOD observer OK')
