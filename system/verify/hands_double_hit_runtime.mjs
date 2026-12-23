// Drive the real game attack input, session scheduler and damage authority.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 AttackService:'server/combat',AttackDamageResolver:'server/combat',AttackSessionStore:'server/combat',DamageService:'server/combat',
 MeleeHitPlan:'shared/combat',AttackTimelineData:'shared/combat',AttackTimelineConfig:'shared/combat',
 CharacterAttackCadence:'shared/combat',CharacterAttackHitEnd:'shared/combat',
 CharacterAnimationRegistry:'shared/character',CharacterAnimationVariantMerge:'shared/character',CriticalStats:'shared/balance', HeldEquipmentPolicy:'shared/weapon',
};
const pre=`
local function signal()
 local functions={}
 return {Connect=function(_,f)table.insert(functions,f)end,Fire=function(_,...) for _,f in ipairs(functions)do f(...)end end}
end
local function obj(kind,name)
 local children,attributes={},{}
 local p={Name=name,OnServerEvent=signal()}
 local o={}
 function o:IsA(k)return kind==k end
 function o:FindFirstChild(n)return children[n]end
 function o:WaitForChild(n)if not children[n] then children[n]=obj("Folder",n)end;return children[n]end
 function o:GetAttribute(n)return attributes[n]end
 function o:SetAttribute(n,v)attributes[n]=v end
 function o:_add(child)children[child.Name]=child end
 return setmetatable(o,{__index=p,__newindex=function(_,k,v)p[k]=v;if k=="Parent" and v then v:_add(o)end end})
end
local Instance={new=obj}
local Players={PlayerRemoving=signal()}
local storage=obj("Folder","Storage")
local game={GetService=function(_,k) return ({Players=Players,ReplicatedStorage=storage,RunService={IsStudio=function()return false end}})[k]end}
local script={Parent=storage:WaitForChild("Server"):WaitForChild("combat")}
script.Parent.Parent=storage:WaitForChild("Server")
script.Parent.Parent:WaitForChild("gathering"):WaitForChild("GatheringService")
local now,timers=0,{}
local os={clock=function()return now end}
local task={delay=function(t,f)table.insert(timers,{at=now+t,f=f})end}
local function waitUntil(t)
 while true do
  table.sort(timers,function(a,b)return a.at<b.at end)
  if not timers[1] or timers[1].at>t then break end
  local cb=table.remove(timers,1)
  now=cb.at;cb.f()
 end
 now=t
end
local warn=function()end
local function noop()end
local rolls,misses,events=0,0,{}
local allowHit,victim=true,nil
local Random={new=function()return {NextNumber=function()
 rolls+=1
 return if rolls%2==1 then 0 else 99
end}end}
local cache={
 AttackConfig={Range=5,MaxAimDistance=40,MeleeDefaultArcAngle=100,MeleeVerticalPadding=1},
 WeaponBounceConfig={Enabled=false},WeaponBounceService={},SurfaceSwimmingContact={IsSwimming=function()return false end},
 GameplayAttackFallback={ClipId="disabled",Allowed=function()return false end},
 AttackAimGeometry={Normalize=function()return nil,nil end,HeadshotSegment=function()return nil,nil end},
 MeleeMovingFacing={Resolve=function(look)return look end},
 BowAimGeometry={},BowProjectileConfig={},BowHitscanService={},BowAmmoService={Start=noop},
 CombatContactEvents={HasWorld=function()return false end,Actor=noop},MeleeEnvironmentContact={},
 LandscapeSwayService={MeleeArc=noop},GatheringService={},EntityHitboxService={},HostilePursuitRegistry={},
 AttackFeedbackTargeting={Evaluate=function()return "valid" end},
 AttackPresentationState={AimRemoteName="VisualAim",AimAttribute="Aim",Begin=noop,Clear=noop},
 GameplayCombatReport={Attack=noop,Damage=noop},HitEffectService={Publish=noop},
 CombatStateService={ActivatePair=noop},GameplayTestIsolation={Allows=function()return true end},CharacterHealing={OnDamage=noop},
 Balance={Rules={maxCritChance=100,critMultiplier=2}},
 ActorDamageSignals={Publish=function(_,target,attempted,applied,killed)
     assert(target==victim);table.insert(events,{attempted=attempted,applied=applied,killed=killed,at=now})
 end},
 CombatFeedbackService={PublishDamage=noop,PublishAttackOutcome=function()misses+=1 end},
 MeleeTargetQuery={Find=function()
   return if allowHit then {{model=victim,hit={hitPosition={}}}} else {}
 end},
}
local mods={}
local function require(ref)
 if not cache[ref.Name] then cache[ref.Name]=assert(mods[ref.Name],ref.Name)() end
 return cache[ref.Name]
end
`;

const post=`
require({Name="AttackService"}).Start()
local timeline=require({Name="AttackTimelineConfig"})
local intent=storage:WaitForChild("Game1Remotes"):WaitForChild("AttackIntent").OnServerEvent
local function actor(name)
 local c=obj("Model",name);c.Parent=storage
 c:SetAttribute("LifeState","Alive");c:SetAttribute("Damageable",true);c:SetAttribute("HP",100)
 return c
end
local id=0
local function begin(rig,set,kind,defense,crit,hp,speed)
 local p={Name="Fixture"}
 local c=actor(rig);p.Character=c
 local part=obj("BasePart","RootCollider");part.CFrame={LookVector={}};part.Parent=c
 c:SetAttribute("AnimationProfileId",rig)
 c:SetAttribute("AnimationWeaponSet",set)
 c:SetAttribute("EquippedWeaponType",kind)
 c:SetAttribute("Damage",25)
 c:SetAttribute("AttackSpeed",speed or 100)
 c:SetAttribute("CritChance",crit or 0)
 victim=actor("Victim");victim:SetAttribute("Defense",defense);victim:SetAttribute("HP",hp or 100)
 allowHit=true;events={};rolls=0;misses=0
 local clip=rig.."__weapon__"..set.."__attack__01"
 id+=1
 local t=timeline.ResolveCharacterRuntime(clip,speed or 100)
 local started=now
 intent:Fire(p,{clipId=clip,clientAttackId=id})
 assert(c:GetAttribute("AttackClipId")==clip)
 return p,c,t,started,clip
end
for _,rig in ipairs({"human_female","human_male"}) do
 local _,c,t,started=begin(rig,"hands","",8,0,nil,125)
 assert(t.splitFinalDamage and math.abs(t.events.HitFirst.normalizedTime-14/45)<1e-8)
 assert(math.abs(t.events.HitFirst.sourceTime-(if rig=="human_female" then 7/12 else 7/15))<1e-7)
 assert(math.abs(t.events.HitEnd.normalizedTime-.69159)<.00001)
 waitUntil(started+t.events.HitFirst.time-.00001);assert(#events==0)
 waitUntil(started+t.events.HitFirst.time);assert(#events==1 and events[1].applied==8)
 waitUntil(started+t.events.HitEnd.time);assert(#events==2 and events[2].applied==9 and victim:GetAttribute("HP")==83)
 assert(events[1].attempted+events[2].attempted==25 and rolls==0 and misses==0)
 waitUntil(started+t.duration)
 assert(c:GetAttribute("AttackEndsAt")==nil)
end
local p,c,t,start,clip=begin("human_male","hands","",7,20)
waitUntil(start+t.events.HitFirst.time)
assert(#events==1 and events[1].applied==21 and rolls==1)
intent:Fire(p,{clipId=clip,clientAttackId=id+1})
assert(c:GetAttribute("AttackStartedAt")==start) -- one cooldown until the full sequence ends
waitUntil(start+t.events.HitEnd.time)
assert(#events==2 and events[2].applied==22 and rolls==1 and victim:GetAttribute("HP")==57)
waitUntil(start+t.duration)
p,c,t,start=begin("human_male","hands","",8,20)
waitUntil(start+t.events.HitFirst.time)
c:SetAttribute("SkillStunEpoch",1)
waitUntil(start+t.duration)
assert(#events==1 and rolls==1)
p,c,t,start=begin("human_female","hands","",8,0,6)
waitUntil(start+t.duration)
assert(#events==1 and events[1].killed and victim:GetAttribute("LifeState")=="Dying")
p,c,t,start=begin("human_female","hands","",8)
allowHit=false
waitUntil(start+t.events.HitFirst.time)
allowHit=true
waitUntil(start+t.duration)
assert(#events==1 and events[1].applied==9 and misses==0)
p,c,t,start=begin("human_male","hands","",8)
allowHit=false
waitUntil(start+t.duration)
assert(#events==0 and misses==1)
p,c,t,start=begin("human_male","dualswords","dualswords",8)
assert(not t.splitFinalDamage and t.events.HitFirst.normalizedTime<.28)
waitUntil(start+t.duration)
assert(#events==2 and events[1].applied==4 and events[2].applied==5)
for _,set in ipairs({"1hs","2hs"}) do
 p,c,t,start=begin("human_male",set,"sword",8)
 assert(not t.splitFinalDamage and not t.events.HitFirst)
 waitUntil(start+t.duration)
 assert(#events==1 and events[1].applied==17)
end
local blockedPlayer={Name="Fishing fixture"}
local rodActor=actor("human_male");blockedPlayer.Character=rodActor
local rodRoot=obj("BasePart","RootCollider");rodRoot.CFrame={LookVector={}};rodRoot.Parent=rodActor
rodActor:SetAttribute("AnimationProfileId","human_male")
rodActor:SetAttribute("AnimationWeaponSet","1hs")
rodActor:SetAttribute("EquippedWeaponType","fishing_rod")
rodActor:SetAttribute("AttackSpeed",100);rodActor:SetAttribute("Damage",25)
local prior=#events
intent:Fire(blockedPlayer,{clipId="human_male__weapon__1hs__attack__01",clientAttackId=999})
assert(rodActor:GetAttribute("AttackEndsAt")==nil and #events==prior,"valid combat clip rejected while holding rod")
return true
`;
const vm=await LuauState.createAsync();
try {
 const source=[pre,...Object.entries(paths).map(([name,dir])=> 'mods.'+name+'=function()\n'
  +readFileSync(new URL('../../src/'+dir+'/'+name+'.luau',import.meta.url),'utf8')+'\nend'),post].join('\n');
 assert.deepEqual(await vm.loadstring(source,'hands-double-hit',true)(),[true]);
 console.log('PASS: real AttackIntent and damage authority: male/female authored phases, one critical roll, full final budget, no duplication, miss/stun/death/cooldown and unchanged dualswords/1hs/2hs.');
} finally {vm.destroy();}

const elements=new Map();
const $=name=>{
 if(!elements.has(name))elements.set(name,{querySelectorAll:()=>[]});
 return elements.get(name);
};
const catalog=[{name:'HitFirst',label:'first hit'},{name:'HitEnd',label:'second hit'}];
const clipId='human_female__weapon__hands__attack__01';
const row={subjectType:'characters',subjectId:'human_female',clipId,weaponSet:'hands',duration:1.875,
 subjectName:'Human Female',clipName:'hands_attack_01',modelAssetId:'123',animationAssetId:'456',
 events:{HitFirst:{normalizedTime:14/45},HitEnd:{normalizedTime:.69159}},eventCatalog:catalog,configured:true};
let active=row, requests=[];
const sandbox={window:{},$,document:{},esc:String,toast(){},setInterval,clearInterval,
 request:async (url,args)=>{requests.push([url,args]);return {items:[active],subjects:{characters:[{id:'human_female',name:'Human Female'}]}};}};
runInNewContext(readFileSync(new URL('../control-center/static/timelines.js',import.meta.url),'utf8'),sandbox);
sandbox.window.game1TimelinesSelectAttack('human_female',clipId);
await sandbox.window.game1TimelinesLoad();
assert.match($('timeline-events').innerHTML,/data-timeline-event="HitFirst"/);
assert.match($('timeline-events').innerHTML,/data-timeline-event="HitEnd"/);
assert.equal($('timeline-save').disabled,false);
assert.equal(sandbox.timelineDraftCanSave(row,{duration:1.875,events:{HitEnd:row.events.HitEnd}}),false);
assert.equal(sandbox.timelineDraftCanSave(row,{duration:1.875,events:{HitFirst:{normalizedTime:.8},HitEnd:row.events.HitEnd}}),false);
active={...row,eventCatalog:[catalog[1]],events:{HitEnd:row.events.HitEnd}};
sandbox.window.game1TimelinesSelectAttack('human_female',clipId);
await sandbox.window.game1TimelinesLoad();
assert.equal($('timeline-open-studio').disabled,true);
assert.equal($('timeline-save').disabled,true);
await $('timeline-save').onclick();
assert.equal(requests.some(([url])=>url.endsWith('/save')),false);
console.log('PASS: web read model has both editable contact rows and rejects writes against a stale Host.');
