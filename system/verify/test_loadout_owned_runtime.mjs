// Actual TL remote entry points with owned inventory and debug authorization.
import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const read=p=>readFileSync(new URL('../../'+p,import.meta.url),'utf8');
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
const src=`
local function sig() return {Connect=function() return {Disconnect=function()end} end} end
local function obj(attrs)
 local t={attrs=attrs or {}}
 function t:GetAttribute(k)return self.attrs[k]end
 function t:SetAttribute(k,v)self.attrs[k]=v end
 return t
end
local function node(name)return {Name=name,WaitForChild=function(_,key)return node(key)end}end
local remotes={}
function remotes:IsA(k)return k=="Folder"end
function remotes:FindFirstChild(k)return self[k]end
for _,k in {"GetTestLoadoutCatalog","ApplyTestLoadout","SetTestAttackRadius","SetTestAttackArc"} do remotes[k]={IsA=function(_,c)return c=="RemoteFunction"end} end
local shared=node("Game1Shared")
local rs=node("ReplicatedStorage");rs.FindFirstChild=function(_,k)if k=="Game1Remotes" then return remotes end end
local players={PlayerAdded=sig(),GetPlayers=function()return {}end}
local game={GetService=function(_,k)return ({Players=players,ReplicatedStorage=rs,RunService={IsStudio=function()return true end}})[k]end}
local mode={SessionOwned=true,Enabled=false}
local actor=obj({LifeState="Alive",CharacterArchetype="human",EquippedWeaponSlug="sword",EquippedItemInstanceId="owned2",AttackRadius=6,MeleeArcAngle=75});actor.Parent={}
local player=obj();player.Character=actor;player.Parent=players;player.allowed=true
local rows={sword={slug="sword",nameEn="Sword",weaponType="sword",attackRadiusStuds=6,meleeArcAngleDegrees=75},axe={slug="axe",nameEn="Axe",weaponType="axe",attackRadiusStuds=5,meleeArcAngleDegrees=90},bow={slug="bow",nameEn="Bow",weaponType="bow",attackRadiusStuds=40,meleeArcAngleDegrees=90}}
local equips,respawns=0,0
local function equip(a,slug) a:SetAttribute("EquippedWeaponSlug",slug);a:SetAttribute("EquippedWeaponType",rows[slug] and rows[slug].weaponType or "hands");a:SetAttribute("AttackRadius",rows[slug] and rows[slug].attackRadiusStuds or 7);a:SetAttribute("MeleeArcAngle",rows[slug] and rows[slug].meleeArcAngleDegrees or 108);return true end
local instances={owned1={view={equippable=true,slot=1},item={kind="weapon",modelSlug="sword"}},owned2={view={equippable=true,slot=2},item={kind="weapon",modelSlug="sword"}},axeId={view={equippable=true,slot=3},item={kind="tool",modelSlug="axe"}},armor={view={equippable=true,slot=4},item={kind="armor",modelSlug="bow"}}}
local items={RespawnSnapshot=function(p,c)assert(p==player and c==actor);return {instances=instances}end,EquipOwnedItem=function(p,c,id,expected)
 assert(p==player and c==actor and expected==c:GetAttribute("EquippedItemInstanceId"));equips+=1
 c:SetAttribute("EquippedItemInstanceId",if id=="" then nil else id);return equip(c,if id=="" then "" else instances[id].item.modelSlug)
end}
local modules={OwnershipKind={},StudioEconomyMode=mode,ItemInventoryService=items,PublishedDebugAccess={ServerEnabled=function()return true end,ServerAllowed=function(p)return p.allowed end},CharacterRegistry={defaultArchetypeId="human"},AttackConfig={Range=7,MaxAimDistance=420,MeleeDefaultArcAngle=108},CharacterService={ListAvailable=function()return {{id="human"},{id="other"}}end,IsAvailable=function(id)return id=="human" or id=="other"end,Respawn=function()respawns+=1;return actor end},WeaponEquipService={ListAvailable=function()return {rows.sword,rows.axe,rows.bow}end,GetAvailable=function(slug)return rows[slug]end,Equip=equip,Unequip=function(c)return equip(c,"")end},BowTestAmmo={BindLoadout=function()error("owned loadout cannot use debug ammo")end}}
local function require(ref)return assert(modules[ref.Name],ref.Name)end
local script={Parent=node("dev")};script.Parent.Parent=node("server")
modules.OwnedInventorySession=(function()
\n${read('src/server/inventory/OwnedInventorySession.luau')}\nend)()
local service=(function()
\n${read('src/server/dev/TestLoadoutService.luau')}\nend)()
service.Start()
local catalog=remotes.GetTestLoadoutCatalog.OnServerInvoke
local apply=remotes.ApplyTestLoadout.OnServerInvoke
local radius=remotes.SetTestAttackRadius.OnServerInvoke
local arc=remotes.SetTestAttackArc.OnServerInvoke
assert(catalog(player).inventoryOwned and #catalog(player).weapons==4)
assert(apply(player,"human","sword").ok and actor:GetAttribute("EquippedItemInstanceId")=="owned2")
assert(not apply(player,"human","bow").ok and equips==1)
assert(not apply(player,"other","axe").ok and respawns==0)
assert(apply(player,"human","axe").ok and actor:GetAttribute("EquippedItemInstanceId")=="axeId")
assert(radius(player,8).ok and actor:GetAttribute("AttackRadius")==8)
assert(arc(player,120,actor,"axe").ok and actor:GetAttribute("MeleeArcAngle")==120)
assert(not arc(player,120,actor,"sword").ok)
assert(apply(player,"human","").ok and actor:GetAttribute("EquippedItemInstanceId")==nil)
assert(player:GetAttribute("Game1TestLoadoutActive")==nil and respawns==0)
player.allowed=false;assert(not apply(player,"human","axe").ok and not radius(player,2).ok);player.allowed=true
player:SetAttribute("Game1GameplayTestActive",true);assert(not apply(player,"human","axe").ok);player:SetAttribute("Game1GameplayTestActive",nil)
local profile=(function()\n${read('src/client/dev/DebugDockProfile.luau')}\nend)()
for _,mobile in {false,true} do for _,gp in {false,true} do local p=profile.Resolve(mobile,gp);assert(p.slots.TL~=nil);local seen={};local count=0;for _,i in pairs(p.slots) do assert(not seen[i] and i>=0 and i<p.count);seen[i]=true;count+=1 end;assert(count==p.count) end end
print("TL restored: desktop/mobile dock, authorized catalogue, owned model switch, radius/arc, no profile bypass or debug ammo PASS")
`;
try {for(const p of ['src/server/inventory/StudioOwnedInventory.luau','src/client/dev/TestLoadoutController.luau','src/server/bootstrap/ServiceCatalog.luau'])vm.loadstring(read(p),p,true);await vm.loadstring(src,'TL runtime',true)();} finally {vm.destroy();}
