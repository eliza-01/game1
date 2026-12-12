-- Execute actual state, inventory, spatial index, geometry and service with Roblox doubles.
table.freeze=function(t)return t end
table.clone=function(t)local r={} for k,v in pairs(t) do r[k]=v end return r end
math.clamp=function(x,a,b)return math.max(a,math.min(x,b))end
local State=dofile('src/server/gathering/GatheringState.luau')
local Stacks=dofile('src/server/inventory/ItemStackInventory.luau')
local Catalog={Get=function(id)if id==1 then return {slug='wood',kind='material',maxStack=5}end end}
local inv=Stacks.Create(Catalog,2)
local a,b={UserId=1},{UserId=2}
local node=State.Create(5,5)
local function grant(awards)return inv.GrantBatch(1,awards)end
local function active()return true end
assert(not node.Hit(a,0,active,grant))
assert(node.Hit(a,2,active,grant));assert(node.Hit(b,2,active,grant))
assert(#inv.Snapshot(a)==0)
local ok,depleted,progress=node.Hit(a,1,active,grant)
assert(ok and depleted and progress==5)
assert(inv.Snapshot(a)[1].quantity==3 and inv.Snapshot(b)[1].quantity==2)
assert(not node.Hit(b,1,active,grant))
node.Reset(); assert(node.Hit(b,1,active,grant))
-- Plan all recipients before mutating any owner; failed final hit can be retried.
assert(inv.GrantBatch(1,{[a]=7}))
assert(not inv.GrantBatch(1,{[a]=1,[b]=2}));assert(inv.Snapshot(b)[1].quantity==2)
local busy=State.Create(2,2); assert(busy.Hit(b,1,active,grant));assert(not busy.Hit(a,1,active,grant))
inv.Remove(a); local o,d,p=busy.Hit(a,1,active,grant); assert(o and d and p==2)
assert(inv.Snapshot(a)[1].quantity==1 and inv.Snapshot(b)[1].quantity==3)
print('actual shared progress, atomic loot, stacking / capacity PASS')
local V={};V.__index=function(t,k) if k=='Magnitude' then return math.sqrt(t.X^2+t.Y^2+t.Z^2) elseif k=='Unit' then return t*(1/t.Magnitude)end end
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end;V.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end;V.__mul=function(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
Vector3={new=v,yAxis=v(0,1,0)};typeof=function(t)return getmetatable(t)==V and 'Vector3' or type(t)end
local C={}; C.__index=C
local function cf(x,y,z,r)
 local p=type(x)=='table' and x or v(x,y,z)
 return setmetatable({Position=p,angle=r or 0,RightVector=v(1,0,0),UpVector=v(0,1,0),LookVector=v(0,0,-1)},C)
end
C.__mul=function(a,b)return cf(a.Position+b.Position)end
function C:VectorToWorldSpace(p)local c,s=math.cos(self.angle),math.sin(self.angle);return v(c*p.X+s*p.Z,p.Y,-s*p.X+c*p.Z)end
function C:VectorToObjectSpace(p)return p end
function C:PointToObjectSpace(p)return p-self.Position end
CFrame={new=cf,fromAxisAngle=function(_,r)return cf(0,0,0,r)end}
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
local function attrs(t)
 t.attributes={};function t:SetAttribute(k,val)self.attributes[k]=val end;function t:GetAttribute(k)return self.attributes[k]end;return t
end
local function tree(name,x,z)
 local mesh={Parent=true,Transparency=0,CanCollide=false,CanTouch=false,CanQuery=true,Material='Wood',IsA=function(_,c)return c=='MeshPart' or c=='BasePart'end}
 local model=attrs({Parent=true,mesh=mesh});function model:FindFirstChild(k)return k=='christmas_tree_03' and mesh end
 function model:GetFullName()return name end;function model:GetBoundingBox()return cf(x,5,z),v(6,10,6)end;function model:GetDescendants()return {mesh}end
 return model
end
local target=tree('allowed',0,0);local other=tree('other',10,0);local disabled=tree('disabled',20,0);disabled:SetAttribute('Game1GatheringDisabled',true)
local Players={};local workspace={blocked=false};function workspace:Raycast()if self.blocked then return {} end end
local observation; local Environment={Observe=function(fn)observation=fn;fn(target,{slug='christmas_tree_03'});fn(other,{slug='other'});fn(disabled,{slug='christmas_tree_03'})end}
local rewards=Stacks.Create(Catalog,4);local audio=0
local Shared=folder{gathering=folder{GatheringProfile=dofile('src/shared/gathering/GatheringProfile.luau')},balance=folder{Balance={Weapon=function(id)if id=='axe' then return {type='axe',gatheringPower=1}end end}},items=folder{ItemCatalog=Catalog},world=folder{SpatialEnvelopeGrid=dofile('src/shared/world/SpatialEnvelopeGrid.luau'),SocketVolumeGeometry=dofile('src/shared/world/SocketVolumeGeometry.luau')}}
local RS=folder{Game1Shared=Shared};game={GetService=function(_,k)return ({Players=Players,ReplicatedStorage=RS,Workspace=workspace})[k] end}
script={Parent=folder{GatheringState=State,Parent=folder{world=folder{EnvironmentAssetService=Environment},inventory=folder{ItemInventoryService={GrantBatch=function(id,awards)return rewards.GrantBatch(id,awards)end}},audio=folder{CombatContactEvents={World=function()audio=audio+1 end}}}}}
require=function(t)return t end;RaycastParams={new=function()return {}end};Enum={RaycastFilterType={Exclude='exclude'}}
local timers={};task={delay=function(seconds,fn)assert(seconds==60);local t={fn=fn};table.insert(timers,t);return t end,cancel=function(t)t.cancelled=true end}
local S=dofile('src/server/gathering/GatheringService.luau');S.Start();S.Start()
local char=attrs({});local player=attrs({Character=char,Parent=Players,UserId=1});local root={Position=v(0,2,3)};local dir=v(0,0,-1)
local function hit()return S.TryHit(player,char,root,9,108,dir)end
char:SetAttribute('EquippedWeaponType','sword');char:SetAttribute('EquippedWeaponBalanceId','axe');assert(not hit())
char:SetAttribute('EquippedWeaponType','axe');char:SetAttribute('EquippedWeaponBalanceId','sword');assert(not hit())
char:SetAttribute('EquippedWeaponBalanceId','axe');root.Position=v(0,2,7);assert(not hit())
root.Position=v(10,2,3);assert(not hit());root.Position=v(20,2,3);assert(not hit())
root.Position=v(0,2,3);workspace.blocked=true;assert(not hit());workspace.blocked=false
dir=v(0,0,1);assert(not hit());dir=v(0,0,-1)
for i=1,5 do assert(hit());assert(target:GetAttribute('Game1GatheringProgress')==i)end
assert(target.mesh.Transparency==1 and not target.mesh.CanQuery and target:GetAttribute('Game1GatheringDepleted'));assert(#timers==1 and audio==5)
assert(not hit() and rewards.Snapshot(player)[1].quantity==5)
timers[1].fn();assert(target.mesh.Transparency==0 and target.mesh.CanQuery and not target.mesh.CanCollide);assert(hit());assert(target:GetAttribute('Game1GatheringProgress')==1)
observation(target,nil);assert(not hit())
print('actual service: whitelist, axe only, range/arc/occlusion, reward, hide, respawn, unregister PASS')
