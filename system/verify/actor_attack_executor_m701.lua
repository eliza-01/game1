-- Execute the actual shared server attack core; simulation of callbacks, not Studio.
table.freeze=function(t) return t end
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
local now=0
os.clock=function() return now end
local timers,workers={},{}
task={delay=function(t,fn) timers[#timers+1]={at=now+t,fn=fn} end,
spawn=function(fn) local co=coroutine.create(fn);workers[#workers+1]=co;assert(coroutine.resume(co)) end}
local function pump(to)
    now=to
    local due={};for i=#timers,1,-1 do if timers[i].at<=now then due[#due+1]=table.remove(timers,i) end end
    table.sort(due,function(a,b) return a.at<b.at end)
    for _,t in ipairs(due) do t.fn() end
end
local function heartbeat()
    for _,co in ipairs(workers) do if coroutine.status(co)~='dead' then assert(coroutine.resume(co)) end end
end
local count={damage=0,miss=0,hitfx=0,face=0,unface=0,plays=0,stops=0,finished=0}
local connect=true;local killed=false;local obstacle=true;local allowed=true
local function model(attrs)
    return {GetAttribute=function(_,n) return attrs[n] end,SetAttribute=function(_,n,v) attrs[n]=v end,attrs=attrs}
end
local mods={DamageService={Apply=function() count.damage=count.damage+1;return 10,killed end},
CombatFeedbackService={PublishMissOverPlayer=function() count.miss=count.miss+1 end},
HitEffectService={Publish=function() count.hitfx=count.hitfx+1 end},
ActorFacingTracker={Track=function(_,_,_,_,_,rigid) assert(rigid);count.face=count.face+1 end,Stop=function() count.unface=count.unface+1 end},
ActorAttackPursuit={new=function() return {steps=0,stops=0,Step=function(self,_,radius,speed) assert(radius==4 and speed==16.5);self.steps=self.steps+1;return true,5 end,Stop=function(self) self.stops=self.stops+1 end} end}}
local folder={WaitForChild=function(self,name) return mods[name] or self end};folder.Parent=folder
script={Parent=folder}
local realRequire=require;require=function(m) if type(m)=='table' then return m else return realRequire(m) end end
game={GetService=function() return {Heartbeat={Wait=function() coroutine.yield() end}} end}
local executor=dofile('src/server/actor/ActorAttackExecutor.luau')
local target=model({LifeState='Alive'})
local targetPolicy={RootOf=function() return {Position=0} end,IsValid=function(t) return t.attrs.LifeState=='Alive' end,
AllowsTarget=function() return allowed end,AttackRadius=function() return 4 end,MeleeObstacleClear=function() return obstacle end,
AttackStillConnects=function() return connect end}
local movement={RunSpeedStuds=function() return 10 end,StopNavigation=function(a) a.navigationStopped=true end}
local function policy(prefix)
    return {prefix=prefix,lastDamageAttribute=prefix..'Damage',target=targetPolicy,
        SetState=function(a,state) a.state=state end,PlayAttack=function(a) assert(a.navigationStopped);count.plays=count.plays+1 end,
        StopAttack=function() count.stops=count.stops+1 end,PublishPursuitSpeed=function(_,scale) assert(scale==.5) end,
        OnFinish=function() count.finished=count.finished+1 end}
end
local function agent()
    return {active=true,attacking=false,attackSerial=0,nextAttackAt=0,target=target,model=model({LifeState='Alive',Damage=10}),
        poseBinding={IsReady=function() return true end},attackPursuit=executor.NewPursuit({},{}),root={},humanoid={}}
end
local timing={duration=1,events={Hit={time=.5}}}
local a=agent();local npc=policy('Npc')
assert(executor.Begin(a,target,{},100,timing,movement,npc,1,false));assert(a.state=='Attack' and a.model.attrs.NpcAttackPursuitActive)
assert(not executor.Begin(a,target,{},100,timing,movement,npc,1,false))
pump(.49);assert(count.damage==0);pump(.5);assert(count.damage==1 and a.model.attrs.NpcAttackPhase=='Hit')
pump(1);assert(not a.attacking and count.finished==1 and not a.model.attrs.NpcAttackPursuitActive)
-- Old worker must not clear the next attack: it is still suspended at heartbeat.
assert(executor.Begin(a,target,{},100,timing,movement,npc,1,false));local stops=a.attackPursuit.stops
heartbeat();assert(a.attackPursuit.stops==stops and a.model.attrs.NpcAttackPursuitActive)
connect=false;pump(1.5);assert(count.damage==1 and count.miss==1 and a.model.attrs.NpcAttackPhase=='Miss')
pump(2);assert(count.finished==2)
-- Death/cancellation invalidates Hit and completion callbacks.
connect=true;assert(executor.Begin(a,target,{},100,timing,movement,npc,1,false));a.attackSerial=a.attackSerial+1;a.attacking=false;a.model.attrs.LifeState='Dying';executor.ClearPursuit(a,npc)
pump(3);assert(count.damage==1 and count.finished==2)
-- Monster shares exactly the same callback path, including obstacle gate.
local b=agent();local monster=policy('Monster');obstacle=false
assert(executor.Begin(b,target,{},100,timing,movement,monster,1,false));assert(b.attackPursuit.steps==0)
obstacle=true;now=3.25;heartbeat();assert(b.attackPursuit.steps==1 and b.model.attrs.MonsterAttackPursuitActive)
pump(3.5);assert(count.damage==2);pump(4);assert(count.finished==3)
-- Ranged policy reserves existing cycle and never starts melee pursuit.
assert(executor.Begin(b,target,{},100,timing,movement,monster,1.3,true));assert(b.nextAttackAt==5.3 and b.retreatPending);assert(not b.model.attrs.MonsterAttackPursuitActive)
print('M701 shared executor: single Hit, serial, target lock, obstacle, pursuit, ranged cadence PASS')
