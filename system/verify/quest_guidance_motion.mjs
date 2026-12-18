// Exercise actual PreRender placement plus QuestRouteGeometry with lightweight world doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const geometry=read('src/shared/world/QuestRouteGeometry.luau');
const route=read('src/client/npc/QuestDirectionGuide.luau');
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
local Players={LocalPlayer={Character=character}}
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
 const code=[pre,'calls.QuestRouteGeometry=(function()',geometry,'end)()','local Guide=(function()',route,'end)()',post].join('\n');
 assert.deepEqual(await vm.loadstring(code,'quest-world-phase-in-PreRender',true)(),[true]);
 console.log('PASS: actual quest PreRender, 7 studs/s standing, backwards/forwards/sideways motion, path rejoin, corner, destination swap and distinct proximity policy.');
} finally {vm.destroy();}
