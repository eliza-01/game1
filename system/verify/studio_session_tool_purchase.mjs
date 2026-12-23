// Normal Studio session: real NPC, shop, stack ownership and server equip path.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const liveRon=process.env.GAME1_TEST_RON_CURRENT_OFFERS==='1';
const registeredItems=JSON.parse(read('assets/manifests/items.json')).items;
const itemRows=registeredItems.filter(row=>row.id!==61);
const goldTemplate=process.env.GAME1_TEST_GOLD_TEMPLATE ?? 'stack';
if(liveRon) itemRows.push(registeredItems.find(row=>row.slug==='gold' && row.id===61));
else if(goldTemplate!=='missing') itemRows.push({id:61,slug:'gold',name:'Gold',kind:'currency',subtype:goldTemplate==='wallet'?'wallet':'stack',maxStack:20,iconKey:'gold',retired:goldTemplate==='retired'});
itemRows.push({id:901,slug:'fixture_bare_tool',name:'Unillustrated Tool',kind:'tool',subtype:'equipment',maxStack:1,iconKey:'',modelSlug:'',balanceId:''});
const studio=process.env.GAME1_TEST_MIXED_RUNTIME!=='1';
const hasRoster=process.env.GAME1_TEST_GOLD_ROSTER==='1';
const usesGold=goldTemplate==='stack' && !hasRoster;
const content=JSON.parse(JSON.parse(read('assets/manifests/quest-dialogs.model.json')).properties.Value);
const exchanges=content.shops.village_blacksmith.pages[0].recipes;
if(liveRon) {
 const expected=['gold','iron_ore','planks','steel'].map(slug=>({slug,count:1}));
 for(const slug of ['newbie_axe','newbie_pickaxe']) {
  const match=exchanges.filter(recipe=>recipe.product.slug===slug);
  assert.equal(match.length,1,slug);
  assert.deepEqual(match[0].product,{slug,count:1});
  assert.deepEqual([...match[0].ingredients].sort((a,b)=>a.slug.localeCompare(b.slug)),expected);
 }
} else {
 if(!usesGold) {
  // Keep the historical wallet test on its own material-only offers.
  for(const recipe of exchanges) if(content.quests.greetings.purchase.toolSlugs.includes(recipe.product.slug))
   recipe.ingredients=recipe.ingredients.filter(item=>item.slug!=='gold');
 }
 exchanges.push({product:{slug:'gold',count:3},ingredients:[{slug:'iron_ore',count:3}]});
 exchanges.push({product:{slug:'iron_ore',count:3},ingredients:[{slug:'gold',count:3}]});
 exchanges.push({product:{slug:'planks',count:5},ingredients:[{slug:'newbie_axe',count:1},{slug:'gold',count:2}]});
 exchanges.push({product:{slug:'fixture_bare_tool',count:1},ingredients:[{slug:'planks',count:1}]});
}
const api={
 OwnershipKind:'src/shared/items/OwnershipKind.luau',
 CharacterProgressionService:'src/server/character/CharacterProgressionService.luau',MonsterLoot:'src/server/monster/MonsterLoot.luau',
 CharacterProgressionView:'src/server/character/CharacterProgressionView.luau',
 PurchaseQuestPlan:'src/server/npc/PurchaseQuestPlan.luau', PurchaseQuestTutorial:'src/server/npc/PurchaseQuestTutorial.luau',
 PurchaseQuestProgress:'src/server/npc/PurchaseQuestProgress.luau',
 DamageService:'src/server/combat/DamageService.luau',ActorDamageSignals:'src/server/combat/ActorDamageSignals.luau',
 ShopWindow:'src/client/npc/ShopWindow.luau',
 ItemStackInventory:'src/server/inventory/ItemStackInventory.luau', OwnedInventorySession:'src/server/inventory/OwnedInventorySession.luau',
 ItemInventoryService:'src/server/inventory/ItemInventoryService.luau', StudioEconomyMode:'src/server/inventory/StudioEconomyMode.luau',
 ShopOfferBook:'src/server/npc/ShopOfferBook.luau', ShopService:'src/server/npc/ShopService.luau',
 NpcCapabilityRegistry:'src/server/npc/NpcCapabilityRegistry.luau',NpcDialogService:'src/server/npc/NpcDialogService.luau',
 DialogService:'src/server/npc/DialogService.luau',NpcInteractionPolicy:'src/server/npc/NpcInteractionPolicy.luau'};
const quote=v=>v===null?'nil':typeof v==='string'?JSON.stringify(v):typeof v!=='object'?String(v):
 (Array.isArray(v)?'{'+v.map(quote).join(',')+'}':'{'+Object.entries(v).map(([k,x])=>'['+quote(k)+']='+quote(x)).join(',')+'}');
const vm=await LuauState.createAsync();
try {
 for(const [name,path] of Object.entries(api)) vm.loadstring(read(path),name,true);
 const code=[
 `local shopData=${quote(content)}; local templates=${quote(itemRows)}`,
 `local time,serial,pgCalls, equips, windows = 0,0,0,0,0
local os={clock=function() time+=1;return time end}
local function signal()
 local f={}
 return {Connect=function(_,callback) table.insert(f,callback) end,Fire=function(_,...) for _,callback in ipairs(f) do callback(...) end end}
end
local remotes, prompts, notices, receives={}, {}, {}, {}
local function node(name)
 return {Name=name,WaitForChild=function(_,key) if key=="Game1Remotes" then return node(key) end; return node(key) end,
    FindFirstChild=function(_,key) return remotes[key] end}
end
remotes.Game1Remotes=node("Game1Remotes")
local function obj(kind)
 local attrs={}
 local result={kind=kind,IsA=function(_,k)return k==kind end,GetAttribute=function(_,k)return attrs[k] end,
  SetAttribute=function(_,k,v)attrs[k]=v end}
 return result
end
local function typeof(v) return if type(v)=="table" and v.kind then "Instance" else type(v) end
local Players={PlayerRemoving=signal()}
local byCharacter,profiles={},{}
function Players:GetPlayerFromCharacter(c)return byCharacter[c]end
local function respawn(p)
 if p.Character then byCharacter[p.Character]=nil end
 p.Character=obj("Model");p.Character.Parent={};p.Character:SetAttribute("LifeState","Alive")
 byCharacter[p.Character]=p;return p.Character
end
local function actor(uid)
 local p=obj("Player");p.Parent=Players;p.UserId=uid;respawn(p);return p
end
local clock={GenerateGUID=function() serial+=1;return string.format("00000000-0000-4000-8000-%012x",serial) end}
local services={Players=Players,ReplicatedStorage=node("RS"),HttpService=clock,RunService={IsStudio=function()return ${studio} end},ServerStorage=obj("Storage")}
assert(services.ServerStorage:GetAttribute("Game1SessionOwnedInventory")==nil)
local Random={new=function()return {NextNumber=function()return 100 end}end}
local function warn(_)end
local game={GetService=function(_,k)return assert(services[k],k) end}
local Instance={new=function(kind)
 local r=obj(kind);r.OnServerEvent=signal()
 if kind=="BindableEvent" then r.Event=signal();r.Fire=function(self,...) self.Event:Fire(...) end;return r end
 r.FireClient=function(self,p,v) table.insert(notices,{name=self.Name,player=p,data=v}) end
 return setmetatable(r,{__newindex=function(self,k,v)rawset(self,k,v); if k=="Parent" then remotes[self.Name]=self end end})
end}
local script={Parent=node("npc")};script.Parent.Parent=node("server")
local catalog={Get=function(id)for _,row in ipairs(templates)do if row.id==id then return row end end end,
 GetBySlug=function(s)for _,row in ipairs(templates)do if row.slug==s then return row end end end}
local cashNotices,questWindow = {},nil
local m,cache={},{
 NpcCatalog=shopData,ItemCatalog=catalog,GameOptions={CharacterCreationSettings=function()return {enabled=${hasRoster}}end},DevInventoryConfig={InventorySlots=30,StarterTypes={"axe","sword"}},
 HouseKeys={Snapshot=function()return {}end},WoodCarryService={Start=function()end,SetCount=function()end},CharacterHealing={OnDamage=function()end,Restore=function()end},
 Balance={Rules={critMultiplier=1},MonsterLoot=function(id)return if id=="monster_0001" then {{itemId=61,min=3,max=3,chancePct=100}} else {} end,NormalizeGold=function(v)return math.max(0,math.floor(v or 0))end,
  NormalizeXP=function(v)return v or 0 end,LevelForXP=function()return 1 end,Threshold=function()return 0 end,Level=function()return {xpNext=100} end},
 CharacterStatsService={SetProgressionLevel=function(c,level)c:SetAttribute("Level",level)end},
 CharacterCreationProfileStore={Get=function(p)return profiles[p]end,GrantQuestGold=function(p,_,id,n)
  local r=profiles[p];if r[id] then return 0 end;r[id]=true;r.gold+=n;return n end},
 GameplayTestLoadout={Get=function()return nil end,Reward=function()error("normal kill must not use the test budget")end},
 AttackConfig={},GameplayTestIsolation={Allows=function()return true end},GameplayCombatReport={Damage=function()end},
 CriticalStats={Chance=function()return 0 end,Multiplier=function()return 1 end},CombatStateService={ActivatePair=function()end},
 CombatFeedbackService={PublishDamage=function()end,PublishLevelUp=function()end},
 RewardReceipts={Start=function()end,Deltas=function(take,give)
   local out={};for id,n in pairs(give)do table.insert(out,{itemId=id,amount=n-(take[id]or 0)})end;return out
  end,Items=function(p,ds)for _,d in ipairs(ds)do if d.amount>0 then table.insert(receives,{p,d.itemId,d.amount})end end end,
  Gold=function(c,amount)table.insert(cashNotices,{character=c,amount=amount})end},
 ConsumableUse={Resolve=function()return nil end},
 LanguageContract={Translate=function(_,key)return key end},QuestService={Route=function(q)return q.route.path,q.route.path[#q.route.path]end},
 NpcInteractionPresentation={ContinueKey="quests.continue"},
 StudioEconomyHttp={NpcPurchase=function()pgCalls+=1;error("test must not use PostgreSQL") end},
 NpcInteractionService={Start=function()end,IsAllowed=function()return true end,
 AfterWindowOpened=function(fn)questWindow=fn end,
 Bind=function(npc,r,key,callback)prompts[npc]=function(p)callback({player=p,npc=npc,root=r})end end,
 OpenWindow=function(p,npc,kind,data)assert(kind=="blacksmith"); windows+=1;table.insert(notices,{name="ShopOpen",data=data});
 if questWindow then questWindow(p,p.Character,npc,kind,data) end end},
 WeaponEquipService={ResolveItem=function(item)if item.kind=="tool" and item.modelSlug=="newbie_axe" and item.balanceId=="weapon_035" then
  return {weaponType="axe",status="PUBLISHED",modelAssetId="123"} end end,
 EquipItem=function(c,item) assert(item.id==39 and item.balanceId=="weapon_035");equips+=1
  c:SetAttribute("EquippedWeaponSlug",item.modelSlug);c:SetAttribute("EquippedWeaponBalanceId",item.balanceId);return true end,
 Unequip=function(c)c:SetAttribute("EquippedWeaponSlug","")end}}
local function require(ref)local k=ref.Name;if not cache[k] then cache[k]=assert(m[k],k)()end;return cache[k]end`,
 ...Object.entries(api).map(([name,path])=>'m.'+name+'=function()\n'+read(path)+'\nend'),
 `local function module(name) return require({Name=name}) end
local mode=module("StudioEconomyMode")
assert(not mode.Enabled and mode.SessionOwned==(${studio} or ${usesGold}) and mode.SessionGoldItemId==(if ${usesGold} then 61 else nil))
local inventory=module("ItemInventoryService");inventory.Start()
local progression=module("CharacterProgressionService");progression.Start()
local quest=module("PurchaseQuestProgress");quest.Start()
local damage=module("DamageService")
local dialog=module("NpcDialogService");dialog.Start()
module("ShopService").Start()
local jimm=obj("Model");jimm:SetAttribute("NpcSlug","warsmith")
local def="npc_6de4624d878b4e7b9e7a4d77406b071b"
jimm:SetAttribute("NpcDefinitionId",def);assert(dialog.Bind(jimm,{Position={}},def))
local a,b=actor(17),actor(18)
local ronId;for id,role in pairs(shopData.assignments)do if role=="ron" then ronId=id end end
assert(ronId and shopData.quests.greetings.purchase.rewardGold==2)
local function accept(p)return quest.Accept(p,p.Character,ronId,"greetings")end
local function kill(p)
 local target=obj("Model");target:SetAttribute("Game1MonsterRuntime",true);target:SetAttribute("LifeState","Alive")
 target:SetAttribute("Damageable",true);target:SetAttribute("HP",10);target:SetAttribute("RewardXP",7);target:SetAttribute("MonsterBalanceId","monster_0001")
 local _,died=damage.Apply(p.Character,target,10);assert(died==true)
 assert(not select(2,damage.Apply(p.Character,target,10)))
 return target
end
local snapshot=remotes.GetItemInventory
local function data(p)return snapshot.OnServerInvoke(p)end
local function choose(p,id,c,expected)return remotes.UseOwnedInventoryItem.OnServerInvoke(p,id,c or p.Character,expected)end
local function count(p,id)local n=0;for _,r in ipairs(data(p).items)do if r.itemId==id then n+=r.quantity end end;return n end
if ${liveRon} then
local ron=obj("Model");ron:SetAttribute("NpcSlug","ron")
assert(dialog.Bind(ron,{Position={}},ronId))
local selectRemote=remotes.NpcInteractionSelect
local function chooseRon(p,canOffer)
 prompts[ron](p)
 local payload=notices[#notices].data
 local option=payload.options[1]
 assert(option.type=="quest_continue" and option.acceptsPurchase==canOffer,"Ron did not offer the starting items")
 assert(payload.purchaseTutorial==true and payload.toolKeys==nil)
 if canOffer then
  local rewards={}
  for _,row in ipairs(payload.questRewards)do rewards[row.slug]=row.quantity end
  assert(#payload.questRewards==4 and rewards.iron_ore==2 and rewards.planks==2 and rewards.steel==2 and rewards.gold==2)
  assert(not rewards.newbie_axe and not rewards.newbie_pickaxe)
 else assert(payload.questRewards==nil) end
 local previous=#notices
 selectRemote.OnServerEvent:Fire(p,option.id)
 -- The actual selection capability consumes its short-lived token once.
 local result=notices[#notices].data
 assert(#notices>previous and result.kind=="quest_result")
 previous=#notices
 selectRemote.OnServerEvent:Fire(p,option.id)
 assert(#notices==previous)
 return result
end
local expected={[2]=2,[3]=2,[4]=2,[61]=2}
local function exact(p,n) for id in pairs(expected) do assert(count(p,id)==n,tostring(id)) end end
progression.Attach(a,a.Character)
exact(a,0)
assert(chooseRon(a,true).status=="accepted")
exact(a,2)
assert(a.Character:GetAttribute("Gold")==2 and a:GetAttribute("CharacterGold")==nil)
assert(chooseRon(a,false).status=="accepted")
exact(a,2)
local received={}
for _,line in ipairs(receives) do if line[1]==a then received[line[2]]=(received[line[2]] or 0)+line[3] end end
for id,value in pairs(expected) do assert(received[id]==value) end
assert(#cashNotices==0 and pgCalls==0)

prompts[jimm](b) -- ordinary visit never shows the guide
assert(notices[#notices].data.questGuide==nil)
local impostor=obj("Model");impostor:SetAttribute("NpcRoleId","jimm");impostor:SetAttribute("NpcDefinitionId","wrong")
module("ShopService").Open(a,"village_blacksmith",impostor)
assert(notices[#notices].data.questGuide==nil) -- matching role/title is not the bound quest actor
prompts[jimm](a) -- real authored binding, real ShopOpen and closeout observer
local opened=notices[#notices].data
assert(opened.shopId=="village_blacksmith")
local keys={}
for _,page in ipairs(opened.pages) do
 for _,row in ipairs(page.recipes) do
  if row.product.slug=="newbie_axe" or row.product.slug=="newbie_pickaxe" then
   assert(not row.unavailable and #row.ingredients==4)
   keys[row.product.slug]=row.offerKey
  end
 end
end
assert(keys.newbie_axe and keys.newbie_pickaxe)
local function slotOf(a,id)
 for _, row in ipairs(data(a).items) do if row.itemId==id then return row.slot end end
end
assert(slotOf(a,2)==1 and slotOf(a,3)==2 and slotOf(a,4)==3 and slotOf(a,61)==4)
local guide=assert(opened.questGuide)
assert(guide[keys.newbie_axe]=="newbie_axe" and guide[keys.newbie_pickaxe]=="newbie_pickaxe")
local length=0;for _ in pairs(guide)do length+=1 end;assert(length==2)
assert(chooseRon(a,false).status=="complete") -- opening, not buying, remains the completion rule
exact(a,2)
local buy=remotes.NpcShopPurchase.OnServerInvoke
local aResult=buy(a,opened.session,keys.newbie_axe,1)
assert(aResult.ok and count(a,39)==1 and count(a,41)==0)
assert(slotOf(a,39)==5) -- ingredients still occupy 1..4 after the first purchase
exact(a,1)
assert(buy(a,opened.session,keys.newbie_axe,1)==aResult)
exact(a,1)
local bResult=buy(a,opened.session,keys.newbie_pickaxe,2)
assert(bResult.ok and count(a,39)==1 and count(a,41)==1)
assert(slotOf(a,41)==1 and slotOf(a,39)==5) -- debit frees 1..4; never relocate the axe
exact(a,0)
assert(buy(a,opened.session,keys.newbie_pickaxe,2)==bResult)
assert(a.Character:GetAttribute("Gold")==0 and a:GetAttribute("CharacterGold")==nil)
assert(chooseRon(a,false).status=="complete")
exact(a,0)
prompts[jimm](a)
assert(notices[#notices].data.questGuide==nil) -- later window does not inherit first-view overlays

progression.Attach(b,b.Character)
local maxOre=catalog.Get(3).maxStack
assert(inventory.Grant(b,{[3]=30*maxOre}))
local denied=chooseRon(b,true)
assert(denied.status=="failed" and denied.failure=="inventory_full")
assert(count(b,3)==30*maxOre and count(b,2)==0 and count(b,4)==0 and count(b,61)==0)
assert(inventory.Take(b,{[3]=30*maxOre}))
assert(chooseRon(b,true).status=="accepted")
exact(b,2)
assert(chooseRon(b,false).status=="accepted")
exact(b,2)

local tight=actor(77)
progression.Attach(tight,tight.Character)
assert(inventory.Grant(tight,{[3]=27*maxOre}))
denied=chooseRon(tight,true)
assert(denied.status=="failed" and denied.failure=="quest_gold_unavailable")
assert(count(tight,3)==27*maxOre+2 and count(tight,2)==2 and count(tight,4)==2 and count(tight,61)==0)
assert(inventory.Take(tight,{[3]=maxOre}))
assert(chooseRon(tight,true).status=="accepted")
assert(chooseRon(tight,false).status=="accepted")
assert(count(tight,3)==26*maxOre+2 and count(tight,2)==2 and count(tight,4)==2 and count(tight,61)==2)

-- Authoring constraints: an incompatible backend must not award money it cannot spend;
-- an over-budget later offer does not raise the explicitly authored grant.
local planner=module("PurchaseQuestPlan")
local wrong=assert(planner.Resolve(shopData,catalog,"greetings"))
assert(#wrong.packages==0)
local price=shopData.shops.village_blacksmith.pages[1].recipes[2].ingredients[4]
assert(price.slug=="gold");price.count=2
local partial=assert(planner.Resolve(shopData,catalog,"greetings",61))
assert(#partial.packages==1 and partial.packages[1].slug=="newbie_axe" and partial.rewardGold==2)
price.count=1
local budget=shopData.quests.greetings.purchase.materialBudget
budget.gold=2
assert(select(2,planner.Resolve(shopData,catalog,"greetings",61))=="quest_invalid_budget")
budget.gold=nil
return true
end
if not ${usesGold} then
 if ${hasRoster} then profiles[a]={id="saved_fixture",xp=0,gold=7} end
 local legacy=if ${hasRoster} then 7 else 0
 progression.Attach(a,a.Character);assert(a.Character:GetAttribute("Gold")==legacy)
 assert(not inventory.Grant(a,{[61]=1}))
 assert(accept(a)=="accepted" and accept(a)=="accepted")
 assert(a.Character:GetAttribute("Gold")==legacy+2 and a:GetAttribute("CharacterGold")==legacy+2 and #cashNotices==1)
 kill(a);assert(a.Character:GetAttribute("Gold")==legacy+5 and #cashNotices==2 and count(a,61)==0)
 if ${hasRoster} then assert(profiles[a].gold==12 and profiles[a].xp==7) end
 return true
end
assert(snapshot:GetAttribute("InventoryMode")=="session_owned")
assert(#data(a).items==0 and not choose(a,"newbie_axe").ok)
assert(not inventory.Grant(a,{[39]=1})) -- generic grant never fabricates owned equipment
prompts[jimm](a)  -- existing authoring route through the actual NPC dialog/capability.
assert(windows==1 and notices[#notices].name=="ShopOpen")
local opened=notices[#notices].data;local axe
for _,page in ipairs(opened.pages)do for _,r in ipairs(page.recipes)do if r.product.slug=="newbie_axe" then axe=r end end end
assert(axe and not axe.unavailable)
local buy=remotes.NpcShopPurchase.OnServerInvoke
local axeCost={}
for _,page in ipairs(shopData.shops.village_blacksmith.pages)do
 for _,recipe in ipairs(page.recipes)do
  if recipe.product.slug=="newbie_axe" then
   for _,ingredient in ipairs(recipe.ingredients)do
    local template=assert(catalog.GetBySlug(ingredient.slug),ingredient.slug)
    axeCost[template.id]=(axeCost[template.id] or 0)+ingredient.count
   end
  end
 end
end
assert(next(axeCost)~=nil)
assert(buy(a,opened.session,axe.offerKey,1).error=="insufficient_items" and #data(a).items==0)
assert(inventory.Grant(a,axeCost))
local paid=buy(a,opened.session,axe.offerKey,2)
assert(paid.ok and paid.nextSeq==3 and buy(a,opened.session,axe.offerKey,2)==paid)
for id in pairs(axeCost)do assert(count(a,id)==0)end
assert(count(a,39)==1)
local slot=data(a).items[1];assert(slot.instanceId and slot.equippable and slot.weaponType=="axe" and slot.kind=="tool")
local equipCount=0;for _,receipt in ipairs(receives)do if receipt[2]==39 then equipCount+=1;assert(receipt[3]==1)end end
assert(equipCount==1)
assert(not choose(b,slot.instanceId).ok and not choose(a,slot.instanceId,obj("Model")).ok and equips==0)
assert(choose(a,slot.instanceId).ok and equips==1 and a.Character:GetAttribute("EquippedItemInstanceId")==slot.instanceId)
assert(choose(a,slot.instanceId).ok and equips==1)
assert(not buy(a,opened.session,axe.offerKey,3).ok and count(a,39)==1)
local small=module("ItemStackInventory").Create(catalog,1,function()return clock.GenerateGUID()end,module("OwnershipKind"))
assert(small.Apply({a={take={},give={[3]=2}}}))
assert(not small.Purchase("a",{[3]=1},{[39]=1},function()return true end))
assert(small.Snapshot("a")[1].quantity==2 and #small.Snapshot("a")==1)
-- Mixed credits: fill the prior Gold stack, then use holes left by the same debit.
local slots=module("ItemStackInventory").Create(catalog,6,function()return clock.GenerateGUID()end,module("OwnershipKind"))
assert(slots.Apply({test={take={},give={[2]=1,[3]=1,[4]=1,[61]=19}}}))
assert(slots.Apply({test={take={[3]=1},give={}}}))
assert(slots.Purchase("test",{[2]=1},{[39]=2,[61]=3},function()return true end))
local packed=slots.Snapshot("test")
assert(#packed==5)
assert(packed[1].slot==1 and packed[1].itemId==39 and packed[1].instanceId)
assert(packed[2].slot==2 and packed[2].itemId==39 and packed[2].instanceId~=packed[1].instanceId)
assert(packed[3].slot==3 and packed[3].itemId==4 and packed[3].quantity==1)
assert(packed[4].slot==4 and packed[4].itemId==61 and packed[4].quantity==20)
assert(packed[5].slot==5 and packed[5].itemId==61 and packed[5].quantity==2)
local gold,oreForGold,barter,bare
for _,page in ipairs(opened.pages)do for _,r in ipairs(page.recipes)do
 if r.product.slug=="gold" then gold=r end
 if r.product.slug=="iron_ore" then oreForGold=r end
 if r.product.slug=="fixture_bare_tool" then bare=r end
 if r.product.slug=="planks" and #r.ingredients==2 then barter=r end
end end
assert(gold and oreForGold and barter and not gold.unavailable and not oreForGold.unavailable and not barter.unavailable)
assert(inventory.Grant(a,{[3]=3}))
assert(buy(a,opened.session,gold.offerKey,4).ok and count(a,61)==3 and count(a,3)==0)
assert(buy(a,opened.session,oreForGold.offerKey,5).ok and count(a,3)==3 and count(a,61)==0)
assert(buy(a,opened.session,gold.offerKey,6).ok and count(a,61)==3 and count(a,3)==0)
local goldStack; for _,r in ipairs(data(a).items)do if r.itemId==61 then goldStack=r end end
assert(goldStack and goldStack.kind=="currency" and goldStack.instanceId==nil and not goldStack.equippable)
assert(buy(a,opened.session,barter.offerKey,7).error=="owned_items_locked" and count(a,61)==3 and count(a,39)==1)
assert(inventory.Grant(a,axeCost)); assert(buy(a,opened.session,axe.offerKey,8).ok and count(a,39)==2)
local traded=buy(a,opened.session,barter.offerKey,9)
assert(traded.ok and buy(a,opened.session,barter.offerKey,9)==traded)
assert(count(a,61)==1 and count(a,39)==1 and count(a,2)==5 and a.Character:GetAttribute("EquippedItemInstanceId")==slot.instanceId)
local offerBook=module("ShopOfferBook")
local function legacyWallet(slug)
 if slug=="wallet_fixture" then return {id=71,slug=slug,kind="currency",subtype="wallet"} end
 return catalog.GetBySlug(slug)
end
local bad, stale, wallet, impossible =
 {product={slug="gold",count=3},ingredients={{slug="iron_ore",count=0}}},
 {product={slug="missing_fixture",count=3},ingredients={{slug="iron_ore",count=3}}},
 {product={slug="wallet_fixture",count=1},ingredients={{slug="iron_ore",count=3}}},
 {product={slug="gold",count=3},ingredients={{slug="iron_ore",count=600000},{slug="iron_ore",count=600000}}}
local availability,plans=offerBook.Build({pages={{recipes={bad,stale,wallet,impossible}}}},
 {GetBySlug=legacyWallet},{writable=true,currency=true,uniqueCredit=true,uniqueDebit=true},function()return true end)
assert(availability[1].recipes[1].unavailable=="invalid_offer" and plans["1:2"].error=="unpublished_offer")
assert(plans["1:3"].error=="unsupported_offer" and plans["1:4"].error=="invalid_offer")
assert(count(a,61)==1 and count(a,39)==1 and count(a,2)==5)
assert(bare and bare.unavailable==nil and buy(a,opened.session,bare.offerKey,10).ok)
assert(count(a,901)==1 and count(a,2)==4)
local bareOwned; for _,row in ipairs(data(a).items)do if row.itemId==901 then bareOwned=row end end
assert(bareOwned and bareOwned.instanceId and bareOwned.name=="Unillustrated Tool" and bareOwned.iconKey=="" and not bareOwned.equippable)
assert(choose(a,bareOwned.instanceId).error=="item_equipment_unavailable" and count(a,901)==1)
assert(choose(a,"",nil,"obsolete").error=="equipment_changed")
assert(not choose(a,"",obj("Model"),slot.instanceId).ok and a.Character:GetAttribute("EquippedItemInstanceId")==slot.instanceId)
assert(choose(a,"",nil,slot.instanceId).ok and a.Character:GetAttribute("EquippedItemInstanceId")==nil)
assert(count(a,39)==1 and count(a,901)==1)
for _,row in ipairs(data(a).items)do if row.itemId==39 then assert(row.instanceId==slot.instanceId) end end
Players.PlayerRemoving:Fire(a)
local again=actor(17)
assert(#data(again).items==0 and not choose(again,slot.instanceId).ok and pgCalls==0)
local earning=actor(99)
progression.Attach(earning,earning.Character);assert(earning.Character:GetAttribute("Gold")==0)
assert(earning:GetAttribute("CharacterGold")==nil)
assert(accept(earning)=="accepted" and count(earning,61)==2 and earning.Character:GetAttribute("Gold")==2)
assert(accept(earning)=="accepted" and count(earning,61)==2)
local target=kill(earning);assert(count(earning,61)==5 and earning.Character:GetAttribute("Gold")==5)
module("ActorDamageSignals").Publish(earning.Character,target,10,10,true) -- duplicate server notification
assert(count(earning,61)==5 and earning:GetAttribute("CharacterXP")==7 and #cashNotices==0)
local receivedGold=0;for _,entry in ipairs(receives)do if entry[1]==earning and entry[2]==61 then receivedGold+=entry[3]end end
assert(receivedGold==5)
prompts[jimm](earning);local newShop=notices[#notices].data
assert(buy(earning,newShop.session,oreForGold.offerKey,1).ok and earning.Character:GetAttribute("Gold")==2)
assert(buy(earning,newShop.session,oreForGold.offerKey,1).ok and count(earning,61)==2)
assert(buy(earning,newShop.session,gold.offerKey,2).ok and count(earning,61)==5 and earning.Character:GetAttribute("Gold")==5)
respawn(earning);progression.Attach(earning,earning.Character)
assert(earning.Character:GetAttribute("Gold")==5 and count(earning,61)==5 and earning:GetAttribute("CharacterGold")==nil)
Players.PlayerRemoving:Fire(earning)
local rejoined=actor(99);progression.Attach(rejoined,rejoined.Character)
assert(rejoined.Character:GetAttribute("Gold")==0 and count(rejoined,61)==0 and accept(rejoined)=="accepted" and count(rejoined,61)==2)
local full=actor(100);progression.Attach(full,full.Character)
local oreSize=catalog.Get(3).maxStack
assert(inventory.Grant(full,{[3]=30*oreSize}))
kill(full);assert(count(full,61)==0 and full.Character:GetAttribute("Gold")==0 and full:GetAttribute("CharacterXP")==7)
local warnedFull=false;for _,event in ipairs(notices)do if event.player==full and event.data.full==true then warnedFull=true end end
assert(warnedFull)
local restricted=actor(101);progression.Attach(restricted,restricted.Character)
assert(inventory.Grant(restricted,{[3]=27*oreSize}))
local denied,reason=accept(restricted);assert(denied=="failed" and reason=="quest_gold_unavailable" and count(restricted,61)==0)
assert(inventory.Take(restricted,{[3]=oreSize}));assert(accept(restricted)=="accepted" and count(restricted,61)==2)
assert(accept(restricted)=="accepted" and count(restricted,61)==2 and #cashNotices==0)
return true`].join('\n');
 assert.deepEqual(await vm.loadstring(code,'normal-studio-npc-purchase',true)(),[true]);
 console.log(liveRon ? 'PASS: actual Ron dialog grants 2 ore/planks/steel and 2 Gold, both 1-Gold Jimm offers, receipts, failed capacity and replay; '+(studio?'Studio VM':'runtime VM') : 'PASS: '+(studio?'Studio simulation':'non-Studio runtime')+(usesGold?'; auto stack, real Ron/Damage rewards, 3/3 Jimm purchase, HUD count/mixed costs/rollback/capacity/idempotency and reconnect.':'; legacy wallet fallback, no inventory currency ('+goldTemplate+(hasRoster?', roster':'')+').'));
} finally { vm.destroy(); }
