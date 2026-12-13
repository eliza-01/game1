-- Execute the actual Wander, return coordinator, speed and presentation functions.
-- Coroutine scheduler, Humanoid/track/model signals are deterministic doubles.
local function read(path)
    local f=assert(io.open(path)); local s=f:read('*a'); f:close(); return s
end
local function untype(s)
    for _,kind in ipairs({'Vector3','CFrame','Model','Random','AnimationTrack','string','number','boolean','any'}) do
        s=s:gsub(': '..kind..'%??','')
    end
    return s
end
local function compile(s,name) return assert(load(s,name))() end
table.freeze=function(t)return t end
math.clamp=function(x,a,b)return math.max(a,math.min(b,x))end
local V={}; V.__index=V
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
Vector3={new=vec,zero=vec(0,0,0)}
typeof=function(v)return getmetatable(v)==V and 'Vector3' or type(v)end
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
require=function(module)return module end
local base='src/server/monster/'
local HomeLeash=compile(untype(read('src/server/actor/ActorHomeLeash.luau')),'HomeLeash')
local movement=untype(read('src/shared/character/CharacterMovementConfig.luau'))
movement=movement:gsub('if tostring%(locomotionMode%) == "Walk" then CharacterMovementConfig.WalkSpeedMultiplier else 1','(tostring(locomotionMode)=="Walk" and CharacterMovementConfig.WalkSpeedMultiplier or 1)')
local Movement=compile(movement,'Movement')
local geometry={HorizontalDistance=function(a,b)return math.sqrt((a.X-b.X)^2+(a.Z-b.Z)^2)end}
function geometry:ChooseWanderTarget(record,current)return record.destination, 30, false end
local actor=folder{ActorHomeLeash=HomeLeash}
local parent=folder{actor=actor}
local services={ReplicatedStorage=folder{Game1Shared=folder{character=folder{CharacterMovementConfig=Movement}}},CollectionService={},Workspace={}}
game={GetService=function(_,k)return assert(services[k],k)end}
script={Parent={Parent=parent}}
local policy=compile(untype(read(base..'MonsterDeathChasePolicy.luau')),'DeathChase')
script={Parent=folder{Parent=parent,MonsterSpawnGeometry=geometry,MonsterDeathChasePolicy=policy}}
local src=untype(read(base..'MonsterWanderController.luau'))
-- Translate only the two Luau continue statements, preserving scope and all logic.
local loop='while state.instances[model] == entry and model.Parent and not entry.dying do'
local function plainReplace(s,old,new)
    local first,last=s:find(old,1,true); assert(first,old)
    return s:sub(1,first-1)..new..s:sub(last+1)
end
src=plainReplace(src,loop,loop..'\n                do')
src=plainReplace(src,'            end\n        end)\n    end','                end\n                ::continue::\n            end\n        end)\n    end')
local n;src,n=src:gsub('continue\n','goto continue\n');assert(n==2,n)
local Wander=compile(src,'Wander')
local now=0;os.clock=function()return now end
local worker
task={}
function task.wait(dt)coroutine.yield(dt)end
local function advance()
    assert(worker and coroutine.status(worker)=='suspended')
    local ok,delay=coroutine.resume(worker);assert(ok,delay)
    if delay then now=now+delay end
end
function task.spawn(fn)worker=coroutine.create(fn);advance();return worker end
function task.cancel(thread)assert(thread==worker);worker=nil end
local random={NextNumber=function(_,a,b)return a end}
local presentation={
    stopTrack=function(t)if t then t.playing=false end end,
    stopIdleState=function()end,
    playBaseIdle=function(model)model:SetAttribute('MonsterAnimationState','idle')end,
    playCombatIdleState=function(model)model:SetAttribute('MonsterAnimationState','combat_idle')end,
    playTrackAtConfiguredSpeed=function(_,track,mode)track.playing=true;track.mode=mode end,
}
local function fixture(deathChase, x)
    local attrs={MonsterDeathChase=deathChase,MonsterSpawnCenter=vec(0,0,0),MonsterHomeRadiusStuds=10,RunSpeed=60,MonsterLocomotionMode='Walk'}
    local model={Parent=true,GetAttribute=function(_,k)return attrs[k]end,SetAttribute=function(_,k,v)attrs[k]=v end}
    local root={Parent=true,Position=vec(x,50,0)} -- vertical distance intentionally irrelevant
    local humanoid={Parent=true,MoveToFinished={}}
    function humanoid:MoveTo(p)self.goal=p;self.commands=(self.commands or 0)+1 end
    function humanoid:Move()self.moves=(self.moves or 0)+1 end
    function humanoid.MoveToFinished:Connect(cb)
        local connection={connected=true,callback=cb}
        function connection:Disconnect()self.connected=false end
        self.connection=connection;return connection
    end
    local entry={navigationRoot=root,humanoid=humanoid,walkTrack={},runTrack={}}
    local state={record={spawnRadius=30,destination=vec(30,50,0)},instances={[model]=entry}}
    local controller=Wander.new(random,geometry,presentation)
    controller:Start(state,model,entry);advance();advance() -- initial delay, then wander pause, then first route
    assert(entry.wandering and entry.wanderMoveConnection.connected)
    return attrs,model,root,humanoid,entry,state,controller
end
local a,m,r,h,e,s,c=fixture(false,0)
local function mode(want,speed)
    assert(a.MonsterAnimationState==want, tostring(a.MonsterAnimationState)..' != '..want)
    assert(h.WalkSpeed==speed,tostring(h.WalkSpeed)..' != '..speed)
    assert(e.walkTrack.playing==(want=='walk') or (not e.walkTrack.playing and want~='walk'))
    assert(e.runTrack.playing==(want=='run') or (not e.runTrack.playing and want~='run'))
    assert(h.goal==s.record.destination)
end
mode('walk',3)
r.Position=vec(10,100,0);advance();mode('walk',3) -- exact horizontal boundary
r.Position=vec(10.01,100,0);advance();mode('walk',3)
local commands=h.commands;advance();assert(h.commands==commands) -- no new MoveTo every tick
-- Walk remains independent of Home Leash and live stats.
a.RunSpeed=80;c:Refresh(m,e);mode('walk',4)
r.Position=vec(9,100,0);advance();mode('walk',4)
-- Deferred attribute edge: AI has issued its own Return before Wander wakes.
local stale=e.wanderMoveConnection
local home=vec(0,50,0);a.MonsterCombatActive=true;a.MonsterAnimationState='walk';h.WalkSpeed=4;h:MoveTo(home)
commands=h.commands;advance();assert(h.goal==home and h.commands==commands and h.WalkSpeed==4 and a.MonsterAnimationState=='walk')
-- Spawner's handoff callback may also arrive AFTER the combat MoveTo.
c:Stop(e,true);assert(h.goal==home and h.commands==commands and h.WalkSpeed==4 and not stale.connected and not e.wandering)
-- No late refresh/restart until combat releases ownership.
advance();assert(h.goal==home and h.commands==commands)
a.MonsterCombatActive=false;c:Stop(e);assert(h.WalkSpeed==0 and h.goal==r.Position)
c:Dispose(e)
-- A fresh outside route (e.g. authored spawn radius > leash) stays in Walk.
a,m,r,h,e,s,c=fixture(false,15);mode('walk',3)
-- Cancel during a suspended route: old worker cannot stop a new AI route.
a.MonsterCombatActive=true;c:Stop(e,true);h.WalkSpeed=6;h:MoveTo(home);commands=h.commands;advance()
assert(h.WalkSpeed==6 and h.goal==home and h.commands==commands);c:Dispose(e)
-- Death Chase does not gain a Home Leash or change its peaceful mode.
a,m,r,h,e,s,c=fixture(true,15);mode('walk',3)
a.MonsterLocomotionMode='Run';c:Refresh(m,e);mode('run',6)
c:Dispose(e)
-- Normal wander completion still stops the movement and restores idle.
a,m,r,h,e,s,c=fixture(false,0);r.Position=s.record.destination;advance()
assert(not e.wandering and h.WalkSpeed==0 and a.MonsterAnimationState=='idle' and a.MonsterWanderRouteLength==0)
c:Dispose(e)
print('M817 Wander: unrestricted Walk, configured Run, handoff both signal orders and cleanup PASS')

-- Execute production speed functions and presentation/return coordinator with
-- engine doubles, not a second implementation of the transition.
local function slice(source, first, last)
    local a=assert(source:find(first,1,true),first)
    local b=assert(source:find(last,a+1,true),last)
    return source:sub(a,b-1)
end
local navSource=read(base..'MonsterChaseNavigation.luau')
local speedSource=slice(navSource,'local function finite(','local function clearPath(')..slice(navSource,'local function locomotionSpeedStuds(','local function issueDirectMove(')
local speedEnv=setmetatable({CharacterMovementConfig=Movement},{__index=_G})
local speeds=assert(load(untype(speedSource)..'\nreturn {Walk=walkSpeedStuds,Run=runSpeedStuds}', 'speed','t',speedEnv))()
local presentationSource=read(base..'MonsterCombatPresentation.luau')
local pose=slice(presentationSource,'local function stopTrack(','local function attackPursuitPlaybackSpeed(')..slice(presentationSource,'function MonsterCombatPresentation.PlayAttack(','return table.freeze(MonsterCombatPresentation)')
pose=untype(pose):gsub(': Animator',''):gsub(': {any}%??','')
local created={}
local function track(id)
    local t={Animation={AnimationId=id},IsPlaying=false}
    function t:Play(_,_,speed)self.IsPlaying=true;self.Speed=speed end
    function t:AdjustSpeed(speed)self.Speed=speed end
    function t:Stop()self.IsPlaying=false end
    function t:Destroy()self.destroyed=(self.destroyed or 0)+1 end
    created[#created+1]=t;return t
end
local Presentation={LoadTrack=function(_,row)return track(row.animationId)end}
local poseEnv=setmetatable({MonsterCombatPresentation=Presentation,CharacterMovementConfig=Movement,AnimationSpeedScaling={ResolveScaleForAnimation=function(_,channel,id)assert(channel and id);return 1 end}},{__index=_G})
assert(load(pose,'presentation','t',poseEnv))()
local attrs={RunSpeed=60,SkillRunSpeedBonus=20}
local model={GetAttribute=function(_,k)return attrs[k]end,SetAttribute=function(_,k,v)attrs[k]=v end}
local agent={model=model,active=true,home=vec(0,0,0),root={Position=vec(1000,0,0)},attackSerial=0}
local runRow={animationId='run'};local walkRow={animationId='walk'};local idleRow={animationId='idle'}
local binding=Presentation.PrepareBinding({},runRow,idleRow,nil,walkRow)
Presentation.ApplyBinding(agent,binding)
assert(speeds.Run(agent)==8 and speeds.Walk(agent)==4)
Presentation.PlayRun(agent);assert(agent.runTrack.IsPlaying and attrs.MonsterAnimationState=='run')
local function noop()end
local function clearTarget(a)a.target=nil end
local stopped, recalled, targetSpeed, goal=0,0,nil,nil
local recall={Active=function(a)return a.homeRecall~=nil end,Begin=function(a)a.homeRecall=true;recalled=recalled+1 end,Step=function()return false end}
local nav={Enabled=function()return false end,PresentationMultiplier=function()return 1 end}
local aiEnv=setmetatable({Presentation=Presentation,Navigation=nav,HomeRecall=recall,Trace={Event=noop},Special={Cancel=noop},Retreat={Clear=noop},Facing={Stop=noop},CombatState={ClearTarget=clearTarget,FinishExit=function(a)a.state='Idle'end},AttackExecutor={ClearPursuit=noop},stopNavigation=function()stopped=stopped+1 end,walkSpeedStuds=speeds.Walk,horizontalDistance=geometry.HorizontalDistance,setState=function(a,state)a.state=state end,navigateTo=function(_,p,s)goal=p;targetSpeed=s end},{__index=_G})
local aiSource=read(base..'MonsterAIService.luau')
local ai=slice(aiSource,'local function presentNavigation(','local AttackMovement')..slice(aiSource,'local function leaveCombat(','local function updateTarget(')
ai=untype(ai):gsub('agent.attackSerial %+= 1','agent.attackSerial = agent.attackSerial + 1')
local transition=assert(load(ai..'\nreturn {beginReturn=beginReturn,updateReturn=updateReturn,presentNavigation=presentNavigation}', 'return','t',aiEnv))()
transition.beginReturn(agent,'TargetOutsideHomeLeash')
assert(agent.returning and agent.state=='Return' and agent.walkTrack.IsPlaying and not agent.runTrack.IsPlaying)
for _,x in ipairs({1000,11,10,9,3}) do
    agent.root.Position=vec(x,0,0);transition.updateReturn(agent)
    assert(goal==agent.home and targetSpeed==4 and attrs.MonsterAnimationState=='walk' and agent.walkTrack.IsPlaying)
end
-- Recovery wait and late binding share presentation; re-aggro and attack stop Walk.
agent.recoveryNavigation={mode='Retry'};transition.presentNavigation(agent);assert(attrs.MonsterAnimationState=='combat_idle' and not agent.walkTrack.IsPlaying)
agent.recoveryNavigation=nil;transition.presentNavigation(agent);assert(agent.walkTrack.IsPlaying)
agent.returning=false;Presentation.PlayNavigation(agent,1);assert(agent.runTrack.IsPlaying and not agent.walkTrack.IsPlaying)
agent.returning=true;Presentation.PlayNavigation(agent,1);Presentation.PlayAttack(agent,{clipId='a',animationId='attack'},100);assert(not agent.walkTrack.IsPlaying and attrs.MonsterAnimationState=='attack')
agent.attacking=false;transition.presentNavigation(agent);agent.root.Position=agent.home;transition.updateReturn(agent)
assert(agent.state=='Idle' and not agent.returning and not agent.walkTrack.IsPlaying)
-- Unreachable return retains the existing recall, not a leash-based Run.
agent.root.Position=vec(100,0,0);transition.beginReturn(agent,'StuckTimeout');assert(recalled==1 and not agent.walkTrack.IsPlaying)
transition.presentNavigation(agent);assert(not agent.walkTrack.IsPlaying and not agent.runTrack.IsPlaying)
Presentation.ReleaseBinding(agent);assert(binding.walkTrack.destroyed==1 and binding.runTrack.destroyed==1 and agent.walkTrack==nil)
-- No Walk asset: use a single existing Run track at half cadence; shared asset: no second track.
local fallback=Presentation.PrepareBinding({},runRow,nil,nil,nil);Presentation.ApplyBinding(agent,fallback);Presentation.PlayWalk(agent);assert(agent.runTrack.Speed==0.5 and agent.walkTrack==nil);Presentation.ReleaseBinding(agent)
local shared=Presentation.PrepareBinding({},walkRow,nil,nil,walkRow);Presentation.ApplyBinding(agent,shared);Presentation.PlayWalk(agent);assert(agent.runTrack.Speed==1 and agent.walkTrack==nil);Presentation.ReleaseBinding(agent)
print('M817 Return: real speed conversion, return coordinator and track lifecycle PASS')
