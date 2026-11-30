-- Plain Lua lifecycle test of the actual Runtime module; Roblox tracks mocked.
local registry = {layers={},curves={}}
local slotIds = {combat_idle={'11','21'},run={'12','22'},walk={'13','23'}}
local matrix = {1,0,0,0,1,0,0,0,1}
registry.curves.a={duration=1.5,intervals=1,samples={{matrix},{matrix}}}
registry.curves.b={duration=1,intervals=1,samples={{matrix},{matrix}}}
for slot, ids in pairs(slotIds) do
    registry.layers['human_male|'..slot]={skeletonSignature='rig',assetId=ids[1],duration=2,bridge='spine',
        consumers={['attack|99|'..ids[2]]={attackAssetId='99',baseAssetId=ids[2],attackCurve='a',baseCurve='b'}}}
end
local applied = {}
local function rotation(angle)
    local r = {angle = angle}
    function r:ToObjectSpace(other) return rotation(other.angle - self.angle) end
    function r:ToAxisAngle() return {X=0,Y=0,Z=1}, self.angle end
    return setmetatable(r,{__mul=function(a,b) return rotation(a.angle+b.angle) end})
end
local pose = {Sample=function(_,_,p) return rotation(p) end,Apply=function(_,_,a,b,w) applied={a,b,w} end}
local function service() return {WaitForChild=function(self,name) return name=='NativePlayerLowerRegistry' and registry or name=='PlayerBridgePose' and pose or self end} end
local disabled=false
local workspace={GetAttribute=function() return disabled end}
local run={Heartbeat={Wait=function() error('unexpected yield') end}}
game={GetService=function(_,name) return name=='Workspace' and workspace or name=='RunService' and run or service() end}
local originalRequire=require
require=function(module) if type(module)=='table' then return module end return originalRequire(module) end
math.clamp=function(x,l,h) return math.max(l,math.min(h,x)) end
table.freeze=function(t) return t end
table.clone=function(t) local r={} for k,v in pairs(t) do r[k]=v end return r end
CFrame={new=function(...) return {...} end,fromAxisAngle=function(axis,angle) return rotation(axis.Z*angle) end}
Vector3={new=function(x,y,z) local m=math.sqrt(x*x+y*y+z*z);return {Magnitude=m,Unit={X=x/m,Y=y/m,Z=z/m}} end}
math.atan2=math.atan2 or math.atan
local now=100; os.clock=function() return now end
local blend=dofile('src/client/character/animation/NativePlayerLocomotionBlend.luau')
script={Parent={WaitForChild=function() return blend end}}
Enum={AnimationPriority={Movement='Movement',Idle='Idle',Action2='Action2',Action3='Action3'}}
local deferred={}; task={defer=function(fn,reason) deferred[#deferred+1]=reason; fn(reason) end,delay=function(_,fn) fn() end}
local function track(id,length,playing)
    local t={Animation={AnimationId='rbxassetid://'..id},Length=length,IsPlaying=playing or false,Speed=1,WeightCurrent=1,TimePosition=0,Priority='Movement',mutations=0}
    function t:Play(_,w,s) self.IsPlaying=true;self.Speed=s; if not self.staleOnPlay then self.WeightCurrent=w;self.fade=nil end;self.mutations=self.mutations+1 end
    function t:Stop() self.IsPlaying=false;self.fade=nil;self.mutations=self.mutations+1 end
    function t:AdjustSpeed(s) self.Speed=s;self.mutations=self.mutations+1 end
    function t:AdjustWeight(w,d)
        self.mutations=self.mutations+1
        if d and d>0 then self.fade={from=self.WeightCurrent,goal=w,time=0,duration=d}
        else self.WeightCurrent=w;self.fade=nil end
    end
    function t:Advance(dt)
        if self.IsPlaying and self.fade then
            local f=self.fade;f.time=math.min(f.time+dt,f.duration)
            self.WeightCurrent=f.from+(f.goal-f.from)*f.time/f.duration
            if f.time>=f.duration then self.fade=nil end
        end
    end
    function t:Destroy() error('must not destroy cached/replicated track') end
    return t
end
local tracks={['99']=track('99',1.5)}
for _,ids in pairs(slotIds) do tracks[ids[1]]=track(ids[1],2); tracks[ids[2]]=track(ids[2],1,true) end
local function advance(dt) now=now+dt; for _,t in pairs(tracks) do t:Advance(dt) end end
local animator={GetPlayingAnimationTracks=function() local a={} for _,t in pairs(tracks) do if t.IsPlaying then a[#a+1]=t end end return a end}
local visual={FindFirstChildWhichIsA=function() return {FindFirstChildOfClass=function() return animator end} end}
local attrs={AnimationProfileId='human_male',CharacterSkeletonSignature='rig'}
local model={GetAttribute=function(_,n) return attrs[n] end,FindFirstChild=function() return visual end}
local native=dofile('src/client/character/animation/NativePlayerLowerTrack.luau')
local desc={clipId='attack',animationId='rbxassetid://99',priority='Action'}
local plan=assert(native.Plan(model,desc)); assert(#native.PrewarmDescriptors(model)==3)
attrs.CharacterSkeletonSignature='wrong';local noPlan,why=native.Plan(model,desc);assert(not noPlan and why=='missing/incompatible layer: combat_idle');attrs.CharacterSkeletonSignature='rig'
disabled=true; assert(not native.Plan(model,desc)); disabled=false
local row=registry.layers['human_male|walk'];registry.layers['human_male|walk']=nil;assert(not native.Plan(model,desc));registry.layers['human_male|walk']=row
local baseDescriptor={animationId='rbxassetid://22',clipId='original_run'}
assert(native.BaseDescriptor(plan,'run',baseDescriptor,{})==baseDescriptor)
assert(native.BaseDescriptor(plan,'run',nil,{baseDescriptor})==baseDescriptor)
assert(native.BaseDescriptor(plan,'run',nil,{}).animationId=='rbxassetid://22')
local slot='run';local base=tracks['22'];base.Speed=1.4;base.TimePosition=.3
local cache={animator=animator,Get=function(_,d) return tracks[d.animationId:match('%d+$')] end,IsLoaded=function(_,t) return t and t.Length>.01 end}
local fallback=0;local context={plan=plan,cache=cache,getBase=function() return base,slot end,fallback=function() fallback=fallback+1 end}
local bridge,host={Name='spine',Parent=true},{Parent=true}
assert(not native.Prepare(context,desc,bridge,host,function() return false end))
local owner=assert(native.Prepare(context,desc,bridge,host,function() return true end))
owner:Start(.65)
assert(tracks['99'].IsPlaying and tracks['12'].IsPlaying)
assert(math.abs(tracks['12'].Speed-2.8)<1e-8 and tracks['99'].Speed==.65)
assert(math.abs(tracks['12'].TimePosition-.6)<1e-8)
owner:Before(.5); assert(owner:Correct() and applied[3]==.5)
base.Speed=-.65;owner:Before(.75);assert(math.abs(tracks['12'].Speed+1.3)<1e-8 and tracks['99'].Speed==.65)
-- Idle/run/walk transition starts both pairs, with identical crossfade.
slot='walk';base=tracks['23'];base.TimePosition=.2
-- M703 observed cached lower starting from .78 while base was .086.
-- Simulate Play retaining a residual fade/current weight on both tracks.
base.WeightCurrent=.08642; tracks['13'].WeightCurrent=.77778; tracks['13'].staleOnPlay=true
tracks['13'].fade={from=.77778,goal=1,time=0,duration=.15}
assert(context.selectBase(base,slot,.5));owner:Before(.25)
assert(base.WeightCurrent>0 and base.WeightCurrent<=.0001 and base.WeightCurrent==tracks['13'].WeightCurrent and not tracks['13'].fade)
assert(tracks['12'].IsPlaying and tracks['13'].IsPlaying and tracks['13'].Speed==1)
assert(math.abs(tracks['13'].TimePosition-.4)<1e-8)
advance(.075);owner:Before(.25);assert(owner:Correct())
assert(math.abs(tracks['12'].WeightCurrent-.5)<.001 and math.abs(tracks['13'].WeightCurrent-.5)<.001)
assert(math.abs(tracks['23'].WeightCurrent-tracks['13'].WeightCurrent)<1e-8)
-- Reverse an unfinished fade, then select third slot without a fourth pair.
slot='run';base=tracks['22'];assert(context.selectBase(base,slot,-.65));advance(.04);owner:Before(.4);assert(owner:Correct())
slot='combat_idle';base=tracks['21'];assert(context.selectBase(base,slot,1));advance(.05);owner:Before(.4);assert(owner:Correct())
local count=0;for _ in pairs(owner.blend.pairs) do count=count+1 end;assert(count==3)
local transition,present=native.FindReplicated(model,plan);assert(present and transition.pairs.run and transition.pairs.walk and transition.pairs.combat_idle)
local remote=native.Observe(plan,bridge,host,transition);assert(remote:Correct());remote:Destroy()
advance(.151);owner:Before(.4);assert(owner:Correct());assert(not tracks['12'].IsPlaying and not tracks['13'].IsPlaying)
slot='walk';base=tracks['23'];assert(context.selectBase(base,slot,.5));advance(.151);owner:Before(.25);assert(owner:Correct());assert(not tracks['11'].IsPlaying)
-- No weight commands once a stable pair has been reached.
local steady=base.mutations+tracks['13'].mutations;advance(.016);owner:Before(.25);assert(base.mutations+tracks['13'].mutations==steady)
-- Repeated transitions with stale cached weights, including 30/60/144 FPS.
for _,fps in ipairs({30,60,144}) do
    for _,target in ipairs({'combat_idle','walk','run','walk'}) do
        slot=target;local ids=slotIds[slot];base=tracks[ids[2]]
        base.WeightCurrent=.91;tracks[ids[1]].WeightCurrent=.22;tracks[ids[1]].staleOnPlay=true
        assert(context.selectBase(base,slot,.5))
        for i=1,math.ceil(.15*fps)+1 do
            advance(1/fps);owner:Before(.25);assert(owner:Correct())
            local sum=0;for _,p in pairs(owner.blend.pairs) do
                assert(math.abs(p.base.WeightCurrent-p.lower.WeightCurrent)<1e-8)
                sum=sum+p.base.WeightCurrent
            end
            assert(math.abs(sum-1)<1e-8)
        end
    end
end
-- Exit must command actual zero, not the old residual Action2 weight.
owner:Before(0);assert(tracks['99'].WeightCurrent==.0001) -- nonterminal entry
owner:Before(0,true);assert(tracks['99'].WeightCurrent==0 and tracks['13'].IsPlaying and base.IsPlaying)
owner:Before(.25);assert(tracks['99'].WeightCurrent==.25)
local observed,present=native.FindReplicated(model,plan);assert(present and observed.lower==tracks['13'])
local observer=native.Observe(plan,bridge,host,observed)
local mutations=tracks['99'].mutations+tracks['13'].mutations+base.mutations
assert(observer:Correct());observer:Destroy();assert(mutations==tracks['99'].mutations+tracks['13'].mutations+base.mutations)
-- M703: an isolated failure must not hand off; three failures retain the
-- original gate and include the actual track state, not just a generic label.
tracks['13'].WeightCurrent=.8
assert(not owner:Correct());assert(fallback==0)
tracks['13'].WeightCurrent=1;assert(owner:Correct());assert(owner.misses==0)
tracks['13'].WeightCurrent=.8
assert(not owner:Correct());assert(not owner:Correct());assert(fallback==0)
assert(not owner:Correct());assert(fallback==1)
assert(deferred[#deferred]:find('pose gate=pair_weight',1,true))
assert(deferred[#deferred]:find('slot=walk',1,true))
assert(deferred[#deferred]:find('w=0.80000',1,true))
tracks['13']:Stop();owner:Before(.5);owner:Before(.5);assert(fallback==1)
owner:Destroy();assert(not tracks['99'].IsPlaying and base.IsPlaying)
assert(not native.FindReplicated(model,plan))
print('M701 native player lifecycle, paired crossfade, reversal, three-way blend, observer PASS')
