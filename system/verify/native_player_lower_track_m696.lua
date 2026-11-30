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
local pose = {Sample=function(_,_,p) return p end,Apply=function(_,_,a,b,w) applied={a,b,w} end}
local function service() return {WaitForChild=function(self,name) return name=='NativePlayerLowerRegistry' and registry or name=='PlayerBridgePose' and pose or self end} end
local disabled=false
local workspace={GetAttribute=function() return disabled end}
local run={Heartbeat={Wait=function() error('unexpected yield') end}}
game={GetService=function(_,name) return name=='Workspace' and workspace or name=='RunService' and run or service() end}
local originalRequire=require
require=function(module) if type(module)=='table' then return module end return originalRequire(module) end
math.clamp=function(x,l,h) return math.max(l,math.min(h,x)) end
table.clone=function(t) local r={} for k,v in pairs(t) do r[k]=v end return r end
CFrame={new=function(...) return {...} end}
Enum={AnimationPriority={Movement='Movement',Idle='Idle',Action2='Action2',Action3='Action3'}}
local deferred={}; task={defer=function(fn,reason) deferred[#deferred+1]=reason; fn(reason) end}
local function track(id,length,playing)
    local t={Animation={AnimationId='rbxassetid://'..id},Length=length,IsPlaying=playing or false,Speed=1,WeightCurrent=1,TimePosition=0,Priority='Movement',mutations=0}
    function t:Play(_,w,s) self.IsPlaying=true;self.Speed=s;self.WeightCurrent=w;self.mutations=self.mutations+1 end
    function t:Stop() self.IsPlaying=false;self.mutations=self.mutations+1 end
    function t:AdjustSpeed(s) self.Speed=s;self.mutations=self.mutations+1 end
    function t:AdjustWeight(w) self.WeightCurrent=w;self.mutations=self.mutations+1 end
    function t:Destroy() error('must not destroy cached/replicated track') end
    return t
end
local tracks={['99']=track('99',1.5)}
for _,ids in pairs(slotIds) do tracks[ids[1]]=track(ids[1],2); tracks[ids[2]]=track(ids[2],1,true) end
local animator={GetPlayingAnimationTracks=function() local a={} for _,t in pairs(tracks) do if t.IsPlaying then a[#a+1]=t end end return a end}
local visual={FindFirstChildWhichIsA=function() return {FindFirstChildOfClass=function() return animator end} end}
local attrs={AnimationProfileId='human_male',CharacterSkeletonSignature='rig'}
local model={GetAttribute=function(_,n) return attrs[n] end,FindFirstChild=function() return visual end}
local native=dofile('src/client/character/animation/NativePlayerLowerTrack.luau')
local desc={clipId='attack',animationId='rbxassetid://99',priority='Action'}
local plan=assert(native.Plan(model,desc)); assert(#native.PrewarmDescriptors(model)==3)
attrs.CharacterSkeletonSignature='wrong';assert(not native.Plan(model,desc));attrs.CharacterSkeletonSignature='rig'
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
-- A successor base/Lower switch retires old lower; phase and speed independent.
slot='walk';base=tracks['23'];base:Play(0,1,.5);base.TimePosition=.2
owner:Before(.25);assert(not tracks['12'].IsPlaying and tracks['13'].IsPlaying and tracks['13'].Speed==1)
assert(math.abs(tracks['13'].TimePosition-.4)<1e-8)
-- Exit must command actual zero, not the old residual Action2 weight.
owner:Before(0);assert(tracks['99'].WeightCurrent==.0001) -- nonterminal entry
owner:Before(0,true);assert(tracks['99'].WeightCurrent==0 and tracks['13'].IsPlaying and base.IsPlaying)
owner:Before(.25);assert(tracks['99'].WeightCurrent==.25)
local observed,present=native.FindReplicated(model,plan);assert(present and observed.lower==tracks['13'])
local observer=native.Observe(plan,bridge,host,observed)
local mutations=tracks['99'].mutations+tracks['13'].mutations+base.mutations
assert(observer:Correct());observer:Destroy();assert(mutations==tracks['99'].mutations+tracks['13'].mutations+base.mutations)
tracks['13']:Stop();owner:Before(.5);owner:Before(.5);assert(fallback==1)
owner:Destroy();assert(not tracks['99'].IsPlaying and base.IsPlaying)
assert(not native.FindReplicated(model,plan))
print('M696 native player lifecycle/identity/phase/speed/observer PASS')
