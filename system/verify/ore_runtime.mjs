import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const read=p=>readFileSync(new URL('../../'+p,import.meta.url),'utf8');
const service=read('src/server/gathering/OreGatheringService.luau');
const state=read('src/server/gathering/GatheringState.luau');
const profile=read('src/shared/gathering/OreProfile.luau');
const visual=read('src/client/world/OreImpactVisual.luau');
const test=String.raw`
local V={}
V.__index=function(t,k)
 if k=='Magnitude' then return math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z) end
 if k=='Unit' then return t*(1/t.Magnitude) end
 return V[k]
end
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
V.__sub=function(a,b)return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
V.__mul=function(a,b)return vec(a.X*b,a.Y*b,a.Z*b)end
function V:Dot(b)return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
local Vector3={new=vec}
local function attrs(t)
 t.attributes={};function t:SetAttribute(k,v)self.attributes[k]=v end;function t:GetAttribute(k)return self.attributes[k]end
 return t
end
local function signal() return {Connect=function(_,f)return {Disconnect=function()end} end} end
local workspace={}
local model=attrs({Parent=true,AncestryChanged=signal()})
model:SetAttribute('Game1CrystalOreDeposit',true);model:SetAttribute('OreVisualColor','Violet')
function model:IsA(c)return c=='Model'end;function model:IsDescendantOf(o)return o==workspace end
function model:GetAttributeChangedSignal()return signal()end;function model:GetFullName()return 'deposit'end
local rock={Parent=true,CanQuery=true,CanCollide=true,CanTouch=true,Transparency=0,Position=vec(0,1,-2),CFrame={},Size=vec(2,2,2)}
function rock:IsA(c)return c=='BasePart'end;function rock:IsDescendantOf(o)return o==model end
local crystal={Parent=true,CanQuery=false,CanCollide=false,CanTouch=false,Transparency=0}
function crystal:IsA(c)return c=='BasePart'end
function model:GetDescendants()return {rock,crystal}end
local blocked=false
function workspace:Raycast(origin,displacement,params)if blocked then return nil end return {Instance=rock,Position=vec(0,1,-2)}end
local indexEntries={};local index={count=0}
function index:SetBounds(entry) if not indexEntries[entry] then self.count+=1 end;indexEntries[entry]=true end
function index:Remove(entry)if indexEntries[entry] then indexEntries[entry]=nil;self.count-=1 end end
function index:QueryRadius()return indexEntries end
local added,removed
local cs={GetInstanceAddedSignal=function()return {Connect=function(_,f)added=f end}end,GetInstanceRemovedSignal=function()return {Connect=function(_,f)removed=f end}end,GetTagged=function()return {model}end}
local Players={};local char=attrs({});local player=attrs({Character=char,Parent=Players})
local root={Position=vec(0,1,0),Size=vec(2,3,2)}
local balance,normal,crystals,fx,sound=0,0,0,0,0;local deny=false
local roll=10;local Random={new=function()return {NextNumber=function()return roll end}end}
local inventory={GrantBatch=function(id,awards)assert((id==105 or id==3) and awards[player]==1);if deny then return false end;balance+=1;if id==3 then normal+=1 else crystals+=1 end;return true end}
local audio={Ore=function(position)assert(position.Z==-2);sound+=1 end}
local sway={OreImpact=function(position,color,back)assert(color=='Violet' and back.Z==1 and back.Y==0);fx+=1 end}
local timer;local task={delay=function(sec,f)assert(sec==10);timer=f;return f end,cancel=function()timer=nil end}
local RaycastParams={new=function()return {}end};local Enum={RaycastFilterType={Exclude='exclude'}}
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
local Profile=table.clone((function() PROFILE end)())
local State=(function() STATE end)()
local Shared=folder{world=folder{SpatialEnvelopeGrid={new=function()return index end},SocketVolumeGeometry={BoundsXZ=function()return 0,0,3,3 end}},gathering=folder{OreProfile=Profile},items=folder{ItemCatalog={GetBySlug=function(k)assert(k=='crystal_ore' or k=='iron_ore');return {id=if k=='crystal_ore' then 105 else 3,kind='material'}end}},combat=folder{MeleeArcGeometry={Contact=function()return rock.Position end}}}
local RS=folder{Game1Shared=Shared}
local game={GetService=function(_,k)return ({CollectionService=cs,ReplicatedStorage=RS,Players=Players})[k] end}
local script={Parent=folder{GatheringState=State,Parent={inventory=folder{ItemInventoryService=inventory},combat=folder{MeleeTargetQuery={Height=function()return 0,3 end}},world=folder{LandscapeSwayService=sway},audio=folder{CombatContactEvents=audio}}}}
local require=function(t)return t end
local S=(function() SERVICE end)();S.Start();S.Start();assert(index.count==1)
local function hit()return S.TryHit(player,char,root,5,120,.5,vec(0,0,-1))end
char:SetAttribute('EquippedWeaponType','axe');assert(not hit());char:SetAttribute('EquippedWeaponType','')
char:SetAttribute('EquippedWeaponBalanceId','axe');assert(not hit());char:SetAttribute('EquippedWeaponBalanceId','')
blocked=true;assert(not hit());blocked=false;deny=true;assert(not hit() and model:GetAttribute('Game1GatheringHP')==5);deny=false
for i=1,5 do roll=if i==2 then 90 else 10;assert(hit());assert(balance==i and fx==i and sound==i and model:GetAttribute('Game1GatheringHP')==5-i)end
assert(normal==4 and crystals==1)
assert(model:GetAttribute('Game1GatheringDepleted') and rock.Transparency==1 and crystal.Transparency==1 and index.count==0 and not hit());timer()
assert(rock.Transparency==0 and rock.CanQuery and crystal.Transparency==0 and not crystal.CanQuery and index.count==1)
Profile.NormalOreChance=70;Profile.CrystalOreChance=20
roll=95;assert(hit() and balance==5 and fx==6 and sound==6 and model:GetAttribute('Game1GatheringHP')==4)
roll=89;assert(hit() and balance==6 and crystals==2)
roll=0;assert(hit() and balance==7 and normal==5)
removed(model);assert(index.count==0 and not hit());print('Ore: exclusive normal/crystal/no-loot rolls, hands only, obstruction, atomic grant, directed shards and audio once, whole deposit respawn PASS')
`.replace('PROFILE',profile).replace('STATE',state).replace('SERVICE',service);
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
await vm.loadstring(test,'ore_runtime',true)();vm.loadstring(visual,'ore_visual',true);vm.destroy();
