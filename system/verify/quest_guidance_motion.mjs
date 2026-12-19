// Exercise actual PreRender placement plus QuestRouteGeometry with lightweight world doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const {resolve}=await import('node:path');
const root=new URL('../../',import.meta.url), read=p=>{try{return readFileSync(new URL(p,root),'utf8')}
 catch(e){if(e.code!=='ENOENT'||!process.env.GAME1_QUEST_BASE_ROOT) throw e;return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,p),'utf8')}};
const geometry=read('src/shared/world/QuestRouteGeometry.luau');
const trail=read('src/client/npc/QuestLegacyTrail.luau');
const compass=read('src/client/npc/QuestDirectionGuide.luau');
const mode=read('src/shared/world/QuestRouteMode.luau');
const legacyRouting=read('src/server/npc/QuestService.luau');
const vm=await LuauState.createAsync();
const pre=`
local Vector3={}
local mt={}
function Vector3.new(x,y,z) return setmetatable({X=x,Y=y,Z=z},mt) end
mt.__add=function(a,b)return Vector3.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
mt.__sub=function(a,b)return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
mt.__mul=function(a,b)return Vector3.new(a.X*b,a.Y*b,a.Z*b)end
mt.__div=function(a,b)return Vector3.new(a.X/b,a.Y/b,a.Z/b)end
local function dot(a,b)return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
mt.__index=function(a,k)
    if k=="Magnitude" then return math.sqrt(dot(a,a)) end
    if k=="Unit" then local n=a.Magnitude; return if n>0 then a/n else Vector3.new(0,0,0) end
    if k=="Dot" then return dot end
    if k=="Lerp" then return function(p,q,t)return p+(q-p)*t end end
end
Vector3.yAxis=Vector3.new(0,1,0)
local now, beforeRender=0,nil
local os={clock=function()return now end}
local Enum={RaycastFilterType={Exclude="Exclude"}}
local RaycastParams={new=function()return {}end}
local rootPart={Position=Vector3.new(20,0,0),Size=Vector3.new(1,1.3,1),IsA=function()return true end}
local character={FindFirstChild=function()return rootPart end,GetAttribute=function()return "Alive" end}
local Players={LocalPlayer={Character=character,GetAttribute=function()return nil end}}
local Run={PreRender={Connect=function(_,f) beforeRender=f;return {Disconnect=function() beforeRender=nil end} end}}
local function node(n)return {Name=n,WaitForChild=function(_,key)return node(key)end}end
local game={GetService=function(_,k)return ({Players=Players,RunService=Run,ReplicatedStorage=node("Shared")})[k]end}
local script={Parent=node("npc")}
local workspace={Spherecast=function()return nil end}
local drawn, destroyCount={},0
local calls={QuestGroundSurface={Create=function()return function(p)return p,Vector3.yAxis end end},
 QuestChevronTrail={Create=function()
  return {Hide=function(i)drawn[i]=nil end,Draw=function(i,p,n,d,a)drawn[i]={p=p,d=d,a=a}end,
  Destroy=function()destroyCount+=1;table.clear(drawn)end}
 end}}
local function require(ref)return assert(calls[ref.Name],ref.Name)end
`;
const post=`
local function near(a,b)assert(math.abs(a-b)<0.00001,tostring(a).." vs "..tostring(b))end
local function step(time,x,z)
    now=time;rootPart.Position=Vector3.new(x,0,z);assert(beforeRender);beforeRender()
end
local function checkPhase(target,time,begin,anchorLength,onSuffix)
    local count=0
    for _,marker in pairs(drawn)do
        if onSuffix and math.abs(marker.p.Z)>0.00001 then continue end
        local remaining=target-marker.p
        assert(marker.d:Dot(remaining)>0,"marker points away from destination")
        local slot=(remaining.Magnitude+7*(time-begin)-(anchorLength-2))/4
        near(slot,math.floor(slot+0.5));count+=1
    end
    assert(count>4)
end
local target=Vector3.new(150,0,0)
local points={Vector3.new(0,0,0),target}
Guide.Start(target,points,true)
step(0,20,0);local parked=drawn[2].p.X
step(.10,20,0);near(drawn[2].p.X-parked,.7)
checkPhase(target,.10,0,130)
step(.13,38,0);checkPhase(target,.13,0,130) -- sprint forward past a stale join: no backwards connector
step(.16,14,0);checkPhase(target,.16,0,130) -- retreat faster than arrow flow
step(.19,25,11);checkPhase(target,.19,0,130,true) -- fixed path phase survives a lateral connector
step(2.2,72,0);checkPhase(target,2.2,0,130) -- Join advances the starting offset
step(4.3,23,0);checkPhase(target,4.3,0,130) -- Join can move backward without reversing its arrows
local stopped=destroyCount
Guide.Start(target,nil,true)
step(4.3,23,0);local straight=150-23
step(4.35,48,0);checkPhase(target,4.35,4.3,straight)
step(4.40,13,0);checkPhase(target,4.40,4.3,straight)
step(4.45,35,18);checkPhase(target,4.45,4.3,straight) -- radial phase survives changing geometry
step(4.50,149,0);assert(beforeRender and destroyCount==stopped+1) -- near is not interacted
Guide.Stop();assert(not beforeRender and destroyCount==stopped+2)
local west=Vector3.new(-80,0,0)
Guide.Start(west,nil,true)
step(4.50,20,0);checkPhase(west,4.50,4.50,100)
for _,marker in pairs(drawn)do assert(marker.d.X<0)end
local corner=Vector3.new(40,0,0)
local turned=Vector3.new(40,0,90)
Guide.Start(turned,{Vector3.new(0,0,0),corner,turned},true)
step(4.50,20,0);step(4.55,40,26)
local turns=0
for _,marker in pairs(drawn)do
    near(marker.p.X,40);assert(marker.p.Z>26 and marker.d.Z>0)
    local slot=((90-marker.p.Z)+.35-(110-2))/4
    near(slot,math.floor(slot+0.5));turns+=1
end
assert(turns>4)
Guide.Start(target,nil,false)
step(4.60,149,0);assert(not beforeRender) -- coordinate-only routes keep distance arrival
return true
`;
try {
 const code=[pre,'calls.QuestRouteGeometry=(function()',geometry,'end)()','local Guide=(function()',trail,'end)()',post].join('\n');
 assert.deepEqual(await vm.loadstring(code,'quest-world-phase-in-PreRender',true)(),[true]);
 console.log('PASS: isolated disabled-by-default legacy trail dynamics remain available only by explicit opt-in.');
 const legacyFixture=String.raw`
 workspace.FindFirstChild=function()return nil end
 calls.QuestRouteMode=(function()
 `+mode+String.raw`
 end)()
 calls.NpcSpawnRegistry={records={{npcDefinitionId="jimm",enabled=true,placeId=0,position={x=200,y=3,z=90}}}}
 local Service=(function()
 `+legacyRouting+String.raw`
 end)()
 local old={targetNpcId="jimm",route={path={{0,0,0},{80,0,0}}}}
 local path,target=Service.Route(old,Vector3.new(0,0,0))
 assert(path==nil and target.X==200 and target.Y==3 and target.Z==90)
 path,target=Service.Route({route=old.route},Vector3.new(0,0,0))
 assert(path==nil and target.X==80)
 path,target=Service.Route({destination={10,20,30},route=old.route},Vector3.new(0,0,0))
 assert(path==nil and target.X==10 and target.Y==20 and target.Z==30)
 path,target=Service.Route({route={path={{0,0,0},{0/0,0,1}}}},Vector3.new(0,0,0))
 assert(path==nil and target==nil)
 return true
 `;
 assert.deepEqual(await vm.loadstring(pre+legacyFixture,'legacy-projects-destination-not-trail',true)(),[true]);
 console.log('PASS: legacy points to the exact NPC, coordinate, or original route end with no client path, invalid destination ignored.');
 const compassFixture=String.raw`
 local creates, hides, frames = 0,0,0
 calls.QuestRouteMode=(function()
 `+mode+String.raw`
 end)()
 assert(not calls.QuestRouteMode.LegacyTrailEnabled and not calls.QuestLegacyTrail)
 calls.QuestGroundSurface=nil
 calls.QuestChevronTrail={Create=function(count)
     creates+=1;assert(count==1)
     return {Draw=function(i,p,n,d,a) assert(i==1 and n.Y==1 and d.Y==0 and a==1)
        drawn[1]={p=p,d=d};frames+=1
     end,Hide=function(i)assert(i==1);hides+=1;drawn[1]=nil end,
       Destroy=function()destroyCount+=1;table.clear(drawn)end}
 end}
 local Guide=(function()
 `+compass+String.raw`
 end)()
 local function near(a,b)assert(math.abs(a-b)<0.00001,tostring(a).." vs "..tostring(b))end
 local function step(time,x,z,y)
     now=time;rootPart.Position=Vector3.new(x,y or 0,z);assert(beforeRender);beforeRender()
 end
 local radius=4.3
 local target=Vector3.new(200,20,0)
 local points=setmetatable({},{__len=function()error("default compass must not consult a path")end})
 Guide.Start(target,points,true,true)
 step(0,20,0)
 local arrow=drawn[1]
 near(arrow.p.X,20+radius);near(arrow.p.Z,0);near(arrow.p.Y,0)
 near(arrow.d.X,1);near(arrow.d.Z,0)
 local quarter=1.15/4
 for _,pos in ipairs({{20,0},{45,0},{-20,0},{14,32}}) do
     step(quarter,pos[1],pos[2])
     arrow=drawn[1]
     local delta=target-rootPart.Position
     local flat=Vector3.new(delta.X,0,delta.Z).Unit
     near(arrow.d:Dot(flat),1)
     near((arrow.p-rootPart.Position).Magnitude,radius+.45)
 end
 step(3*quarter,-30,0)
 near(drawn[1].p.X-(-30),radius-.45)
 -- Near on the horizontal plane hides, without ending authentic NPC guidance.
 step(1.15,199,0,20);assert(hides==1 and not drawn[1] and beforeRender)
 step(1.20,100,0,20);assert(drawn[1] and creates==1)
 Players.LocalPlayer.Character=nil;beforeRender();assert(not drawn[1] and beforeRender)
 Players.LocalPlayer.Character={FindFirstChild=function()return rootPart end,GetAttribute=function()return "Alive" end}
 step(2,440,17,100);assert(drawn[1] and drawn[1].d.X<0 and drawn[1].d.Z<0)
 near(drawn[1].p.Y,100)
 local conn=beforeRender
 Guide.Start(Vector3.new(440,100,300),nil,true)
 step(2,440,17,100)
 assert(beforeRender==conn and creates==1 and drawn[1].d.Z==1)
 Guide.Stop();assert(not beforeRender and destroyCount==1)
 Guide.Start(Vector3.new(1,0,2),nil,false,true)
 step(2,1,1);assert(not beforeRender and destroyCount==2)
 Guide.Start(Vector3.new(0/0,0,0),nil,true);assert(not beforeRender and creates==2)
 return true
 `;
 assert.deepEqual(await vm.loadstring(pre+compassFixture,'single-compass-in-PreRender',true)(),[true]);
 console.log('PASS: one route-art chevron by default, no path or probes, constant time bob standing/moving forward/back/side, target swap/arrival/respawn/invalid cleanup.');
} finally {vm.destroy();}
