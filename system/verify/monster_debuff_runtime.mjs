import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 CharacterAttackCadence:'shared/combat',MonsterAttackCadence:'shared/combat',AttackTimelineData:'shared/combat',AttackTimelineConfig:'shared/combat',
 SkillEffects:'server/combat',DamageService:'server/combat',GameplayTestIsolation:'server/dev',GameplayTestTargetPolicy:'shared/dev',MonsterDebuffAttack:'server/monster',MonsterAttackExecutor:'server/monster',ActorAttackExecutor:'server/actor',
 MonsterDebuffCastView:'client/combat',
};
const pre=String.raw`
local function obj(name)
 local children={}
 local o={Name=name}
 function o:WaitForChild(n) if not children[n] then children[n]=obj(n);children[n].Parent=o end return children[n] end
 return o
end
local storage=obj("ReplicatedStorage")
local server=obj("server")
local script={Parent=server:WaitForChild("monster")}
local now,timers=0,{}
local os={clock=function()return now end}
local task={delay=function(t,f)table.insert(timers,{at=now+t,f=f})end,spawn=function()end}
local function advance(t)
 while true do
  table.sort(timers,function(a,b)return a.at<b.at end)
  if not timers[1] or timers[1].at>t+1e-8 then break end
  local cb=table.remove(timers,1);now=cb.at;cb.f()
 end
 now=t
end
local workspace={GetServerTimeNow=function()return now end}
local players={GetPlayerFromCharacter=function(_,m)return m.player end}
local game={GetService=function(_,n)if n=="Workspace" then return workspace elseif n=="Players" then return players else return storage end end}
local Random={new=function()return {NextNumber=function()return 99 end}end}
local Color3={fromRGB=function(...)return {...}end}
local Vector2={new=function(x,y)return {X=x,Y=y}end}
local UDim2={fromOffset=function(x,y)return {X={Offset=x},Y={Offset=y}}end,fromScale=function(x,y)return {X={Scale=x},Y={Scale=y}}end}
local Instance={new=function(class)
 local o={ClassName=class}
 function o:SetAttribute(n,v)self[n]=v end
 function o:Destroy()self.destroyed=true end
 return o
end}
local model=function(attrs)
 local m={Parent=true,attrs=attrs,Destroying={Connect=function()return {Disconnect=function()end}end}}
 function m:GetAttribute(n)return self.attrs[n]end
 function m:SetAttribute(n,v)assert(not self.removed,"write to destroyed source");self.attrs[n]=v end
 function m:GetAttributeChangedSignal(n)return self.Destroying end
 return m
end
local profiles={}
local skills={skill_slow={id="skill_slow",name="Slow",effect="slow",duration=10,power=40},
 skill_root={id="skill_root",name="Root",effect="root",duration=5,power=100},
 skill_poison={id="skill_poison",name="Poison",effect="poison",duration=10,damagePct=1,ticksPerSecond=2}}
local connects=true
local damage,misses=0,0
local creditedSource,lastActiveAttacker
local cache={
 Balance={Rules={critMultiplier=1.5},MonsterDebuffs=function(id)return profiles[id] or {} end,Skill=function(id)return skills[id]end},
 MonsterNavigationTrace={Event=function()end},
 MonsterNavigationDispatch={Enabled=function()return true end},
 MonsterTargetPolicy={IsValid=function(t)return t.Parent and t:GetAttribute("LifeState")=="Alive" end,AllowsTarget=function()return true end,
  CanBeginTargetedCast=function()return connects end,AttackStillConnects=function()return connects end,MeleeObstacleClear=function()return connects end,CommittedAttackConnects=function()return true end,IsAggressive=function()return true end,
  RootOf=function()return {Position={Y=0}} end, HorizontalDistance=function()return 0 end,AttackRadius=function()return 10 end},
 MonsterCombatState={SetState=function()end},
 MonsterCombatPresentation={WeightedRow=function(rows)return rows[1] end,
  PlayAttack=function(a,r,p)a.percent=p end,AdjustAttackSpeed=function(a,s)a.percent=s*100 end,
  StopAttack=function()end,PublishAttackPursuitPlaybackSpeed=function()end,PlayCombatIdle=function()end,PlayRun=function()end,AttackLength=function()return 4 end},
 MonsterRangedRetreat={IsRanged=function(m)return m:GetAttribute("MonsterCombatType")=="ranged" end},
 ActorAttackPursuit={new=function()return {Stop=function()end,Step=function()return false,0 end}end},
 ActorFacingTracker={Track=function()end,Stop=function()end},
 AttackConfig={DebugLogs=false},
 CriticalStats={Chance=function()return 0 end,Multiplier=function()return 1.5 end},
 CombatStateService={ActivatePair=function(attacker,target)
     assert(not attacker or attacker.Parent,"activated removed source")
     lastActiveAttacker=attacker
 end},
 ActorDamageSignals={Publish=function(attacker,target,attempted,applied,killed)
     creditedSource=attacker;damage+=applied
 end},
 GameplayCombatReport={Damage=function()end},
 CombatContactEvents={Actor=function()end},CombatFeedbackService={PublishMissOverPlayer=function()misses+=1 end,PublishDamage=function()end},
 HitEffectService={Publish=function()end},
 BuffDefinitions={Rows={},ByEffect={}},CharacterStatsService={ClearModifierSource=function()end},CharacterHealing={OnDamage=function()end},
 BuffIconView={Create=function(parent,row,size)assert(row.iconMask and row.id and size==30);return {Parent=parent}end},
}
local mods={}
local function require(ref)
 if not cache[ref.Name] then cache[ref.Name]=assert(mods[ref.Name],ref.Name)() end
 return cache[ref.Name]
end
`;
const post=String.raw`
local effects=require({Name="SkillEffects"})
local executor=require({Name="MonsterAttackExecutor"})
local debuffs=require({Name="MonsterDebuffAttack"})
local view=require({Name="MonsterDebuffCastView"})
local timeline=require({Name="AttackTimelineConfig"})
local cadence=require({Name="MonsterAttackCadence"})
local key="monster__wolf_01__attack__01"
local function near(a,b)assert(math.abs(a-b)<0.00001,tostring(a).." != "..tostring(b))end
local random={queue={}}
function random:NextNumber(a,b)
 local v=table.remove(self.queue,1)
 assert(v~=nil,"unexpected roll")
 return v
end
local movement={StopNavigation=function()end,RunSpeedStuds=function()return 13 end}
local function new(ranged)
 local target=model({LifeState="Alive",HP=100,MaxHP=100,Damageable=true});target.player=true
 local m=model({LifeState="Alive",MonsterBalanceId="monster_0001",AttackSpeed=100,AttackDelayMs=300,Damage=20,MonsterCombatType=if ranged then "ranged" else "melee"})
 local a={model=m,active=true,attacking=false,attackSerial=0,nextAttackAt=now,target=target,poseBinding={IsReady=function()return true end},attackRows={{clipId=key}}}
 a.attackPursuit=executor.NewPursuit()
 return a,target
end
local function start(a,rolls)
 random.queue=rolls
 executor.Begin(a,a.target,movement,random)
 advance(now+.3)
 assert(a.attacking)
end
local function row(id,use,apply,cast)
 return {skillId=id,useChancePct=use,applyChancePct=apply,castMs=cast}
end
-- No configured profiles -> exact original cadence, no RNG or indicator.
local a,t=new(false)
start(a,{})
local plain=timeline.ResolveForDuration(key,2.7)
near(a.percent,plain.animationSpeedPercent)
assert(a.model:GetAttribute("MonsterDebuffCast")==nil)
advance(now+plain.events.Hit.time);near(damage,20)
advance(a.attackEndsAt);assert(not a.attacking)
-- Cast is an exclusive attack replacement; 2s to authored Hit, then
-- exactly the ordinary post-Hit recovery speed/duration.
profiles.monster_0001={row("skill_slow",100,100,2000)}
a,t=new(false);start(a,{0});local begun=now
near(a.percent,plain.events.Hit.sourceTime/2*100)
near(a.attackEndsAt,begun+2+plain.duration-plain.events.Hit.time)
local presentation=view.Read(a.model,now);assert(presentation.id=="skill_slow");near(presentation.fraction,1)
local overhead={Adornee={},Parent={},Size=UDim2.fromOffset(80,40),StudsOffsetWorldSpace={},MaxDistance=260}
local widget=view.Update(nil,presentation,overhead)
assert(#widget.edges==4 and widget.gui.Active==false)
for _,edge in ipairs(widget.edges) do near(edge.span,32);assert(edge.frame.Visible) end
assert(widget.gui.Adornee==overhead.Adornee and widget.gui.SizeOffset.Y>0.5)
advance(begun+1);near(view.Read(a.model,now).fraction,.5);assert(not effects.IsActive(t,"slow"))
assert(view.Update(widget,view.Read(a.model,now),overhead)==widget)
near(widget.edges[1].span,32);near(widget.edges[2].span,32);near(widget.edges[3].span,0);near(widget.edges[4].span,0)
assert(not widget.edges[3].frame.Visible and not widget.edges[4].frame.Visible)
advance(begun+1.5);assert(view.Update(widget,view.Read(a.model,now),overhead)==widget)
near(widget.edges[1].span,32);near(widget.edges[2].span,0)
advance(begun+1.999);assert(not effects.IsActive(t,"slow"))
advance(begun+2);assert(effects.IsActive(t,"slow"));near(t:GetAttribute("SkillMoveMultiplier"),.6)
assert(view.Update(widget,view.Read(a.model,now),overhead)==nil and widget.gui.destroyed)
near(a.percent,plain.animationSpeedPercent);assert(a.model:GetAttribute("MonsterDebuffCast")==nil);near(damage,20)
assert(a.model:GetAttribute("MonsterAttackPhase")=="Debuff")
advance(a.attackEndsAt)
-- Active status uses ordinary hit; one use roll, no re-roll or second effect.
start(a,{0});assert(a.model:GetAttribute("MonsterDebuffCast")==nil)
advance(now+plain.events.Hit.time);near(damage,40);advance(a.attackEndsAt)
-- Chance of success is independent, checked at Hit, not at selection.
profiles.monster_0001={row("skill_root",100,25,2000)}
a,t=new(false);start(a,{0,25});begun=now
assert(#random.queue==1);advance(begun+2)
assert(not effects.IsActive(t,"root"));near(damage,40);near(a.percent,plain.animationSpeedPercent)
advance(a.attackEndsAt)
-- Cumulative mutually exclusive choices and unselected ordinary attack.
profiles.monster_0001={row("skill_slow",25,100,2000),row("skill_root",25,100,2000)}
a,t=new(false);start(a,{25});assert(view.Read(a.model,now).id=="skill_root")
advance(now+2);assert(effects.IsActive(t,"root"));advance(a.attackEndsAt)
a,t=new(false);start(a,{50});assert(a.model:GetAttribute("MonsterDebuffCast")==nil)
advance(now+plain.events.Hit.time);near(damage,60);advance(a.attackEndsAt)
-- Recheck range, cast state, and active effect at Hit.
profiles.monster_0001={row("skill_slow",100,100,2000)}
a,t=new(false);start(a,{0});connects=false;advance(now+2);assert(not effects.IsActive(t,"slow"));near(damage,60);advance(a.attackEndsAt);connects=true
a,t=new(false);start(a,{0});effects.Apply(a.model,t,skills.skill_slow);advance(now+2);assert(a.model:GetAttribute("MonsterAttackPhase")=="Miss");near(damage,60);advance(a.attackEndsAt)
a,t=new(false);start(a,{0});a.model:SetAttribute("SkillStunEpoch",1);executor.CancelCast(a);assert(view.Read(a.model,now)==nil);advance(now+2);assert(not effects.IsActive(t,"slow"));advance(a.attackEndsAt)
a,t=new(false);start(a,{0});executor.CancelCast(a);a.attackSerial+=1;a.attacking=false;a.model:SetAttribute("LifeState","Dying");advance(now+4);assert(not effects.IsActive(t,"slow"));near(damage,60)
-- Ranged retreat duration is preserved after the extended windup.
a,t=new(true);start(a,{0});local rangeNormal=timeline.ResolveForDuration(key,2.3);begun=now
near(a.attackEndsAt,begun+2+rangeNormal.duration-rangeNormal.events.Hit.time)
near(a.nextAttackAt-a.attackEndsAt,.4);advance(begun+2);near(a.percent,rangeNormal.animationSpeedPercent)
assert(effects.IsActive(t,"slow"));advance(a.nextAttackAt)
-- Max HP snapshot, not current HP or attacker damage. 2 ticks/sec.
profiles.monster_0001={row("skill_poison",100,100,2000)}
a,t=new(false);a.model:SetAttribute("Damage",999);t:SetAttribute("HP",50)
start(a,{0});advance(now+2);assert(effects.IsActive(t,"poison"));near(damage,60)
local poisonAt=now
for i=1,20 do
    advance(poisonAt+i*.5-.001);near(damage,60+i-1)
    advance(poisonAt+i*.5);near(damage,60+i)
end
advance(poisonAt+11);near(damage,80);near(t:GetAttribute("HP"),30)
assert(not effects.IsActive(t,"poison"));assert(view.Read(a.model,now)==nil)
-- Fractional rate .5 = one tick every two seconds; 1.25% of 200 -> 2.5.
a,t=new(false);t:SetAttribute("MaxHP",200);t:SetAttribute("HP",50)
local bleed={id="skill_bleed",name="Bleed",effect="bleed",duration=4,damagePct=1.25,ticksPerSecond=.5}
assert(effects.Apply(a.model,t,bleed));local appliedAt=now
advance(appliedAt+1.999);near(damage,80)
advance(appliedAt+2);near(damage,83);near(t:GetAttribute("HP"),47)
advance(appliedAt+3.999);near(damage,83)
advance(appliedAt+4);near(damage,85);near(t:GetAttribute("HP"),45)
assert(not effects.IsActive(t,"bleed"))
-- Reject invalid rates and stale catch-up after cancellation.
bleed.ticksPerSecond=0;assert(not effects.Apply(a.model,t,bleed));bleed.ticksPerSecond=2
assert(effects.Apply(a.model,t,bleed));effects.Clear(t);advance(now+5);near(damage,85)
-- Applied effects persist after death and removal of the original source.
a,t=new(false);t:SetAttribute("HP",50)
assert(effects.Apply(a.model,t,skills.skill_poison))
local afterDeath=now
advance(afterDeath+.5);near(t:GetAttribute("HP"),49)
a.model:SetAttribute("LifeState","Dying")
advance(afterDeath+1);near(t:GetAttribute("HP"),48)
assert(creditedSource==a.model and lastActiveAttacker==nil)
a.model.Parent=nil;a.model.removed=true
assert(not effects.Apply(a.model,t,bleed))
advance(afterDeath+10);near(t:GetAttribute("HP"),30)
assert(creditedSource==a.model and lastActiveAttacker==nil and not effects.IsActive(t,"poison"))
-- Retain the original test scope, even after removal. A target that changes
-- encounter owner is not harmed by pending periodic callbacks.
a,t=new(false)
a.model:SetAttribute("Game1GameplayTestOwner",7);a.model:SetAttribute("GameplayTestKind","zone")
t:SetAttribute("Game1GameplayTestOwner",7);t:SetAttribute("GameplayTestKind","player")
assert(effects.Apply(a.model,t,skills.skill_poison));local isolatedAt=now
a.model:SetAttribute("LifeState","Dying");a.model.Parent=nil;a.model.removed=true
advance(isolatedAt+.5);near(t:GetAttribute("HP"),99)
t:SetAttribute("Game1GameplayTestOwner",8)
advance(isolatedAt+1);near(t:GetAttribute("HP"),99)
effects.Clear(t)
-- Death of the target still terminates the effect; never transfer it to respawn.
a,t=new(false);assert(effects.Apply(a.model,t,skills.skill_poison))
local targetDeath=now
advance(targetDeath+.5);near(t:GetAttribute("HP"),99)
t:SetAttribute("LifeState","Dying");advance(targetDeath+10);near(t:GetAttribute("HP"),99)
assert(not effects.IsActive(t,"poison"))

print("PASS: existing attack / 2s cast / recovery / active fallback / independent rolls / range / stun / death / ranged / real periodic effect / source death+removal / isolation / target death")
`;
let program=pre;
for(const [name,path] of Object.entries(paths))program+="\nmods[\""+name+"\"]=function()\n"+readFileSync("src/"+path+"/"+name+".luau","utf8")+"\nend\n";
program+=post;
const state=await LuauState.createAsync({print:(...args)=>console.log(...args)});
await state.loadstring(program,'monster-debuff-runtime',true)();state.destroy();
