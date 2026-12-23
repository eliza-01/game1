// Exercise the live direct quest compass in PreRender with lightweight doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url),read=p=>readFileSync(new URL(p,root),'utf8');
const compass=read('src/client/npc/QuestDirectionGuide.luau');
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
try {
 const compassFixture=String.raw`
 local creates, hides, frames = 0,0,0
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
 Guide.Start(target,true)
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
 Guide.Start(Vector3.new(440,100,300),true)
 step(2,440,17,100)
 assert(beforeRender==conn and creates==1 and drawn[1].d.Z==1)
 Guide.Stop();assert(not beforeRender and destroyCount==1)
 Guide.Start(Vector3.new(1,0,2),false)
 step(2,1,1);assert(not beforeRender and destroyCount==2)
 Guide.Start(Vector3.new(0/0,0,0),true);assert(not beforeRender and creates==2)
 return true
 `;
 assert.deepEqual(await vm.loadstring(pre+compassFixture,'single-compass-in-PreRender',true)(),[true]);
 console.log('PASS: one route-art chevron by default, no path or probes, constant time bob standing/moving forward/back/side, target swap/arrival/respawn/invalid cleanup.');
} finally {vm.destroy();}
