import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import('luau-web');
const source=readFileSync(new URL('../../src/server/combat/HitboxAssetDefinitions.luau',import.meta.url),'utf8');
const fixture=String.raw`
local V={}
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
V.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
local Vector3={new=v}
local F={}
local function cf(p)return setmetatable({Position=p,UpVector=v(0,1,0)},F)end
F.__index=function(f,k)if k=="Rotation" then return cf(v(0,0,0)) end;return F[k]end
F.__mul=function(a,b)return cf(a.Position+b.Position)end
function F:GetComponents()return self.Position.X,self.Position.Y,self.Position.Z,1,0,0,0,1,0,0,0,1 end
function F:VectorToObjectSpace(p)return p end
function F:ToObjectSpace(b)return cf(b.Position-self.Position)end
local CFrame={new=cf,identity=cf(v(0,0,0))}
local function enc(x)
 if type(x)=="table" then local keys={} for k in pairs(x)do table.insert(keys,k)end;table.sort(keys);local a={} for _,k in ipairs(keys)do table.insert(a,tostring(k)..":"..enc(x[k]))end;return "{"..table.concat(a,",").."}" end
 return tostring(x)
end
local encoded={}
local http={JSONEncode=function(_,x)local key=enc(x);encoded[key]=x;return key end,JSONDecode=function(_,key)return assert(encoded[key])end}
local registry={schemaVersion=2,entries={}}
local game={GetService=function(_,key)assert(key=="HttpService");return http end}
local script={Parent={WaitForChild=function()return registry end}}
local require=function(x)return x end
local vis={Name="Visual"}
local function part(n,p)local m={Name=n,Parent=vis,Position=p,CFrame=cf(p)}
 function m:IsA(t)return t=="BasePart" or t=="MeshPart" end;return m end
local function bone(n,p,localPosition)
 local b={Name=n,Parent=p,CFrame=cf(localPosition),Transform=CFrame.identity}
 function b:IsA(t)return t=="Bone"end;return b
end
local primary=part("Body",v(0,0,0))
local other=part("RootPart",v(1,0,0))
local a=bone("neck",primary,v(0,1,0))
local b=bone("head",a,v(0,1,0))
local c=bone("pelvis",other,v(0,2,0))
function vis:GetDescendants()return {primary,other,a,b,c}end
local binding={visual=vis,records={{meshPart=primary,path="Body",geometryKey="rbxassetid://1",scale=v(1,1,1),bonesByName={neck=a,head=b}},
 {meshPart=other,path="RootPart",geometryKey="rbxassetid://2",scale=v(1,1,1),bonesByName={pelvis=c}}},
 bonesByName={neck=a,head=b,pelvis=c},headBone=b,headParentBone=a,root={Position=v(0,0,0),CFrame=cf(v(0,0,0))}}
`;
const exercise=String.raw`
local old=Definitions.Signature(binding)
local signed=old[2]
registry.entries={{key="test",signature=http:JSONEncode(old),definition={broadRadius=5,sourceVertexCount=2,bodyBoxes={{kind="bone",recordIndex=1,boneName="neck",center={0,0,0},size={1,1,1}}}}}}
local Loaded=loadDefs()
local function move(x,delta)
 primary.Position=v(x,0,x);primary.CFrame=cf(primary.Position)
 other.Position=v(x+1+delta,0,x);other.CFrame=cf(other.Position)
 binding.root.Position=v(x,0,x);binding.root.CFrame=cf(binding.root.Position)
end
assert(Loaded.Lookup(binding,"test"))
move(-5300,.00048)
local d=assert(Loaded.Lookup(binding,"test"))
assert(d.bodyBoxes[1].size.Y==1)
a.Transform=cf(v(0,.0004,0));assert(not Loaded.Lookup(binding,"test"),"same mesh pose must remain strict")
a.Transform=CFrame.identity
c.Transform=cf(v(0,.02,0));assert(not Loaded.Lookup(binding,"test"),"other part pose must remain strict beyond ULP")
c.Transform=CFrame.identity
move(-5300,.02);assert(not Loaded.Lookup(binding,"test"),"real mesh placement change must fail")
move(0,.00048);assert(not Loaded.Lookup(binding,"test"),"near-origin same delta is not float cancellation")
move(-5300,0);assert(Loaded.Lookup(binding,"test"))
return true
`;
const vm=await LuauState.createAsync({warn:()=>{},print:()=>{}});
try{
 const code=fixture+'\nlocal function loadDefs()\n'+source+'\nend\nlocal Definitions=loadDefs()\n'+exercise;
 assert.deepEqual(await vm.loadstring(code,'far origin hitbox',true)(),[true]);
 console.log('PASS: distant local bone pose survives translation; only cross-part float32 slack; true pose/mesh changes rejected');
}finally{vm.destroy()}
