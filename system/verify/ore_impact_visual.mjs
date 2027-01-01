import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import('luau-web');
const source=readFileSync(new URL('../../src/client/world/OreImpactVisual.luau',import.meta.url),'utf8');
const fixture=String.raw`
local V={}
V.__index=function(t,k) if k=="Magnitude" then return math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z) elseif k=="Unit" then return t*(1/t.Magnitude) end end
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
V.__mul=function(a,b)return vec(a.X*b,a.Y*b,a.Z*b)end
local Vector3={new=vec}
local function typeof(v)return if getmetatable(v)==V then "Vector3" else type(v) end
local CF={}
CF.__mul=function(a,b)return setmetatable({Position=a.Position+b.Position},CF) end
local CFrame={new=function(v)return setmetatable({Position=v},CF)end,Angles=function()return setmetatable({Position=vec(0,0,0)},CF)end}
local Color3={fromRGB=function(...)return {...}end}
local Random={new=function()return {NextNumber=function(_,a,b)return (a+b)/2 end}end}
local workspace={}
local parts,queue={},{}
local Instance={new=function(kind)local p={kind=kind};table.insert(parts,p);return p end}
local Profile={ShardsPerHit=5}
local Enum={Material={Neon=1},EasingStyle={Quad=1},EasingDirection={Out=1,In=2}}
local TweenInfo={new=function(...)return {...}end}
local TweenService={Create=function(_,part,info,goal)
 local completed
 local tween={part=part,goal=goal,info=info,Completed={Once=function(_,fn)completed=fn end}}
 function tween:Play()table.insert(queue,self)end
 function tween:Destroy()end
 function tween:Finish()part.CFrame=goal.CFrame;if goal.Transparency then part.Transparency=goal.Transparency end;completed()end
 return tween
end}
local RS={WaitForChild=function(self)return self end}
local game={GetService=function(_,key)return if key=="TweenService" then TweenService else RS end}
local require=function()return Profile end
`;
const exercise=String.raw`
local origin=vec(0,10,0)
Visual.Impact(origin,"Violet",vec(0,0,1),false)
assert(#parts==5 and #queue==5)
local minX,maxX=1e9,-1e9
for _,t in ipairs(queue)do
 local p=t.part;assert(p.Size.X>=.34 and p.Size.Y>.6 and p.CanCollide==false and p.CanQuery==false and p.Anchored)
 local pos=t.goal.CFrame.Position;assert(pos.Y>12 and pos.Z>0)
 minX=math.min(minX,pos.X);maxX=math.max(maxX,pos.X)
end
assert(minX<-2 and maxX>2)
local launch=queue;queue={}
for _,t in ipairs(launch)do t:Finish()end
assert(#queue==5)
for _,t in ipairs(queue)do assert(t.goal.CFrame.Position.Y>origin.Y and t.goal.CFrame.Position.Z>0 and t.goal.Transparency==1);t:Finish()end
for _,p in ipairs(parts)do assert(p.Parent==nil)end
queue={};Visual.Impact(origin,"Turquoise",vec(0,0,-1),true)
assert(#queue==3 and #parts==5)
for _,t in ipairs(queue)do assert(t.goal.CFrame.Position.Z<0)end
for i=1,20 do Visual.Impact(origin,"Violet",vec(0,0,1),false) end
assert(#parts==36)
return true
`;
const vm=await LuauState.createAsync();
try{
 assert.deepEqual(await vm.loadstring(fixture+'\nlocal Visual=(function()\n'+source+'\nend)()\n'+exercise,'ore fan visual',true)(),[true]);
 console.log('PASS: larger, lifted left/center/right fan, reversed direction, fade above contact, low-tier and pool cap');
}finally{vm.destroy()}
