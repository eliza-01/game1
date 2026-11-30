-- Execute the actual runtime module with a small engine boundary double.
local now = 0
os.clock = function() return now end
math.clamp = function(x, a, b) return math.max(a, math.min(b, x)) end
table.freeze = function(t) return t end
table.find = function(t, item) for i,v in ipairs(t) do if v == item then return i end end end
local rotation = {}
rotation.Rotation = rotation
function rotation:Lerp() return self end
CFrame = {new = function() return rotation end}
Enum = {AnimationPriority = {Action3 = 3}}
Instance = {new = function() return {Destroy = function() end} end}
local key = 'npc|guard_02|132123582014306'
local registry = {[key] = {assetId='133414339558126', mask={'leg'}, attacks={'attack'},
    curve={duration=1.05, intervals=1, roots={'leg'}, samples={{{1,0,0,0,1,0,0,0,1}},{{1,0,0,0,1,0,0,0,1}}}}}}
local shared = {}; function shared:WaitForChild() return self end
local workspace = {GetAttribute=function() return false end}
game = {GetService=function(_, name) return name == 'Workspace' and workspace or shared end}
script = {Parent={Parent={WaitForChild=function() return "probe" end}}}
require = function(module) if module=="probe" then return {IsCapturing=function() return false end} end; return registry end
local Native = dofile('src/client/actor/NativeActorLowerTrack.luau')
local function fixture(length)
    local track = {Length=length or 0, IsPlaying=false, WeightCurrent=0, plays=0}
    function track:Play(_,weight,speed)
        assert(weight>0, 'must not start with zero weight')
        self.plays=self.plays+1; self.IsPlaying=true; self.WeightCurrent=weight; self.Speed=speed
    end
    function track:AdjustSpeed(speed) assert(self.IsPlaying); self.Speed=speed end
    function track:AdjustWeight(weight) self.WeightCurrent=weight end
    function track:Stop() self.IsPlaying=false end
    function track:Destroy() self.destroyed=true end
    local animator = {LoadAnimation=function(_,animation) assert(animation.AnimationId=='rbxassetid://133414339558126'); return track end}
    local controller = {FindFirstChildOfClass=function() return animator end}
    local entry = {visual={FindFirstChildWhichIsA=function() return controller end},
        model={GetAttribute=function(_,name) assert(name=='NpcAttackClipId'); return 'attack' end},
        targetBones={leg={}},weight=.25}
    local native = assert(Native.new(entry,'npc','guard_02','132123582014306',1,.4))
    assert(track.plays==0 and native.state=='loading' and native:FailureReason()==nil)
    return native,track,entry
end
local native,track,entry=fixture()
local aligned=0
local function align(e) assert(e.weight==track.WeightCurrent); aligned=aligned+1 end
native:Step(entry,.016,align); assert(track.plays==0 and aligned==0)
native:SetPlaybackSpeed(1.4); assert(track.Speed==nil)
now=2; track.Length=1.05; entry.weight=0
native:Step(entry,.016,align); assert(track.plays==0)
entry.weight=.25
native:Step(entry,.016,align)
assert(track.plays==1 and track.Speed==1.4 and native.state=='evaluating')
assert(math.abs(track.TimePosition-.42)<1e-8 and aligned==0)
entry.weight=.5
native:Step(entry,.016,align); assert(native.state=='ready' and aligned==1 and track.WeightCurrent==.5)
assert(native:GetBoneRelativeToPivot('leg')==rotation)
native:SetPlaybackSpeed(.65); assert(track.Speed==.65)
track.IsPlaying=false; assert(native:FailureReason()=='track stopped during ready')
assert(native:DescribeFailure(native:FailureReason()):find('133414339558126',1,true))
native:Destroy(); assert(track.destroyed)
local bad,badTrack,badEntry=fixture(.9)
bad:Step(badEntry,.016,function() error('cannot align') end)
assert(bad:FailureReason()=='duration mismatch' and badTrack.plays==0)
assert(bad:DescribeFailure(bad:FailureReason()):find('expected=1.050000',1,true))
local timeout,t,te=fixture(); now=13
assert(timeout:FailureReason()=='asset load timeout' and t.plays==0)
local stopped,st,ste=fixture(1.05); stopped:Step(ste,.016,align)
st.IsPlaying=false; assert(stopped:FailureReason()=='track stopped during evaluating')
local fails,ft,fe=fixture(1.05); ft.Play=function() error('engine rejection') end
fails:Step(fe,.016,align); assert(fails:FailureReason():find('start failed',1,true))
print('M692 lifecycle oracle PASS')
