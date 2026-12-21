// Real house hinge actuator, authored collider binding and door permissions.
import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {join} from 'node:path';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 HouseHingeCollider:'src/shared/world/HouseHingeCollider.luau',
 HouseHingeRig:'src/shared/world/HouseHingeRig.luau',
 HouseSocketContract:'src/shared/world/HouseSocketContract.luau',
 HouseDoorCollision:'src/server/world/HouseDoorCollision.luau',
 HouseHingeService:'src/server/world/HouseHingeService.luau',
 HouseDoorService:'src/server/world/HouseDoorService.luau',
};
const read=p=>{
 const stage=process.env.GAME1_WORLD_AUDIO_STAGE;
 const root=process.env.GAME1_WORLD_AUDIO_BASE;
 const staged=stage&&join(stage,p);
 return readFileSync(staged&&existsSync(staged)?staged:(root?join(root,p):new URL('../../'+p,import.meta.url)),'utf8');
};
const source=String.raw`
local clock=100
local listeners={}
local RunService={Heartbeat={Connect=function(_,fn)
 listeners[fn]=true
 return {Disconnect=function()listeners[fn]=nil end}
end}}
local Workspace={GetServerTimeNow=function()return clock end}
local CollectionService={AddTag=function()end,RemoveTag=function()end}
local function path(name)
 return {Name=name,WaitForChild=function(_,key)return path(key)end}
end
local game={GetService=function(_,key)return ({CollectionService=CollectionService,RunService=RunService,
 Workspace=Workspace,ReplicatedStorage=path("RS")})[key]end}
local timers={}
local task={delay=function(_,cb)table.insert(timers,cb);return cb end}
local axes={Dot=function()return 1 end}
local vmt={}
vmt.__sub=function(a,b)return {Magnitude=math.abs(a.X-b.X)}end
local frameMt={}
local function frame(x,y)
 return setmetatable({x=x,angle=y,Position=setmetatable({X=x},vmt),
  UpVector=axes,ToObjectSpace=function(self,other)return frame(other.x-self.x,other.angle-self.angle)end,
  VectorToObjectSpace=function(_,v)return v end},frameMt)
end
frameMt.__mul=function(a,b)return frame(a.x+b.x,a.angle+b.angle)end
local CFrame={Angles=function(_,y,_)return frame(0,y)end}
local Vector3={new=function(x,y,z)return {X=x,Y=y,Z=z}end}
local Enum={CollisionFidelity={Box="box"}}
local builtin=typeof
local function typeof(v)return if getmetatable(v)==frameMt then "CFrame" else builtin(v) end
local function object(class,name,parent)
 local o={Name=name,attrs={},children={}}
 local props={CFrame=frame(0,0),WorldCFrame=frame(0,0),CanCollide=false,CanQuery=true,CanTouch=true,CollisionGroup="door",
  Size=Vector3.new(2,2,2),CollisionFidelity=Enum.CollisionFidelity.Box}
 function o:IsA(k)return class==k or (k=="BasePart" and (class=="Part" or class=="MeshPart"))end
 function o:SetAttribute(k,v)self.attrs[k]=v end
 function o:GetAttribute(k)return self.attrs[k]end
 function o:GetFullName()return self.Name end
 function o:FindFirstChild(n)
  for _,child in ipairs(self.children) do if child.Name==n then return child end end
 end
 function o:GetDescendants()
  local all={}
  local function visit(node)
   for _,child in ipairs(node.children) do table.insert(all,child);visit(child)end
  end
  visit(self)
  return all
 end
 setmetatable(o,{__index=props,__newindex=function(self,k,v)
  if k=="Parent" then
   if props.Parent then table.remove(props.Parent.children,table.find(props.Parent.children,self))end
   props.Parent=v
   if v then table.insert(v.children,self)end
  else props[k]=v end
 end})
 o.Parent=parent
 return o
end
local Instance={new=function(k)return object(k,k,nil)end}
local script={Parent=path("world")}
local modules={}
local factories={}
local function require(ref)
 if not modules[ref.Name] then modules[ref.Name]=assert(factories[ref.Name],ref.Name)()end
 return modules[ref.Name]
end
modules.SocketVolumeRegistry={real_estate={}}
modules.HouseKeys={Has=function(player)return player.hasKey end}
`+Object.entries(paths).map(([name,p])=>"factories."+name+"=function()\n"+read(p)+"\nend\n").join('')+String.raw`
local H=require(path("HouseHingeService"))
local D=require(path("HouseDoorService"))
local Core=require(path("HouseHingeCollider"))
local R=require(path("HouseHingeRig"))
local doorKey=R.Door
local shutterKey="window_01_shutter_01_socket"
local function fixture(preOpened,oldVisual)
 local scene=object("Workspace","Workspace")
 local house=object("Model","House",scene)
 local assembly=object("Model","DoorAssembly",house)
 local skin=object("MeshPart","DoorSkin",assembly)
 local rig=object("Bone",doorKey,skin)
 local shutterSkin=object("MeshPart","ShutterSkin",house)
 local shutter=object("Bone",shutterKey,shutterSkin)
 local function box(name,key,collidable,owner,at)
  local part=object("Part",name,owner)
  part:SetAttribute(Core.Owner,key)
  part.CFrame=frame(at,0)
  part.CanCollide=collidable
  return part
 end
 skin.CanCollide=oldVisual==true
 if not oldVisual then Core.DisableVisual(skin)end
 Core.DisableVisual(shutterSkin)
 local solid=if not oldVisual then box("DoorBox",doorKey,true,assembly,1) else nil
 local nonsolid=box("DisabledDoorBox",doorKey,false,assembly,2)
 local shBox=box("ShutterBox",shutterKey,true,house,1)
 local wall=object("Part","Wall",house);wall.CanCollide=true
 if preOpened then house:SetAttribute(R.Attribute(doorKey),clock-3)end
 local anchors={[doorKey]=rig,[shutterKey]=shutter}
 H.Register(house,anchors)
 if oldVisual then
  solid=assembly:FindFirstChild("__Game1HingeCollider_DoorSkin_"..doorKey)
  assert(solid and skin.CanCollide==false and skin.CanQuery==false)
 end
 return house,solid,nonsolid,shBox,wall,assembly,skin,anchors
end
local function step(to)
 clock=to
 for f in pairs(table.clone(listeners)) do f(.05) end
end
local owner,visitor={hasKey=true},{hasKey=false}
local house,solid,nonsolid,shutter,wall,assembly,skin,anchors=fixture(false,false)
assert(D.Ready(house) and solid.CanCollide and not nonsolid.CanCollide and wall.CanCollide and not skin.CanCollide)
local query, touch, group=solid.CanQuery,solid.CanTouch,solid.CollisionGroup
assert(not D.Toggle(house,visitor) and solid.CanCollide)
assert(D.Toggle(house,owner) and not solid.CanCollide and not nonsolid.CanCollide)
assert(D.IsMoving(house) and assembly:GetAttribute("Game1DoorOpen")==true)
assert(not D.Toggle(house,owner))
step(101)
assert(not D.IsMoving(house) and not solid.CanCollide and not nonsolid.CanCollide and wall.CanCollide)
assert(solid.CFrame.angle>1 and solid.CanQuery==query and solid.CanTouch==touch and solid.CollisionGroup==group)
H.Cleanup(house)
H.Register(house,anchors)
assert(H.IsOpen(house,doorKey) and not solid.CanCollide and not nonsolid.CanCollide)
assert(D.Toggle(house,owner) and D.IsMoving(house) and not solid.CanCollide)
step(101.2)
assert(D.IsMoving(house) and not solid.CanCollide)
step(102)
assert(not D.IsMoving(house) and solid.CanCollide and not nonsolid.CanCollide and wall.CanCollide)
assert(solid.CFrame.angle==0 and not skin.CanCollide and not skin.CanQuery and not skin.CanTouch)
for _,timer in ipairs(timers)do timer()end
assert(solid.CanCollide and not nonsolid.CanCollide)
assert(H.Toggle(house,shutterKey) and not shutter.CanCollide)
step(103)
assert(shutter.CanCollide and H.IsOpen(house,shutterKey))
assert(H.Toggle(house,shutterKey) and shutter.CanCollide)
step(104)
assert(shutter.CanCollide and not H.IsOpen(house,shutterKey))
H.Cleanup(house)

local imported,legacy,legacyGhost,_,_,_,legacyMesh=fixture(true,true)
assert(H.IsOpen(imported,doorKey) and not legacy.CanCollide and not legacyGhost.CanCollide)
assert(D.Toggle(imported,owner) and not legacy.CanCollide)
step(105)
assert(legacy.CanCollide and not legacyGhost.CanCollide and not legacyMesh.CanCollide)
H.Cleanup(imported)
assert(next(listeners)==nil)
return true
`;
const vm=await LuauState.createAsync();
try {
 const call=vm.loadstring(source,'house-door-passage',true);
 try {assert.deepEqual(await call(),[true]);}
 catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(source.split('\n').slice(line-4,line+3).join('\n'));throw e;}
 console.log('PASS actual authored house door passage, key and moving guards, restoration, fallback/rebind, and unchanged shutters');
} finally {vm.destroy();}
