import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const read=p=>readFileSync(new URL('../../'+p,import.meta.url),'utf8');
const files={ArmorEquipService:'src/server/character/ArmorEquipService.luau',OwnedInventorySession:'src/server/inventory/OwnedInventorySession.luau',OwnershipKind:'src/shared/items/OwnershipKind.luau',ProfileInventoryState:'src/server/inventory/ProfileInventoryState.luau',ArmorSetRegistry:'src/shared/character/ArmorSetRegistry.luau',CharacterRegistry:'src/shared/character/CharacterRegistry.luau'};
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
const pre=`
local modules,cache={},{}
local function node(name) return {Name=name,WaitForChild=function(_,key)return node(key) end} end
local shared=setmetatable({WaitForChild=function(_,key)return node(key) end},{__index=function(_,k)return node(k) end})
local game={GetService=function()return {WaitForChild=function()return shared end} end}
local script={Parent=node("moduleFolder")};script.Parent.Parent=node("server")
local function require(n) if cache[n.Name]==nil then cache[n.Name]=assert(modules[n.Name],n.Name)() end return cache[n.Name] end
local Frame;local mt={__mul=function(a,b)return Frame(a.X+b.X) end};Frame=function(x)return setmetatable({X=x,ToObjectSpace=function(a,b)return Frame(b.X-a.X) end},mt)end
local function obj(name,kind,parent,slot,cf)
 local attrs={CharacterPartSlot=slot};local children={};local t={Name=name,CFrame=Frame(cf or 0),kind=kind,children=children}
 function t:IsA(k)return self.kind==k end
 function t:GetAttribute(k)return attrs[k] end
 function t:SetAttribute(k,v)attrs[k]=v end
 function t:GetChildren()local r={};for _,o in pairs(self.children) do if o.Parent==self and not o.dead then table.insert(r,o) end end return r end
 function t:GetDescendants()return self:GetChildren()end
 function t:FindFirstChild(k)for _,o in ipairs(self:GetChildren())do if o.Name==k then return o end end end
 function t:Clone()return obj(self.Name,self.kind,nil,slot,self.CFrame.X)end
 function t:Destroy()self.dead=true; self.Parent=nil end
 setmetatable(t,{__newindex=function(self,k,v) if k=="Parent" then rawset(self,"_parent",v);if v then table.insert(v.children,self)end else rawset(self,k,v)end end,__index=function(self,k)if k=="Parent" then return rawget(self,"_parent") end end})
 t.Parent=parent;return t
end
local failBuild,failSkin=false,false
modules.CharacterSpawnAssets=function()return {Build=function(recipe)
 if failBuild then return false,"failure" end
 local staged=obj("staged","Model");local rig=obj("ImportedRig","Model",staged);obj("rig_carrier","MeshPart",rig,nil,0)
 for slot,part in pairs(recipe.parts)do obj(part.id,"MeshPart",rig,slot,5)end
 return true,staged
end}end
modules.SkinnedMeshConnection=function()return {Connect=function(_,carrier,mesh)assert(carrier.Name=="rig_carrier");assert(mesh.CFrame.X==carrier.CFrame.X+5);if failSkin then error("failed bind")end end}end
local stats={}
modules.CharacterStatsService=function()return {SetModifierSource=function(c,k,v)stats[c]=v end,ClearModifierSource=function(c,k)stats[c]=nil end}end
modules.Balance=function()return {Armor=function(id)if id=="armor_009" then return {level=10,hp=70,damage=4,attackSpeedDelta=3,runSpeedDelta=2,critChance=1}end end,Grade={ForLevel=function()return "C",10 end}}end
`;
const body=`
local registry=require(node("ArmorSetRegistry"));local chars=require(node("CharacterRegistry"));local Armor=require(node("ArmorEquipService"));local Session=require(node("OwnedInventorySession"));local Profile=require(node("ProfileInventoryState"))
local weapon={kind="weapon",modelSlug="sword",balanceId="b"};local armor={kind="armor",modelSlug="solar_aegis",balanceId="armor_009"};local weaponId="00000000-0000-0000-0000-000000000001";local armorId="00000000-0000-0000-0000-000000000002"
local function character(id,level)
 local v=obj("character","Model",obj("world","Model"));v:SetAttribute("LifeState","Alive");v:SetAttribute("CharacterArchetype",id);v:SetAttribute("Level",level)
 local a;for _,row in ipairs(chars.archetypes)do if row.id==id then a=row.assembly end end
 v:SetAttribute("CharacterRigAssetId",tostring(a.rig.asset_id));local vis=obj("Visual","Model",v);local rig=obj("ImportedRig","Model",vis);local carrier=obj("rig_carrier","MeshPart",rig,nil,25)
 for slot,p in pairs(a.parts)do obj(p.id,"MeshPart",rig,slot,30) end
 return v,rig,carrier,a
end
local weapons={ResolveItem=function(item)return {weaponType="sword"} end,EquipItem=function(c,item) c:SetAttribute("EquippedWeaponSlug",item.modelSlug);c:SetAttribute("EquippedWeaponBalanceId",item.balanceId);return true end,Unequip=function(c)c:SetAttribute("EquippedWeaponSlug",nil)end}
local data={revision=1,items={{slot=1,itemId=1,quantity=1,instanceId=weaponId},{slot=2,itemId=2,quantity=1,instanceId=armorId}}}
local snap=assert(Session.Project(data,{Get=function(id)return if id==1 then weapon else armor end},weapons,30))
assert(snap.instances[armorId].view.equippable and snap.instances[armorId].view.kind=="armor")
local c,rig,core,base=character("human_male",20);assert(c:GetAttribute("EquippedArmorInstanceId")==nil and stats[c]==nil)
assert(Session.Use(c,weaponId,snap,weapons));assert(Session.Use(c,armorId,snap,weapons));assert(c:GetAttribute("EquippedItemInstanceId")==weaponId and c:GetAttribute("EquippedArmorInstanceId")==armorId)
assert(stats[c].MaxHP==70 and stats[c].Damage==4 and stats[c].CritChanceFlat==1)
assert(rig:FindFirstChild("rig_carrier")==core)
local function four()local n=0;for _,p in ipairs(rig:GetChildren())do if table.find({"upper","lower","gloves","boots"},p:GetAttribute("CharacterPartSlot"))then n+=1 end end;return n end
assert(four()==4);assert(Session.ClearExpected(c,weapons,armorId));assert(c:GetAttribute("EquippedItemInstanceId")==weaponId and c:GetAttribute("EquippedArmorInstanceId")==nil and stats[c]==nil and four()==4)
for _,slot in ipairs({"upper","lower","gloves","boots"})do assert(rig:FindFirstChild(base.parts[slot].id))end
failBuild=true;assert(not Session.Use(c,armorId,snap,weapons));assert(four()==4 and stats[c]==nil);failBuild=false
failSkin=true;assert(not Session.Use(c,armorId,snap,weapons));assert(four()==4 and stats[c]==nil);failSkin=false
local woman=character("human_female",20);assert(not Session.Use(woman,armorId,snap,weapons));assert(stats[woman]==nil)
local low=character("human_male",1);assert(not Session.Use(low,armorId,snap,weapons));assert(stats[low]==nil)
assert(Session.Use(c,armorId,snap,weapons));assert(Session.ClearExpected(c,weapons,weaponId));assert(c:GetAttribute("EquippedArmorInstanceId")==armorId and stats[c].MaxHP==70)
-- Whole armor uses the same slot and stats as modular equipment. Exercise both directions.
local full={kind="armor",modelSlug="void_test",balanceId="armor_009"}
registry.sets.void_test={archetypes={human_male={rig=base.rig,parts={armor={id="human_male_void_armor_01"}}}}}
local face=rig:FindFirstChild(base.parts.head.id)
assert(Armor.Apply(c,full,armorId));assert(four()==0 and rig:FindFirstChild("human_male_void_armor_01") and rig:FindFirstChild(base.parts.head.id)==face)
failSkin=true;assert(not Armor.Apply(c,armor,armorId));assert(rig:FindFirstChild("human_male_void_armor_01") and four()==0);failSkin=false
assert(Armor.Apply(c,armor,armorId));assert(four()==4 and not rig:FindFirstChild("human_male_void_armor_01"))
assert(Armor.Apply(c,full,armorId));assert(Armor.Apply(c,nil,nil));assert(four()==4 and not rig:FindFirstChild("human_male_void_armor_01") and stats[c]==nil)
local inv={Snapshot=function()return data.items end,Count=function()return 0 end,Restore=function()return true end};local record={};Profile.Capture(inv,{},record,1,weaponId,armorId);local ok,_,w,_,a=Profile.Prepare(inv,{},record,{},1);assert(ok and w==weaponId and a==armorId)
print("PASS: armor unique ownership, separate hand/armor identities, bind staging, atomic failure, level/gender gate, baseline restore, modifier source, profile persistence")
`;
try {const sources=Object.entries(files).map(([name,path])=>{const code=read(path);vm.loadstring(code,path,true);return 'modules.'+name+'=function()\n'+code+'\nend'});const run=vm.loadstring([pre,...sources,body].join('\n'),'armor runtime',true);await run()} finally {vm.destroy()}
