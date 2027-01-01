-- Execute actual state, inventory, spatial index, geometry and service with Roblox doubles.
table.freeze=function(t)return t end
table.clone=function(t)local r={} for k,v in pairs(t) do r[k]=v end return r end
math.clamp=function(x,a,b)return math.max(a,math.min(x,b))end
local State=dofile('src/server/gathering/GatheringState.luau')
local Stacks=dofile('src/server/inventory/ItemStackInventory.luau')
local Kind=dofile('src/shared/items/OwnershipKind.luau')
local Catalog={Get=function(id)if id==1 then return {slug='wood',kind='material',maxStack=5}end end}
local inv=Stacks.Create(Catalog,2,nil,Kind)
local a,b={UserId=1},{UserId=2}
local swap=Stacks.Create({Get=function(id)
 if id==1 or id==2 then return {kind='material',maxStack=5} end
end},1,nil,Kind)
assert(swap.Apply({[a]={take={},give={[1]=5}},[b]={take={},give={[2]=5}}}))
local committed,_,reason=swap.Apply({[a]={take={[1]=5},give={[2]=5}},[b]={take={[2]=4},give={[1]=5}}})
assert(not committed and reason=='inventory_full')
assert(swap.Snapshot(a)[1].itemId==1 and swap.Snapshot(b)[1].quantity==5)
assert(swap.Apply({[a]={take={[1]=5},give={[2]=5}},[b]={take={[2]=5},give={[1]=5}}}))
committed,_,reason=swap.Apply({[a]={take={[2]=6},give={[2]=6}}})
assert(not committed and swap.Snapshot(a)[1].quantity==5)
local node=State.Create(5,5)
local function grantTo(stock, id, awards)
 local changes={}
 for owner,quantity in pairs(awards) do changes[owner]={take={},give={[id]=quantity}} end
 return stock.Apply(changes)
end
local function grant(awards)return grantTo(inv,1,awards)end
local function active()return true end
assert(not node.Hit(a,0,active,grant))
assert(node.Hit(a,2,active,grant));assert(inv.Snapshot(a)[1].quantity==2)
assert(node.Hit(b,2,active,grant));assert(inv.Snapshot(b)[1].quantity==2)
local ok,depleted,progress=node.Hit(a,1,active,grant)
assert(ok and depleted and progress==5)
assert(inv.Snapshot(a)[1].quantity==3 and inv.Snapshot(b)[1].quantity==2)
assert(not node.Hit(b,1,active,grant))
node.Reset(); assert(node.Hit(b,1,active,grant));assert(inv.Snapshot(b)[1].quantity==3)
-- A full hitter cannot consume progress or prevent a different player harvesting.
assert(grant({[a]=7}))
assert(not grant({[a]=1,[b]=2}));assert(inv.Snapshot(b)[1].quantity==3)
local busy=State.Create(2,2); assert(busy.Hit(b,1,active,grant));assert(not busy.Hit(a,1,active,grant))
inv.Remove(a); local o,d,p=busy.Hit(a,1,active,grant); assert(o and d and p==2)
assert(inv.Snapshot(a)[1].quantity==1 and inv.Snapshot(b)[1].quantity==4)
-- Exhaustive integer allocation across uneven yields and power, including overkill.
for hp=1,20 do for reward=1,20 do for power=1,7 do
 local n=State.Create(hp,reward);local awarded,consumed=0,0
 repeat
  local owner=consumed%2==0 and a or b
  local accepted,done,after=n.Hit(owner,power,active,function(awards)
    assert(awards[owner]>0);awarded=awarded+awards[owner];return true
  end)
  assert(accepted and after==math.min(consumed+power,hp))
  consumed=after;assert(awarded==math.floor(consumed*reward/hp));assert(done==(consumed==hp))
 until consumed==hp
 assert(awarded==reward and not n.Hit(a,power,active,function()error('duplicate')end))
end end end
local sparse=State.Create(4,1);local calls=0
assert(not sparse.Hit(a,1,function()return false end,grant))
for i=1,3 do assert(sparse.Hit(a,1,active,function()error('zero reward')end)) end
assert(not sparse.Hit(b,1,active,function()calls=calls+1;return false end))
local accepted,done,after=sparse.Hit(a,1,active,function(awards)assert(awards[a]==1);calls=calls+1;return true end)
assert(accepted and done and after==4 and calls==2)
print('actual shared progress, incremental fixed yield, overkill, capacity and reset PASS')
local V={};V.__index=function(t,k) if k=='Magnitude' then return math.sqrt(t.X^2+t.Y^2+t.Z^2) elseif k=='Unit' then return t*(1/t.Magnitude)end end
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end;V.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end;V.__mul=function(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
Vector3={new=v,yAxis=v(0,1,0)};typeof=function(t)return getmetatable(t)==V and 'Vector3' or type(t)end
local C={}; C.__index=C
local function cf(x,y,z,r)
 local p=type(x)=='table' and x or v(x,y,z)
 return setmetatable({Position=p,angle=r or 0,RightVector=v(math.cos(r or 0),0,-math.sin(r or 0)),UpVector=v(0,1,0),LookVector=v(-math.sin(r or 0),0,-math.cos(r or 0))},C)
end
C.__mul=function(a,b)return cf(a.Position+b.Position)end
function C:VectorToWorldSpace(p)local c,s=math.cos(self.angle),math.sin(self.angle);return v(c*p.X+s*p.Z,p.Y,-s*p.X+c*p.Z)end
function C:PointToWorldSpace(p)return self.Position+self:VectorToWorldSpace(p) end
function C:VectorToObjectSpace(p)local c,s=math.cos(self.angle),math.sin(self.angle);return v(c*p.X-s*p.Z,p.Y,s*p.X+c*p.Z)end
function C:PointToObjectSpace(p)return self:VectorToObjectSpace(p-self.Position)end
CFrame={new=cf,fromAxisAngle=function(_,r)return cf(0,0,0,r)end}
-- Execute the actual shared sector module in Lua: remove only Luau type annotations.
local V2={};V2.__index=function(t,k)
 if k=='Magnitude' then return math.sqrt(t.X^2+t.Y^2) end
 if k=='Unit' then return t*(1/t.Magnitude) end
 if k=='Dot' then return function(a,b)return a.X*b.X+a.Y*b.Y end end
end
local function v2(x,y)return setmetatable({X=x,Y=y},V2)end
V2.__add=function(a,b)return v2(a.X+b.X,a.Y+b.Y)end
V2.__sub=function(a,b)return v2(a.X-b.X,a.Y-b.Y)end
V2.__mul=function(a,b)return v2(a.X*b,a.Y*b)end
Vector2={new=v2}
local function typedModule(path)
 local f=assert(io.open(path));local source=f:read('*a');f:close()
 source=source:gsub(': %(%{Vector2%}, number, number%)',''):gsub(': %(number, number%)','')
 source=source:gsub(': %{Vector2%}',''):gsub(': %{any%}','')
 for _,kind in ipairs({'Vector2','Vector3','CFrame','BasePart','Model','RaycastParams','number','boolean'}) do
  source=source:gsub(': '..kind..'%??','')
 end
 return assert(load(source,'@'..path))()
end
local Arc=typedModule('src/shared/combat/MeleeArcGeometry.luau')
-- Tiny box between the old five sampled rays, but inside the continuous sector.
local angle=math.rad(13.5)
assert(Arc.Contact(cf(8*math.sin(angle),2,-8*math.cos(angle)),v(.2,1,.2),v(0,2,0),v(0,0,-1),9,108,0,4))
assert(not Arc.Contact(cf(0,30,-5),v(6,10,6),v(0,2,0),v(0,0,-1),9,108,0,4))
assert(Arc.Contact(cf(0,5,-11,math.rad(45)),v(6,10,6),v(0,2,0),v(0,0,-1),9,108,0,4))
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
local function attrs(t)
 t.attributes={};function t:SetAttribute(k,val)self.attributes[k]=val end;function t:GetAttribute(k)return self.attributes[k]end;return t
end
local function tree(name,x,z)
 local mesh={CFrame=cf(x,5,z),Size=v(6,10,6),Parent=true,Transparency=0,CanCollide=false,CanTouch=false,CanQuery=true,Material='Wood',IsA=function(_,c)return c=='MeshPart' or c=='BasePart'end}
 local model=attrs({Parent=true,mesh=mesh});function model:FindFirstChild(k)return k=='christmas_tree_03' and mesh end
 function model:GetPivot()return mesh.CFrame end;function model:PivotTo(p)mesh.CFrame=p end;function model:GetFullName()return name end;function model:GetBoundingBox()error('must not include technical parts')end;function model:GetDescendants()return {mesh}end
 return model
end
local target=tree('allowed',0,0);local other=tree('other',10,0);local disabled=tree('disabled',20,0);disabled:SetAttribute('Game1GatheringDisabled',true)
local Players={};local workspace={blocked=false};function workspace:Raycast(_,_,params)assert(params.RespectCanCollide and #params.FilterDescendantsInstances==1);if self.blocked then return {Instance={IsDescendantOf=function()return false end}} end end
local observation; local Environment={Observe=function(fn)observation=fn;fn(target,{slug='christmas_tree_03'});fn(other,{slug='other'});fn(disabled,{slug='christmas_tree_03'})end}
local rewards=Stacks.Create(Catalog,4);local audio,impacts=0,0
local falls={}
local Fall={Begin=function(model,mesh,away,finished)
 assert(model==target and mesh==target.mesh and math.abs(away.Z+1)<1e-8 and away.X==0)
 local record={finished=finished};falls[#falls+1]=record
 return function()record.cancelled=true end
end}
local testProfile=table.clone(dofile('src/shared/gathering/GatheringProfile.luau'))
for k,value in pairs({ResourceHP=5,RewardQuantity=5,RespawnSeconds=60,ImpactDegrees=5}) do testProfile[k]=value end
local Shared=folder{combat=folder{MeleeArcGeometry=Arc},gathering=folder{GatheringProfile=testProfile},balance=folder{Balance={Weapon=function(id)if id=='axe' then return {type='axe',gatheringPower=1}end end}},items=folder{ItemCatalog=Catalog},world=folder{SpatialEnvelopeGrid=dofile('src/shared/world/SpatialEnvelopeGrid.luau'),SocketVolumeGeometry=dofile('src/shared/world/SocketVolumeGeometry.luau')}}
local RS=folder{Game1Shared=Shared};game={GetService=function(_,k)return ({Players=Players,ReplicatedStorage=RS,Workspace=workspace})[k] end}
script={Parent=folder{OreGatheringService={Start=function()end,TryHit=function()return false end},GatheringState=State,TreeFallPresentation=Fall,Parent=folder{world=folder{EnvironmentAssetService=Environment,LandscapeSwayService={GatheringImpact=function(model)assert(model==target);impacts=impacts+1 end}},inventory=folder{ItemInventoryService={GrantBatch=function(id,awards)return grantTo(rewards,id,awards)end}},audio=folder{CombatContactEvents={World=function()audio=audio+1 end}}}}}
require=function(t)return t end;RaycastParams={new=function()return {}end};Enum={RaycastFilterType={Exclude='exclude'}}
local serviceScript=script
script={Parent=folder{EntityHitboxService={},Parent=folder{dev=folder{GameplayTestIsolation={}}}}}
local query=typedModule('src/server/combat/MeleeTargetQuery.luau')
script=serviceScript;script.Parent.Parent.combat=folder{MeleeTargetQuery=query}
local timers={};task={delay=function(seconds,fn)assert(seconds==60);local t={fn=fn};table.insert(timers,t);return t end,cancel=function(t)t.cancelled=true end}
local S=dofile('src/server/gathering/GatheringService.luau');S.Start();S.Start()
local char=attrs({});local player=attrs({Character=char,Parent=Players,UserId=1});local root={Position=v(0,2,10),Size=v(2,3,2)};local dir=v(0,0,-1)
local function hit(reach,arc)return S.TryHit(player,char,root,reach or 9,arc or 108,0.5,dir)end
char:SetAttribute('EquippedWeaponType','sword');char:SetAttribute('EquippedWeaponBalanceId','axe');assert(not hit())
char:SetAttribute('EquippedWeaponType','axe');char:SetAttribute('EquippedWeaponBalanceId','sword');assert(not hit())
char:SetAttribute('EquippedWeaponBalanceId','axe');root.Position=v(0,2,13);assert(not hit())
root.Position=v(0,2,10);assert(not hit(6));root.Position=v(0,30,10);assert(not hit())
root.Position=v(10,2,4);assert(not hit(4));root.Position=v(20,2,4);assert(not hit())
root.Position=v(0,2,10);workspace.blocked=true;assert(not hit());workspace.blocked=false
dir=v(0,0,1);assert(not hit());dir=v(0,0,-1)
-- Execute the real attack dispatch against the actual GatheringService and
-- inventory state while mocking an accepted combat victim. Both branches use
-- the same arc; duplicate checkpoints cannot debit the resource twice.
local f=assert(io.open('src/server/combat/AttackService.luau'));local attackSource=f:read('*a');f:close()
local body=assert(attackSource:match('local function applyMeleeArc%b(): boolean\r?\n(.-)\r?\nend\r?\n\r?\nlocal function scheduleMeleeArc'))
char:SetAttribute('LifeState','Alive');char:SetAttribute('AttackRadius',7);char:SetAttribute('MeleeArcAngle',108)
root.CFrame=cf(root.Position)
local session={serial=1,character=char,clientAttackId=1,weaponType='axe'}
local combatHits,marked=0,0
local attackEnv=setmetatable({
 Config={Range=7,MaxAimDistance=420,MeleeDefaultArcAngle=108,MeleeVerticalPadding=.5},
 AttackSessionStore={Get=function()return session end,MarkDamage=function()marked=marked+1 end},
 SwimmingContact={IsSwimming=function()return false end},
 MeleeMovingFacing={Resolve=function()return dir end},WeaponBounceConfig={Enabled=false},
 AttackDamageResolver={Apply=function(q)assert(q.attackRange==7 and q.arcAngleDegrees==108 and q.facingDirection==dir);combatHits=combatHits+1;return 1,nil,1 end},
 GatheringService=S,ContactAudio={HasWorld=function()return true end,World=function()error('duplicate generic impact')end},
 MeleeEnvironmentContact={Query=function()error('unnecessary generic impact ray')end},
},{__index=_G})
local apply=assert(load('return function(player, character, root, serial, clientAttackId, clipId, elapsed, baseDamage)\n'..body..'\nend','melee','t',attackEnv))()
assert(not apply(player,char,root,1,1,'clip',.2,10))
assert(combatHits==1 and marked==1 and session.gatheringContact and target:GetAttribute('Game1GatheringHP')==4 and rewards.Snapshot(player)[1].quantity==1 and audio==1)
-- Model a subsequent valid checkpoint within the same attack session.
assert(not apply(player,char,root,1,1,'clip',.3,10))
assert(combatHits==2 and target:GetAttribute('Game1GatheringHP')==4 and rewards.Snapshot(player)[1].quantity==1 and audio==1)
for i=2,5 do assert(hit(7));assert(target:GetAttribute('Game1GatheringHP')==5-i);assert(rewards.Snapshot(player)[1].quantity==i)end
assert(target.mesh.Transparency==0 and not target.mesh.CanQuery and target:GetAttribute('Game1GatheringDepleted'));assert(#timers==0 and #falls==1 and audio==5 and impacts==4)
assert(not hit());target.mesh.CFrame=cf(0,-5,0);falls[1].finished();assert(target.mesh.Transparency==1 and #timers==1)
assert(not hit() and rewards.Snapshot(player)[1].quantity==5)
timers[1].fn();assert(target.mesh.Transparency==0 and target.mesh.CanQuery and not target.mesh.CanCollide and target.mesh.CFrame.Position.Y==5);assert(hit());assert(target:GetAttribute('Game1GatheringHP')==4 and rewards.Snapshot(player)[2].quantity==1)
for i=1,4 do assert(hit()) end
assert(#falls==2 and #timers==1);observation(target,nil);assert(falls[2].cancelled and target.mesh.CanQuery and target.mesh.Transparency==0 and not hit())
print('actual service: full mesh, weapon range/continuous arc/height/occlusion, reward, fall, hide, respawn, unregister PASS')

-- End-to-end receipt routing through the actual owner-only inventory event and
-- client feedback handler; fake only Roblox networking and UI presentation.
local callbacks,receipts,notices={},{},{}
local remote={IsA=function(_,kind)return kind=='RemoteEvent'end,OnClientEvent={Connect=function(_,fn)table.insert(callbacks,fn)end}}
function remote:FireClient(owner,payload)
 assert(owner==player,'reward delivered to a different owner')
 for _,fn in ipairs(callbacks) do fn(payload) end
end
local remotes=folder{ItemInventoryChanged=remote}
function remotes:FindFirstChild(name)return self[name]end
RS.Game1Remotes=remotes
function RS:FindFirstChild(name)return self[name]end
Players.PlayerRemoving={Connect=function()end}
Catalog.Get=function(id)if id==1 then return {slug='wood',kind='material',maxStack=5,name='Wood',iconKey='wood'}end end
Shared.inventory=folder{DevInventoryConfig={InventorySlots=6,StarterTypes={1,2,3,4,5}}}
local carryCounts={}
script={Parent=folder{ItemStackInventory=Stacks,WoodCarryService={Start=function()end,SetCount=function(owner,count)assert(owner==player);carryCounts[#carryCounts+1]=count end}}}
script.Parent.Parent=folder{world=folder{HouseKeys={Snapshot=function() return {} end}}}
remotes.GetItemInventory={IsA=function(_,kind)return kind=='RemoteFunction'end}
local originalTypeof=typeof
typeof=function(value)if value==player then return 'Instance' end return originalTypeof(value)end
function player:IsA(kind)return kind=='Player'end
local Inventory=dofile('src/server/inventory/ItemInventoryService.luau');Inventory.Start()
script={Parent=folder{Parent=folder{world=folder{FloatingResourceFeedback={Show=function(items)table.insert(receipts,items[1])end,Notice=function(msg)table.insert(notices,msg)end}}}}}
local Feedback=dofile('src/client/inventory/ItemInventoryFeedback.luau');Feedback.Start()
local receiptNode=State.Create(5,5)
local function grantReceipt(awards)return Inventory.GrantBatch(1,awards)end
for i=1,5 do
 assert(receiptNode.Hit(player,1,active,grantReceipt))
 assert(#receipts==i and receipts[i].amount==1 and receipts[i].label=='Wood' and receipts[i].icon=='wood')
 assert(Inventory.Snapshot(player)[1].quantity==i and carryCounts[i]==i)
end
receiptNode.Reset();assert(not receiptNode.Hit(player,1,active,grantReceipt))
assert(#receipts==5 and #notices==1 and notices[1]=='Inventory full' and #carryCounts==5)
print('actual owner-only inventory event -> client Wood receipt on every accepted reward PASS')
