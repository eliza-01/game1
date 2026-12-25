-- Production life playback and terminal policy with deterministic Roblox substitutes.
local now=0
local os={clock=function() return now end}
Enum={AnimationPriority={Action4=4}}
local DeathAnimationPolicy=(function()
--<POLICY>
end)()
local events={}
local function record(s) events[#events+1]=s end
local function track(name,length)
    local t={Name=name,Length=length,Speed=1,TimePosition=0,IsPlaying=false,Looped=false,
        Animation={AnimationId=name},Priority=1}
    function t:Play(fade,weight,speed) self.IsPlaying=true;self.Speed=speed;self.TimePosition=0;record('play:'..name..':'..fade) end
    function t:Stop(fade) self.IsPlaying=false;record('stop:'..name..':'..fade) end
    function t:AdjustWeight(weight,fade) self.Weight=weight end
    function t:AdjustSpeed(speed) self.Speed=speed end
    return t
end
local revive=track('revive',0)
local death=track('death',2)
local idle=track('idle',0)
local tracks={revive=revive,death=death,idle=idle}
local function model(state)
    local attrs={LifeState=state}
    return {Parent=true,attrs=attrs,GetAttribute=function(self,k)return attrs[k] end,SetAttribute=function(self,k,v)attrs[k]=v end}
end
local descriptor={}
for name in pairs(tracks) do descriptor[name]={animationId=name,clipId=name,looped=name=='idle'} end
local sent={}
local remotes={}
for _,name in ipairs({'DeathTerminalReached','ReviveAnimationFinished'}) do
    remotes[name]={IsA=function()return true end,FireServer=function(_,m,ok) sent[#sent+1]={name,m,ok} end}
end
function remotes:FindFirstChild(n)return self[n] end
local function node(name)
    return {Name=name,WaitForChild=function(_,key)return node(key)end}
end
local storage=node("ReplicatedStorage")
function storage:FindFirstChild(name) if name=="Game1Remotes" then return remotes end end
local game={GetService=function()return storage end}
local script={Parent=node("animation")}
local resolver={Resolve=function(_,_,_,slot)return descriptor[slot] end}
local function require(ref)
    if ref.Name=="DeathAnimationPolicy" then return DeathAnimationPolicy end
    assert(ref.Name=="AnimationResolver")
    return resolver
end
local LifeAnimation=(function()
--<LIFECYCLE>
end)()

-- Controller-side handoff doubles. The native integration is covered separately.
local env={}
local cache={Get=function(_,d)return tracks[d.clipId]end,IsLoaded=function(_,t)return t and t.Length>.01 end}
local lifecycle
local function release(fade)
    local action=env.currentAction
    lifecycle.ForgetTrack(action)
    if action and action.IsPlaying then action:Stop(fade) end
end
local function refresh()
    if not env.cache or lifecycle.IsTransitioning() or not cache:IsLoaded(idle) or idle.IsPlaying then return end
    idle:Play(0,1,1)
    lifecycle.ReleaseHold()
    env.currentAction=nil
end
lifecycle=LifeAnimation.new({
    StopSocial=function()end,
    GetCurrent=function()return env.currentAction,false end,
    PlaybackScale=function()return 1 end,
    PublishPlaybackPercent=function()end,
    StopCurrent=release,
    Adopt=function(track)
        if idle.IsPlaying then idle:Stop(0) end
        env.currentAction=track
    end,
    InterruptAttack=function()end,
    RefreshLoop=refresh,
})
local function reset(state)
    lifecycle.Clear()
    env.character=model(state);env.cache=nil;env.available=false;env.currentAction=nil
    now=0;events={};sent={}
    revive.Length=0;revive.IsPlaying=false;idle.Length=0;idle.IsPlaying=false;death.IsPlaying=false
    lifecycle.Bind(env.character)
    lifecycle.HandleState()
end
local function step(t,delta)
    now=t
    lifecycle.RevealEvaluatedPose()
    if env.available then env.cache=cache end
    lifecycle.Step(delta or .016,env.cache)
    refresh()
    lifecycle.AfterLoopProbe(idle.IsPlaying)
end
reset('Reviving')
step(0);assert(not env.cache and not revive.IsPlaying and #sent==0)
env.available=true;step(.25);assert(env.cache and not revive.IsPlaying and #sent==0)
revive.Length=2;step(.5);assert(revive.IsPlaying and revive.Priority==4 and not env.character.attrs.RevivePoseReady)
step(.52);assert(env.character.attrs.RevivePoseReady==true)
revive.TimePosition=1.975;step(2.48,.02);assert(revive.IsPlaying and revive.Speed==0 and revive.Looped and #sent==1 and sent[1][2]==env.character and sent[1][3]==true)
step(5);assert(revive.IsPlaying and #sent==1) -- delayed server acknowledgement
-- Alive arrives while locomotion still cold: hold remains at full weight.
env.character.attrs.LifeState='Alive';lifecycle.HandleState();assert(revive.IsPlaying and not idle.IsPlaying)
idle.Length=1;step(5.3);assert(idle.IsPlaying and not revive.IsPlaying)
assert(events[#events-1]=='play:idle:0' and events[#events]=='stop:revive:0.1')
-- Missing revive: explicit degraded notification; no invented completion/pose.
reset('Reviving');step(0);step(8.1);assert(#sent==1 and sent[1][3]==false and not env.character.attrs.RevivePoseReady)
env.character.attrs.LifeState='Alive';lifecycle.HandleState();env.available=true;idle.Length=1;step(8.4);step(8.5);assert(idle.IsPlaying and env.character.attrs.RevivePoseReady)
-- Existing locomotion remains until Death is ready. Missing Death never forges terminal ACK.
reset('Alive');env.available=true;idle.Length=1;step(.3);assert(idle.IsPlaying)
death.Length=0;env.character.attrs.LifeState='Dying';lifecycle.HandleState();step(1);step(9.2);assert(idle.IsPlaying and #sent==0)
death.Length=2;step(9.5);assert(death.IsPlaying and not idle.IsPlaying)
death.TimePosition=1.99;step(11.5);assert(death.IsPlaying and death.Speed==0 and #sent==1 and sent[1][1]=='DeathTerminalReached')
step(12);assert(#sent==1)
print('M654 Luau transitions: delayed Animator/Length/Alive, failure, death retry, full-weight handoff OK')
