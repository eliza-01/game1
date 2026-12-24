import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const modules = {Balance:'src/shared/balance/Balance.luau', WeaponEquipService:'src/server/weapon/WeaponEquipService.luau',
  HeldEquipmentPolicy:'src/shared/weapon/HeldEquipmentPolicy.luau', OwnershipKind:'src/shared/items/OwnershipKind.luau', OwnedInventorySession:'src/server/inventory/OwnedInventorySession.luau'};
const vm = await LuauState.createAsync();
try {
  const script = [
`local seen,mounts,mods={}, {}, {}
local function obj(kind,name)
 local attrs={}
 local o={Name=name}
 function o:IsA(k) return kind==k end
 function o:GetFullName() return name end
 function o:WaitForChild(k) return obj("Folder",k) end
 function o:FindFirstChild(k) return self[k] end
 function o:GetAttribute(k) return attrs[k] end
 function o:SetAttribute(k,v) attrs[k]=v end
 function o:Destroy() self.removed=true end
 return o
end
local function model(name, geometry)
 local o=obj("Model",name)
 if geometry then o.PrimaryPart=obj("BasePart","gripPart") end
 function o:GetDescendants() return if self.PrimaryPart then {self.PrimaryPart} else {} end
 function o:FindFirstChildWhichIsA() return self.PrimaryPart end
 function o:GetPivot() return {Position={}} end
 function o:Clone()
   local copy=model(name,geometry)
   if self.PrimaryPart and self.PrimaryPart.runtimeGrip then copy.PrimaryPart.runtimeGrip=obj("Attachment","Game1WeaponGrip") end
   return copy
 end
 function o:FindFirstChild(key) return if key=="Game1WeaponGrip" and self.PrimaryPart then self.PrimaryPart.runtimeGrip else self[key] end
 return o
end
local function stats(id,kind,dmg)
 return {id=id,type=kind,level=1,price=0,rarity="common",radius=7,arc=108,damage=dmg,attackSpeedDelta=0,critChance=5}
end
local sw,ax,du=stats("weapon_001","sword",12),stats("weapon_035","axe",19),stats("dual","dualswords",22)
local bow,big=stats("bow","bow",22),stats("big","bigsword",24)
ax.rarity="uncommon"
local dualReady=false
local visual={slug="hammer",weaponType="sword",rarity="hero",serverStoragePath="ServerStorage.weapons.hammer",modelAssetId="123",status="PUBLISHED"}
local empty=table.clone(visual); empty.serverStoragePath="ServerStorage.weapons.empty"
local absent=table.clone(visual); absent.serverStoragePath="ServerStorage.weapons.absent"
local storage=obj("Folder","ServerStorage");storage.weapons=obj("Folder","weapons")
storage.weapons.hammer=model("hammer",true);storage.weapons.empty=model("empty",false)
local game={GetService=function(_,key) return if key=="ServerStorage" then storage else obj("Folder",key) end}
local script={Parent=obj("Folder","parent")};script.Parent.Parent=obj("Folder","root")
local packages={}
local noBone=false
local cache={
 BalanceRegistry={rules={critChance=5,upgradePercent=6.67,maxUpgrade=10},test={},monsters={},skills={},armor={},
  monsterModels={},monsterRarityCurve={maxEffectiveLevel=70},weaponBindings={hammer=sw.id},levels={{level=1}},weapons={sw,ax,du,bow,big}},
 WeaponRegistry={weapons={hammer=visual,empty=empty,absent=absent}},
 ToolProfiles={Get=function(id) if id=="tool_fishing_rod_newbie" then return {id=id,type="fishing_rod",level=1,requiredLevel=1,grade="D"} elseif id=="tool_fishing_rod_s" then return {id=id,type="fishing_rod",level=50,requiredLevel=50,grade="S"} end end},
 EquipmentGrade={ForLevel=function()return "-",1 end},
 AttackConfig={Range=5,MaxAimDistance=35,MeleeDefaultArcAngle=108}, GameplayTestAnimationPolicy={IsMaleTest=function()return false end},
 CharacterAnimationRegistry={profiles={fixture={family="test"}},shared={}},
 CharacterAnimationVariantMerge={Rows=function()return if dualReady then {{clipId="test"}} else {} end},
 AttackTimelineConfig={ResolveCharacterRuntime=function()return true end},MeleeHitPlan={Resolve=function()return true end},
 WeaponAttackMovement={Resolve=function(kind) return {animationSet="profile:"..kind,locomotionMode="Run",runSpeedMultiplier=1} end},
 CharacterStatsService={ApplyModifiers=function(p,m) mods[p]=m end},
 EquipmentAudioState={Commit=function(p,kind,slug) seen[p]={kind,slug} end},
 BoneModelMount={CreateGrip=function(reference,name) local g=obj("Attachment",name);g.Parent=reference;reference.runtimeGrip=g;return g end},
 RigidEquipmentMount={FindBone=function(p,name) if not noBone then return obj("Bone",name) end end,
   Attach=function(item,grip,bone) table.insert(mounts,bone.Name) end}}
local function require(ref) if not cache[ref.Name] then cache[ref.Name]=assert(packages[ref.Name],ref.Name)() end; return cache[ref.Name] end`,
  ...Object.entries(modules).map(([name,path])=>'packages.'+name+'=function()\n'+readFileSync(new URL(path,root),'utf8')+'\nend'),
`local equip=require({Name="WeaponEquipService"})
local Session=require({Name="OwnedInventorySession"})
local item={id=41,slug="fixture_pickaxe",kind="tool",subtype="equipment",modelSlug="hammer",balanceId=ax.id,maxStack=1}
local row, template=equip.ResolveItem(item)
assert(row and template and row.visualType=="sword" and row.weaponType=="axe" and row.balanceId==ax.id)
assert(visual.weaponType=="sword" and visual.rarity=="hero" and row.rarity=="uncommon" and row~=visual)
local character=obj("Model","actor");character:SetAttribute("Level",35)
local iid="00000000-0000-4000-8000-000000000001"
local catalog={Get=function() return item end}
local owned=assert(Session.Project({revision=1,items={{slot=1,itemId=41,instanceId=iid,quantity=1}}},catalog,equip,30))
assert(owned.items[1].itemId==41 and owned.items[1].weaponType=="axe" and owned.items[1].equippable)
assert(not Session.Use(character,"unowned",owned,equip))
assert(Session.Use(character,iid,owned,equip))
assert(character:GetAttribute("EquippedWeaponBalanceId")==ax.id and character:GetAttribute("EquippedWeaponType")=="axe")
assert(character:GetAttribute("EquippedWeaponSlug")=="hammer" and character:GetAttribute("AnimationWeaponSet")=="profile:axe")
assert(mods[character].Damage==ax.damage and seen[character][1]=="axe" and mounts[#mounts]=="weapon_grip_r")
assert(character:GetAttribute("EquippedWeaponHands")=="right")
assert(character:GetAttribute("EquippedWeaponRarity")=="uncommon")
local npcModel,npcRow=equip.EquipVisual(obj("Model","npc"),"hammer","right","NpcHeld")
assert(npcModel and npcRow.weaponType=="sword" and mounts[#mounts]=="weapon_grip_r")
assert(equip.Equip(character,"hammer")); assert(character:GetAttribute("EquippedWeaponType")=="sword")
assert(not equip.Equip(character,"hammer",ax.id)) -- no unauthorized test override
local bad=table.clone(item); bad.balanceId="invalid"; assert(not equip.ResolveItem(bad))
bad.balanceId=ax.id;bad.modelSlug="absent";assert(not equip.ResolveItem(bad))
bad.modelSlug="empty";assert(not equip.ResolveItem(bad))
bad.modelSlug="hammer";bad.balanceId=du.id;assert(not equip.EquipItem(character,bad)) -- no two-hit animation
bad.balanceId=bow.id;assert(equip.EquipItem(character,bad))
assert(character:GetAttribute("EquippedWeaponHands")=="both_left" and mounts[#mounts]=="weapon_grip_l")
bad.balanceId=big.id;assert(equip.EquipItem(character,bad))
assert(character:GetAttribute("EquippedWeaponHands")=="both_left" and mounts[#mounts]=="weapon_grip_l")
bad.balanceId=du.id;dualReady=true;character:SetAttribute("AnimationProfileId","fixture")
assert(equip.EquipItem(character,bad))
assert(character:GetAttribute("EquippedWeaponHands")=="both_right" and mounts[#mounts-1]=="weapon_grip_l" and mounts[#mounts]=="weapon_grip_r")
local policy=require({Name="HeldEquipmentPolicy"})
local rod={id=63,slug="fixture_rod",kind="tool",subtype="equipment",modelSlug="hammer",balanceId="tool_fishing_rod_newbie",maxStack=1}
local rodId="00000000-0000-4000-8000-000000000063"
local rodView=assert(Session.Project({revision=1,items={{slot=1,itemId=41,instanceId=iid,quantity=1},{slot=2,itemId=63,instanceId=rodId,quantity=1}}}, {Get=function(id) return if id==63 then rod else item end},equip,30))
assert(rodView.items[2].equippable and rodView.items[2].weaponType=="fishing_rod")
assert(Session.Use(character,rodId,rodView,equip))
assert(character:GetAttribute("EquippedItemInstanceId")==rodId and character:GetAttribute("EquippedWeaponType")=="fishing_rod")
assert(character:GetAttribute("EquippedWeaponHands")=="right" and mounts[#mounts]=="weapon_grip_r")
assert(character:GetAttribute("AnimationWeaponSet")=="1hs" and next(mods[character])==nil and not policy.CanAttack(character))
local wrong=table.clone(rod);wrong.kind="weapon";assert(not equip.ResolveItem(wrong))
local high=table.clone(rod);high.balanceId="tool_fishing_rod_s";assert(not equip.EquipItem(character,high))
assert(Session.Use(character,iid,rodView,equip) and policy.CanAttack(character))
assert(mods[character].Damage==ax.damage and character:GetAttribute("EquippedWeaponType")=="axe")
local actual={id=5,slug="fixture_sword",kind="weapon",subtype="equipment",modelSlug="hammer",balanceId=sw.id,maxStack=1}
local upgraded=assert(Session.Project({revision=4,items={{slot=1,itemId=5,instanceId=iid,quantity=1,upgradeRank=2}}},{Get=function()return actual end},equip,30))
assert(Session.Use(character,iid,upgraded,equip))
assert(character:GetAttribute("EquippedWeaponUpgradeRank")==2 and character:GetAttribute("EquippedWeaponItemSlug")==actual.slug and mods[character].Damage==14)
local n=#mounts;assert(equip.ApplyOwnedUpgrade(character,actual,0))
assert(#mounts==n and mods[character].Damage==12 and character:GetAttribute("EquippedWeaponUpgradeRank")==0)
equip.Unequip(character,true)
assert(character:GetAttribute("EquippedWeaponHands")==nil and policy.CanAttack(character))
noBone=true
assert(not equip.EquipItem(character,item))
return true`].join('\n');
  assert.deepEqual(await vm.loadstring(script,'visual-profile',true)(),[true]);
  console.log('PASS: independent visual and owned axe profile; NPC visual classification unchanged; missing assets/rig, test permissions and dual animations guarded.');
} finally { vm.destroy(); }
