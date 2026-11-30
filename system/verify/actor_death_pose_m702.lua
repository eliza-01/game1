-- Real controller step and shared hold, simulated local replication/streaming.
table.freeze=function(t)return t end
math.clamp=function(x,a,b)return math.max(a,math.min(b,x))end
Enum={AnimationPriority={Action4=4}}
local policy=dofile(arg[1])
local code=assert(io.open(arg[2])):read('*a')
local made=0
local asset='rbxassetid://140129007932289'
local function newTrack()
    local t={Animation={AnimationId=asset},Length=4.792,TimePosition=4.75,Speed=2.5,IsPlaying=true,Looped=false,WeightCurrent=1,WeightTarget=1,Priority=4,plays=0}
    function t:Play(_,w,s)self.plays=self.plays+1;self.IsPlaying=true;self.Speed=s;self.WeightCurrent=w;self.WeightTarget=w end
    function t:AdjustWeight(w,_)self.WeightCurrent=w;self.WeightTarget=w end
    function t:AdjustSpeed(s)self.Speed=s end
    function t:Stop()self.IsPlaying=false end
    function t:Destroy()self.destroyed=true end
    return t
end
local replica=newTrack()
local animator={tracks={replica}}
function animator:GetPlayingAnimationTracks()return self.tracks end
function animator:LoadAnimation(a)assert(a.AnimationId==asset);made=made+1;local t=newTrack();t.IsPlaying=false;return t end
function animator:IsDescendantOf(r)return r.animator==self end
local rig={animator=animator,FindFirstChildWhichIsA=function(self)return self.animator end}
local attrs={LifeState='Dying',Game1MnpcRigReady=true,DeathAnimationAssetId=asset}
local model={Name='guard',GetAttribute=function(_,k)return attrs[k] end,FindFirstChild=function()return rig end}
local env=setmetatable({RunService={IsStudio=function()return false end},Policy=policy,Visibility={Full=function()return true end},Instance={new=function()return {Destroy=function()end} end}},{__index=_G})
local body=code:sub(assert(code:find('local Controller = {}',1,true)),assert(code:find('local function remove(model)',1,true))-1)
local f=assert(load(body..'\nreturn {step=stepRecord,clear=clearTrack}', 'controller','t',env))()
local r={model=model,nextProbe=0}
f.step(r,.016,0);assert(r.track==replica and replica.Speed==0 and replica.IsPlaying and made==0)
-- Replication race: server is held, local replica has already stopped.
replica.IsPlaying=false;replica.WeightTarget=0;replica.WeightCurrent=.5
attrs.LifeState='DeathIdle';attrs.DeathTerminalPoseHeld=true;attrs.DeathAnimationTerminalTime=4.772
f.step(r,.016,.02);assert(replica.IsPlaying and replica.Speed==0 and replica.WeightCurrent==1 and replica.TimePosition==4.772 and replica.plays==1)
f.step(r,.016,.04);assert(replica.plays==1 and made==0)
f.clear(r);assert(not replica.destroyed)
-- Late viewer with no discoverable replicated track: exactly one own track.
animator.tracks={};f.step(r,.016,.2);assert(made==1 and r.owned and r.track.IsPlaying and r.track.Priority==4)
local owned=r.track;f.step(r,.016,.3);assert(made==1 and owned.plays==1)
animator.tracks={replica};f.step(r,.016,.42);assert(owned.destroyed and r.track==replica and not r.owned and not replica.destroyed)
f.clear(r);assert(not replica.destroyed)
attrs.LifeState='Alive';f.step(r,.016,.4);assert(made==1)
print('M702: predictive latch, stopped replica recovery, no repeated play, late viewer, ownership cleanup PASS')
