import {readFileSync} from "node:fs";
import assert from "node:assert/strict";
import {LuauState} from "luau-web";
const read=path=>readFileSync(new URL("../../"+path,import.meta.url),"utf8");
const modules={EquipmentGrade:"src/shared/balance/EquipmentGrade.luau",FishingService:"src/server/fishing/FishingService.luau",FishingCycle:"src/server/fishing/FishingCycle.luau",FishingCatchPolicy:"src/shared/fishing/FishingCatchPolicy.luau",HeldEquipmentPolicy:"src/shared/weapon/HeldEquipmentPolicy.luau"};
const vm=await LuauState.createAsync();
const pre=String.raw`
local function signal()
 local listeners={}
 return {Connect=function(_,f) local entry={f=f,active=true};table.insert(listeners,entry);return {Disconnect=function()entry.active=false end} end,
 Fire=function(_,...) for _,entry in ipairs(table.clone(listeners)) do if entry.active then entry.f(...) end end end}
end
local function actor()
 local attrs,signals={CustomCharacter=true,LifeState="Alive",Level=50},{}
 local o={Parent=true}
 function o:GetAttribute(k)return attrs[k] end
 function o:GetAttributeChangedSignal(k) if not signals[k] then signals[k]=signal() end;return signals[k] end
 function o:SetAttribute(k,v)attrs[k]=v;if signals[k] then signals[k]:Fire() end end
 return o
end
local now=0;local timers={}
local os={clock=function()return now end}
local function advance(t)
 while #timers>0 do
  table.sort(timers,function(a,b)return a.when<b.when end)
  if timers[1].when>t then break end
  local timer=table.remove(timers,1);now=timer.when;if not timer.cancelled then timer.run() end
 end
 now=t
end
local task={delay=function(delay,f)local t={when=now+delay,run=f};table.insert(timers,t);return t end,cancel=function(t)t.cancelled=true end}
local Random={new=function()return {NextNumber=function(_,a,b)return a end,NextInteger=function(_,a,b)return a end} end}
local warn=function()end
local Players={PlayerRemoving=signal()};local player={Parent=Players,Character=actor(),CharacterRemoving=signal()}
function player:GetAttribute()return nil end
local remote,feedback=nil,nil
local Instance={new=function()remote={OnServerEvent=signal(),FireClient=function(_,p,reason)assert(p==player);feedback=reason end};return remote end}
local character=player.Character
local function vec(n)return setmetatable({Magnitude=n},{__sub=function(a,b)return {Magnitude=math.abs(a.Magnitude-b.Magnitude)}end})end
local root={Position=vec(0),AssemblyLinearVelocity={Magnitude=0}};local point=vec(5);local water=true
local rows={{itemId=63,quantity=1,instanceId="first",equippable=true},{itemId=68,quantity=1,instanceId="best",equippable=true}}
local catalog={Get=function(id)return if id==63 then {kind="tool",balanceId="rod1"} elseif id==68 then {kind="tool",balanceId="rod50"} else nil end,GetBySlug=function()return {id=76,kind="material",subtype="raw"} end}
local tools={Get=function(id)return if id=="rod1" then {id=id,type="fishing_rod",requiredLevel=1,level=1} elseif id=="rod50" then {id=id,type="fishing_rod",requiredLevel=50,level=50} else nil end}
local profile={CatchChancePercent=99,FirstBiteDelayMinMs=1500,FirstBiteDelayMaxMs=1500,TugIntervalMs=1500,TugCountMin=3,TugCountMax=3,NextCastDelayMs=700,CommonWeight=100,UncommonWeight=0,RareWeight=0,MysticWeight=0,ImmortalWeight=0,HeroWeight=0}
local mounts,grants,bobbers,misses=0,0,0,0
local emitted={}
local inventory={IsTransactionalAvailable=function()return true end,Snapshot=function()return rows end,
 EquipOwnedItem=function(p,c,id)
  assert(p==player and c==character);mounts+=1;assert(c:GetAttribute("Game1FishingPhase")==nil)
  c:SetAttribute("EquippedWeaponType","fishing_rod");c:SetAttribute("EquippedWeaponBalanceId",if id=="first" then "rod1" else "rod50");c:SetAttribute("EquippedItemInstanceId",id);return true
 end,GrantFish=function(p,id,q)assert(p==player and id==76 and q==1);grants+=1;return true end}
local function node(name)return {Name=name,WaitForChild=function(_,key) if key=="Game1Shared" then return {WaitForChild=function()return {FishingProfile="FishingProfile",FishingWater="Water",FishingCatchPolicy="FishingCatchPolicy",FishingAnimationPlan="FishingAnimationPlan"} end,character={CharacterSpatialRoot="Spatial"}} end;return {} end}end
local game={GetService=function(_,key)return if key=="Players" then Players else node(key) end}
local script={Parent={FishSpecies="Species",FishQuality="Quality",FishingProfile="FishingProfile",FishingCycle="FishingCycle",FishingPresentation="Visual",
 Parent={WaitForChild=function(_,key)assert(key=="audio");return {WaitForChild=function(_,name)assert(name=="WorldInteractionEvents");return "WorldAudio" end} end,items={ItemCatalog="Catalog"},balance={ToolProfiles="Tools",EquipmentGrade="EquipmentGrade"},inventory={ItemInventoryService="Inventory",RewardReceipts="RewardReceipts"}}}}
local cache={FishingAnimationPlan={Create=function()return {fly={durationMs=200,variant=1},wait={durationMs=100,variant=1},control={durationMs=100,variant=1},pull={durationMs=150,variant=1},["end"]={durationMs=100,variant=1}} end},FishingProfile=profile,Water={Find=function()return if water then point else nil end,CastPoint=function(_,_,entry)return entry end,CastPointValid=function()return water end},Spatial={Get=function()return root end},Inventory=inventory,
 WorldAudio={Start=function()end,EmitAt=function(cue,pos)table.insert(emitted,cue);assert(pos==(if cue=="fishing_land" or cue=="fishing_tug" then point else root.Position)) end},
 RewardReceipts={FishingMiss=function(p,c)assert(p==player and c==character);misses+=1 end},
 Catalog=catalog,Tools=tools,Species={GetAll=function()return {{id="fish_herring",rarity="common"}} end},Quality={Roll=function()return 1 end},
 Visual={Bobber=function()bobbers+=1;return {Destroy=function()bobbers-=1 end} end,Tug=function()end,Fish=function()return nil end}}
local packages={};local function require(key)if not cache[key] then cache[key]=assert(packages[key],key)() end;return cache[key] end
`;
const post=String.raw`
local Service=require("FishingService");local policy=require("HeldEquipmentPolicy")
Service.Start();local function start()remote.OnServerEvent:Fire(player,"start",character)end
water=false;start();assert(mounts==0 and feedback=="water_required" and #emitted==0)
advance(1);water=true;start();assert(mounts==1 and character:GetAttribute("EquippedItemInstanceId")=="best" and character:GetAttribute("Game1FishingPresentation")=="fly|1" and character:GetAttribute("Game1FishingPhase")=="fly" and not policy.CanAttack(character))
advance(2);assert(bobbers==1 and table.concat(emitted,",")=="fishing_cast,fishing_land,fishing_wait")
-- Switching to a sword stops the active cast and prevents a late reward.
character:SetAttribute("EquippedWeaponType","sword");character:SetAttribute("EquippedItemInstanceId","sword");assert(character:GetAttribute("Game1FishingPhase")==nil and bobbers==0 and policy.CanAttack(character))
advance(8);assert(grants==0 and #emitted==3);table.clear(emitted)
-- The intentionally equipped weaker rod is reused, not replaced.
character:SetAttribute("EquippedWeaponType","fishing_rod");character:SetAttribute("EquippedWeaponBalanceId","rod1");character:SetAttribute("EquippedItemInstanceId","first")
start();assert(mounts==1 and character:GetAttribute("Game1FishingPhase")=="fly")
advance(13.45);assert(grants==1 and table.concat(emitted,",")=="fishing_cast,fishing_land,fishing_wait,fishing_tug,fishing_wait,fishing_tug,fishing_wait,fishing_tug,fishing_pull,fishing_catch,fishing_end")
remote.OnServerEvent:Fire(player,"stop",character);assert(character:GetAttribute("Game1FishingPhase")==nil and character:GetAttribute("EquippedItemInstanceId")=="first" and not policy.CanAttack(character))
advance(20);assert(grants==1 and misses==0 and emitted[#emitted]=="fishing_stop");table.clear(emitted)
-- A failed completed cast notices once, no item or fake grant; cancel does not notice.
profile.CatchChancePercent=0;start();advance(25.45);assert(misses==1 and grants==1 and table.concat(emitted,",")=="fishing_cast,fishing_land,fishing_wait,fishing_tug,fishing_wait,fishing_tug,fishing_wait,fishing_tug,fishing_pull,fishing_miss,fishing_end")
remote.OnServerEvent:Fire(player,"stop",character);advance(33);assert(misses==1 and grants==1 and emitted[#emitted]=="fishing_stop");table.clear(emitted)
-- Without a published/synced model there is no invisible fishing or fake item.
rows[1].equippable=false;rows[2].equippable=false;start();assert(feedback=="rod_model_required" and mounts==1 and character:GetAttribute("Game1FishingPhase")==nil and #emitted==0)
return true
`;
try {
 for(const path of [...Object.values(modules),"src/client/combat/AttackController.luau","src/server/combat/AttackService.luau","src/server/inventory/ItemInventoryService.luau","src/server/weapon/WeaponEquipService.luau"])vm.loadstring(read(path),path,true);
 const code=[pre,...Object.entries(modules).map(([name,path])=>`packages.${name}=function()\n${read(path)}\nend`),post].join("\n");
 assert.deepEqual(await vm.loadstring(code,"fishing-equipment",true)(),[true]);
 console.log("PASS: actual fishing service equips best owned rod, honors equipped rod, cancels on swap, retains rod after F, blocks attacks and rejects unavailable model.");
} finally {vm.destroy();}
