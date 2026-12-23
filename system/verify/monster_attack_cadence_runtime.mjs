import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 CharacterAttackCadence:'shared/combat',MonsterAttackCadence:'shared/combat',AttackTimelineData:'shared/combat',AttackTimelineConfig:'shared/combat',
 MonsterAttackExecutor:'server/monster',
};
const pre=`
local function obj(name)
 local children={}
 local o={Name=name}
 function o:WaitForChild(n) if not children[n] then children[n]=obj(n);children[n].Parent=o end return children[n] end
 return o
end
local storage=obj("ReplicatedStorage")
local server=obj("server")
local script={Parent=server:WaitForChild("monster")}
local game={GetService=function(_,n) return storage end}
local now,timers=0,{}
local os={clock=function()return now end}
local task={delay=function(t,f)table.insert(timers,{at=now+t,f=f})end}
local function advance(t)
 while true do
  table.sort(timers,function(a,b)return a.at<b.at end)
  if not timers[1] or timers[1].at>t then break end
  local cb=table.remove(timers,1);now=cb.at;cb.f()
 end
 now=t
end
local calls={}
local validTarget=true
local inRange=true
local cache={
 MonsterDebuffAttack={Select=function()return nil end,Cancel=function()end,Begin=function()end,Hit=function()end},
 MonsterNavigationTrace={},
 MonsterNavigationDispatch={Enabled=function()return true end},
 MonsterTargetPolicy={IsValid=function(t)return validTarget end,AllowsTarget=function()return true end,
  CanBeginTargetedCast=function()return inRange end,MeleeObstacleClear=function()return true end,IsAggressive=function()return true end,
  RootOf=function()return {Position={Y=0}} end, HorizontalDistance=function()return 0 end,AttackRadius=function()return 10 end},
 MonsterCombatState={SetState=function()end},
 MonsterCombatPresentation={WeightedRow=function(rows)return rows[1] end,PlayAttack=function()end,
  StopAttack=function()end,PublishAttackPursuitPlaybackSpeed=function()end,PlayCombatIdle=function()end,PlayRun=function()end,
  AttackLength=function()return 4 end},
 MonsterRangedRetreat={IsRanged=function(m)return m:GetAttribute("MonsterCombatType")=="ranged" end},
 ActorAttackExecutor={PursuitSpeedMultiplier=1.65,NewPursuit=function()end,ClearPursuit=function()end,
  Begin=function(agent,target,row,percent,timing,movement,policy,remaining,ranged)
   table.insert(calls,{at=now,percent=percent,timing=timing,remaining=remaining,ranged=ranged})
   agent.attacking=true;agent.nextAttackAt=now+remaining
   task.delay(timing.duration,function()agent.attacking=false end)
  end},
}
local mods={}
local function require(ref)
 if not cache[ref.Name] then cache[ref.Name]=assert(mods[ref.Name],ref.Name)() end
 return cache[ref.Name]
end
`;
const post=`
local cadence=require({Name="MonsterAttackCadence"})
local function near(a,b)assert(math.abs(a-b)<0.00001,tostring(a).." != "..tostring(b))end
near(cadence.Resolve(100,1,300,false).cycle,3)
near(cadence.Resolve(180,1,300,false).cycle,300/180)
near(cadence.Resolve(400,1,5000,false).delay,0.375)
near(cadence.Resolve(200,2,300,true).cycle,0.75)
near(cadence.Resolve(400,1,300,true).retreat,0.1125)
assert(cadence.Resolve(0/0,1,0,false).attackSpeed==100)
local timeline=require({Name="AttackTimelineConfig"})
local key="human_female__weapon__1hs__attack__01"
local a=assert(timeline.ResolveForDuration(key,0.3))
assert(a.animationSpeedPercent>400);near(a.events.HitEnd.time,a.playbackDuration*0.5)
local executor=require({Name="MonsterAttackExecutor"})
local attrs={LifeState="Alive",AttackSpeed=400,AttackDelayMs=300,MonsterCombatType="melee"}
local model={Parent=true}
function model:GetAttribute(n)return attrs[n]end
function model:SetAttribute(n,v)attrs[n]=v end
local target={}
local agent={model=model,active=true,attacking=false,nextAttackAt=0,target=target,poseBinding={IsReady=function()return true end},attackRows={{clipId=key}}}
local prepSteps=0
agent.attackPursuit={Step=function(_,r,reach,speed)prepSteps+=1;assert(reach==10 and speed==13);return true,8 end, Stop=function()end}
local movement={RunSpeedStuds=function()return 13 end}
executor.Begin(agent,target,movement,{})
assert(#calls==0 and attrs.MonsterAttackPhase=="Prepare" and prepSteps==1)
-- Range can fluctuate throughout preparation without resetting the ticket.
local originalTicket=agent.pendingNormalAttack
inRange=false;assert(executor.StepPreparation(agent,target,movement) and agent.pendingNormalAttack==originalTicket and prepSteps==2)
inRange=true
executor.Begin(agent,target,movement,{})
advance(0.299);assert(#calls==0)
advance(0.3);assert(#calls==1 and calls[1].percent>350)
near(calls[1].at,0.3);near(calls[1].timing.duration,0.45);near(calls[1].remaining,0.45)
advance(0.75);assert(not agent.attacking)
executor.Begin(agent,target,movement,{})
inRange=false;advance(1.05);assert(#calls==1 and agent.pendingNormalAttack==nil)
inRange=true;executor.Begin(agent,target,movement,{})
local old=agent.pendingNormalAttack;executor.CancelPending(agent);executor.Begin(agent,target,movement,{})
assert(agent.pendingNormalAttack~=old)
advance(1.351);assert(#calls==2)
advance(1.801);attrs.MonsterCombatType="ranged";executor.Begin(agent,target,movement,{})
advance(2.102);assert(#calls==3 and calls[3].ranged)
near(calls[3].timing.duration,0.3375);near(calls[3].remaining,0.45)
advance(2.552);executor.Begin(agent,target,movement,{});attrs.SkillStunned=true
advance(2.853);assert(#calls==3 and agent.pendingNormalAttack==nil)
attrs.SkillStunned=nil
-- Short stun which has ended before the callback still invalidates its ticket.
executor.Begin(agent,target,movement,{})
attrs.SkillStunEpoch=1
advance(3.154);assert(#calls==3 and agent.pendingNormalAttack==nil)
-- Native NPC-rendered monster fallback uses the actual track length without the
-- old 400% cap, and missing non-native timelines remain fail-closed.
attrs.Game1MnpcVisualKind="NPC";agent.attackRows={{clipId="native"}}
executor.Begin(agent,target,movement,{});advance(3.455)
assert(#calls==4 and calls[4].percent>400)
near(calls[4].timing.events.Hit.time,calls[4].timing.playbackDuration/2)
advance(3.905);attrs.Game1MnpcVisualKind="Monster"
executor.Begin(agent,target,movement,{})
assert(agent.pendingNormalAttack==nil and #calls==4)
print("PASS production monster cadence, delay identity, cancellation, timeline scaling, ranged and native fallback")

`;
let program=pre;
for(const [name,path] of Object.entries(paths)){
 const body=readFileSync(`src/${path}/${name}.luau`,'utf8');
 program+=`\nmods["${name}"]=function()\n${body}\nend\n`;
}
program+=post;
const state=await LuauState.createAsync({print:(...args)=>console.log(...args)});
const run=state.loadstring(program,'monster-cadence',true);
await run();state.destroy();
