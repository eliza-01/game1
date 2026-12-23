// Actual progression kill -> MonsterLoot -> production inventory stack+unique transaction.
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const mode=process.env.LOOT_MODE||'session';
const paths={
 ItemStackInventory:'server/inventory',OwnershipKind:'shared/items',RewardReceipts:'server/inventory',
 ItemInventoryService:'server/inventory',MonsterLoot:'server/monster',CharacterProgressionService:'server/character',
 ActorDamageSignals:'server/combat'
};
const pre=`
local function signal()
 local calls={}
 return {Connect=function(_,f)table.insert(calls,f);return {Disconnect=function()end} end,
 Fire=function(_,...) for _,f in ipairs(calls)do f(...)end end}
end
local remotes,notices,receipts={}, {}, {}
local function tree()
 local v={};v.Parent=v
 function v:WaitForChild(name)return setmetatable({key=name},{__index=v})end
 function v:FindFirstChild(name)return remotes[name]end
 return v
end
local t=tree()
local script={Parent=t}
local Players={PlayerRemoving=signal(),PlayerAdded=signal()}
local function actor(attrs)
 return {Parent=true,GetAttribute=function(_,n)return attrs[n]end,SetAttribute=function(_,n,x)attrs[n]=x end}
end
local p={Parent=Players,Character=actor({LifeState="Alive",AttackEndsAt=10})}
local pattrs={}
function p:IsA(c)return c=="Player"end
function p:GetAttribute(n)return pattrs[n]end
function p:SetAttribute(n,v)pattrs[n]=v end
function Players:GetPlayerFromCharacter(c) return if c==p.Character then p else nil end
function Players:GetPlayers()return {p}end
local typeof=function(o) if o==p then return "Instance" end return type(o)end
local guid=0
local http={GenerateGUID=function()guid+=1;return "item-"..guid end}
local rs=setmetatable({},{__index=t})
function rs:FindFirstChild(n) return remotes[n] end
local game={GetService=function(_,n)return if n=="Players" then Players elseif n=="HttpService" then http else rs end}
local Instance={new=function(class)
 if class=="BindableEvent" then local ev=signal();return {Event=ev,Fire=function(_,...)ev:Fire(...)end} end
 local o={Name="",class=class}
 function o:IsA(k)return self.class==k end
 function o:FindFirstChild(n)return remotes[n] end
 function o:WaitForChild(n)return setmetatable({key=n},{__index=t}) end
 function o:SetAttribute()end
 function o:FireClient(who,payload) if self.Name=="RewardReceipt" then table.insert(receipts,payload) else table.insert(notices,payload) end end
 return setmetatable(o,{__newindex=function(v,k,value) rawset(v,k,value);if k=="Parent" and v.Name~="" then remotes[v.Name]=v end end})
end}
local modules,loaded={},{}
local function require(ref)
 local name=if type(ref)=="table" then ref.key else ref
 if not loaded[name] then loaded[name]=assert(modules[name],name)()end
 return loaded[name]
end
local Random={new=function()return {NextNumber=function()return 49 end,NextInteger=function(_,lo,hi)return hi end}end}
local tick=0
local mode="${mode}"
`;
const defs=`
local templates={
 [1]={id=1,kind="material",maxStack=99,slug="wood"},
 [5]={id=5,kind="weapon",maxStack=1,slug="sword"},
 [61]={id=61,kind="currency",subtype="stack",maxStack=9999,slug="gold"},
 [99]={id=99,kind="material",maxStack=99,retired=true},
}
loaded.ItemCatalog={Get=function(id)return templates[id]end}
loaded.DevInventoryConfig={InventorySlots=3,StarterTypes={}}
loaded.StudioEconomyMode={Enabled=mode=="pg",SessionOwned=mode=="session",SessionGoldItemId=if mode=="session" then 61 else nil}
loaded.StudioOwnedInventory={Start=function()end}
loaded.OwnedInventorySession={Project=function(snapshot)return {items=snapshot.items}end}
loaded.WeaponEquipService={}
loaded.ServerEventOrder={Next=function()tick+=1;return tick end}
loaded.ConsumableUse={Resolve=function()return nil end}
loaded.CharacterHealing={}
loaded.WoodCarryService={Start=function()end,SetCount=function()end}
loaded.HouseKeys={Snapshot=function()return {}end}
loaded.GameOptions={CharacterCreationSettings=function()return {enabled=false}end}
loaded.CharacterCreationProfileStore={Get=function()return nil end}
local levelups=0
loaded.CharacterProgressionView={Publish=function(...)levelups+=1 end}
local testReward=0
loaded.GameplayTestLoadout={Get=function()return nil end,Reward=function()testReward+=1 end}
local tables={monster_0001={{itemId=1,min=2,max=2,chancePct=100},{itemId=5,min=1,max=1,chancePct=100},{itemId=61,min=2,max=7,chancePct=100}}}
loaded.Balance={MonsterLoot=function(id)return tables[id] or {} end,NormalizeXP=function(x)return tonumber(x)or 0 end,
 NormalizeGold=function(x)return tonumber(x)or 0 end,LevelForXP=function()return 1 end}
`;
const post=`
local inventory=require("ItemInventoryService");inventory.Start()
local loot=require("MonsterLoot")
local rollRng={NextNumber=function()return 49 end,NextInteger=function(_,lo,hi)return hi end}
tables.monster_0002={{itemId=1,min=2,max=4,chancePct=50},{itemId=5,min=1,max=1,chancePct=0}}
local result=assert(loot.Roll("monster_0002",rollRng));assert(result[1]==4 and result[5]==nil)
local edgeRng={NextNumber=function()return 50 end,NextInteger=function(_,lo)return lo end}
local edge=assert(loot.Roll("monster_0002",edgeRng));assert(next(edge)==nil)
local noChanceCall={NextNumber=function()error("chance boundary must not draw")end,
    NextInteger=function(_,lo)return lo end}
tables.monster_0006={{itemId=1,min=1,max=3,chancePct=100},{itemId=5,min=1,max=1,chancePct=0}}
local boundaries=assert(loot.Roll("monster_0006",noChanceCall));assert(boundaries[1]==1 and boundaries[5]==nil)
tables.monster_0002={{itemId=1,min=1,max=1,chancePct=100},{itemId=99,min=1,max=1,chancePct=100}}
local invalid,reason=loot.Roll("monster_0002",rollRng);assert(invalid==nil and reason=="invalid_loot_item")
tables.monster_0007={{itemId=61,min=1,max=1,chancePct=100}}
local goldRoll=assert(loot.Roll("monster_0007",rollRng));assert(goldRoll[61]==1)
tables.monster_0007[1].chancePct=50;assert(loot.Roll("monster_0007",rollRng)[61]==1 and loot.Roll("monster_0007",edgeRng)[61]==nil)
local progression=require("CharacterProgressionService");progression.Start();progression.Attach(p,p.Character)
local signals=require("ActorDamageSignals")
local function monster(id)
 return actor({Game1MonsterRuntime=true,MonsterBalanceId=id,RewardXP=10})
end
if mode=="pg" then
 local first=monster("monster_0001")
 signals.Publish(p.Character,first,10,10,true)
 assert(pattrs.CharacterXP==10 and pattrs.CharacterGold==7 and inventory.Count(p,61)==0 and inventory.Count(p,1)==0 and inventory.Count(p,5)==0)
 signals.Publish(p.Character,first,10,10,true);assert(pattrs.CharacterXP==10 and pattrs.CharacterGold==7)
 print("PASS PG unavailable fail-closed; XP preserved; no duplicate")
 return
end
if mode=="legacy" then
 tables.monster_0001={{itemId=1,min=2,max=2,chancePct=100},{itemId=61,min=2,max=7,chancePct=100}}
 local first=monster("monster_0001")
 signals.Publish(p.Character,first,10,10,true)
 assert(pattrs.CharacterXP==10 and pattrs.CharacterGold==7 and inventory.Count(p,61)==0 and inventory.Count(p,1)==2)
 signals.Publish(p.Character,first,10,10,true);assert(pattrs.CharacterXP==10 and pattrs.CharacterGold==7 and inventory.Count(p,61)==0 and inventory.Count(p,1)==2)
 tables.monster_0004={{itemId=5,min=1,max=1,chancePct=100}}
 signals.Publish(p.Character,monster("monster_0004"),10,10,true)
 assert(pattrs.CharacterXP==20 and inventory.Count(p,5)==0)
 tables.monster_0005={{itemId=1,min=301,max=301,chancePct=100}}
 signals.Publish(p.Character,monster("monster_0005"),10,10,true)
 assert(pattrs.CharacterXP==30 and notices[#notices].full==true and inventory.Count(p,1)==2)
 print("PASS legacy stack, unique fail-closed and oversized capacity")
 return
end
local first=monster("monster_0001")
signals.Publish(p.Character,first,10,10,true)
local snapshot=inventory.Snapshot(p)
assert(#snapshot==3 and inventory.Count(p,1)==2 and inventory.Count(p,5)==1 and inventory.Count(p,61)==7 and p.Character:GetAttribute("Gold")==7)
local unique=false; for _,row in ipairs(snapshot) do if row.instanceId then unique=true end end; assert(unique)
assert(#receipts==1 and receipts[1].source==nil and #receipts[1].items==3)
assert(pattrs.CharacterXP==10)
signals.Publish(p.Character,first,10,10,true)
assert(inventory.Count(p,1)==2 and inventory.Count(p,61)==7 and pattrs.CharacterXP==10 and #receipts==1)
-- Full bag and atomicity: existing stack has capacity but unique sword doesn't.
local second=monster("monster_0001")
signals.Publish(p.Character,second,10,10,true)
assert(inventory.Count(p,1)==2 and inventory.Count(p,5)==1 and inventory.Count(p,61)==7 and pattrs.CharacterXP==20)
assert(notices[#notices].full==true and #receipts==1)
signals.Publish(p.Character,second,10,10,true)
assert(pattrs.CharacterXP==20)
tables.monster_0003={{itemId=5,min=3,max=3,chancePct=100}}
local oversized=monster("monster_0003")
signals.Publish(p.Character,oversized,10,10,true)
assert(notices[#notices].full==true and inventory.Count(p,5)==1 and pattrs.CharacterXP==30)
local gp=actor({Game1MonsterRuntime=true,Game1GameplayTestOwner=123,MonsterBalanceId="monster_0001"})
signals.Publish(p.Character,gp,10,10,true);assert(testReward==1 and pattrs.CharacterXP==30)
local npc=actor({Game1MonsterRuntime=false,MonsterBalanceId="monster_0001",RewardXP=10})
signals.Publish(p.Character,npc,10,10,true);assert(pattrs.CharacterXP==30)
local noKill=monster("monster_0001");signals.Publish(p.Character,noKill,10,10,false)
assert(pattrs.CharacterXP==30)
print("PASS kill->loot actual stack+unique inventory, full atomic, duplicate, receipt, GP/NPC and chance")
`;
let program=pre;
for(const [name,path] of Object.entries(paths)){
 const body=readFileSync(`src/${path}/${name}.luau`,'utf8');
 program+=`\nmodules["${name}"]=function()\n${body}\nend\n`;
}
program+=defs+post;
const state=await LuauState.createAsync({print:(...args)=>console.log(...args),warn:(...args)=>console.log(...args)});
const run=state.loadstring(program,'monster-loot-production',true);await run();state.destroy();
