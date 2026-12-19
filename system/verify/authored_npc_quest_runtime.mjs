// Isolated Luau integration: actual NPC option flow, death notification and session inventory.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const checkout = new URL('../../', import.meta.url);
const read = p => { try { return readFileSync(new URL(p,checkout),'utf8') }
  catch(e) { if (!process.env.GAME1_QUEST_BASE_ROOT || e.code!=='ENOENT') throw e; return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,p),'utf8') } };
const modules = {};
const vm = await LuauState.createAsync();
for (const [name, dir] of Object.entries({
  NpcQuestFlow:'server/npc',NpcQuestRuntime:'server/npc',NpcDialogService:'server/npc',
  NpcInteractionPolicy:'server/npc',NpcCapabilityRegistry:'server/npc',ItemInventoryService:'server/inventory',
  ItemStackInventory:'server/inventory',OwnershipKind:'shared/items',ActorDamageSignals:'server/combat',ServerEventOrder:'server'
})) {
  const code=read('src/'+dir+'/'+name+'.luau');
  vm.loadstring(code,name,true);
  modules[name]=code;
}
vm.loadstring(read('src/client/npc/NpcDialogController.luau'),'dialog-client',true);
modules.AuthoredQuestCard = read('src/client/npc/AuthoredQuestCard.luau');
vm.loadstring(modules.AuthoredQuestCard,'quest-card',true);
vm.loadstring(read('src/server/monster/MonsterInitialAttributes.luau'),'placed-monster',true);
const bootstrap=`
local function signal()
    local calls={}
    return {Connect=function(_,f)table.insert(calls,f)end,
        Fire=function(_,...) for _,f in ipairs(calls) do f(...) end end}
end
local remotes, bound, history={}, {}, {}
local time,guid=100,0
local os={clock=function() return time end}
local function tree()
    local v={}
    v.Parent=v
    function v:WaitForChild(name) return setmetatable({key=name},{__index=v}) end
    return v
end
local t=tree()
local script={Parent=t}
local Players={PlayerRemoving=signal()}
local function actor(attrs)
    return {Parent=true,GetAttribute=function(_,n) return attrs[n] end, SetAttribute=function(_,n,value) attrs[n]=value end}
end
local function player()
    return {Character=actor({LifeState="Alive"}),Parent=Players,GetAttribute=function() return nil end}
end
local p,other=player(),player()
function Players:GetPlayerFromCharacter(c)
    return if p.Character==c then p elseif other.Character==c then other else nil
end
local Agent = {GenerateGUID=function()guid+=1;return "nonce"..guid end}
local game={GetService=function(_,n) return if n=="Players" then Players elseif n=="HttpService" then Agent else t end}
local function enum() return setmetatable({},{__index=function(_,key) return key end}) end
local Enum=setmetatable({},{__index=enum})
local UDim2={new=function()return {}end,fromOffset=function()return {}end}
local Instance={new=function(class)
    if class=="BindableEvent" then
        local e=signal()
        return {Event=e,Fire=function(_,...)e:Fire(...)end}
    end
    local obj={OnServerEvent=signal(),FireClient=function(_,who,view)
        table.insert(history,{owner=who,view=view})
    end}
    return setmetatable(obj,{__newindex=function(v,k,value)
        if k=="Name" then remotes[value]=v end
        rawset(v,k,value)
    end})
end}
local modules, loaded={}, {}
local function require(name)
    if type(name) == "table" then name = name.key end
    if not loaded[name] then loaded[name]=assert(modules[name],name)() end
    return loaded[name]
end
`;
const defs=`
local permissions={tradeable=true}
local templates = {[1]={kind="material",maxStack=5,permissions=permissions,slug="wood",name="Wood"},
    [2]={kind="material",maxStack=2,permissions=permissions,slug="planks",name="Planks"},
    [39]={kind="tool",subtype="equipment",maxStack=1,permissions=permissions,slug="axe",name="Axe"},
    [61]={kind="currency",subtype="stack",maxStack=5,permissions=permissions,slug="gold",name="Gold"}}
modules.ItemCatalog=function() return {Get=function(id)return templates[id]end} end
modules.GameOptions=function()return {CharacterCreationSettings=function()return {enabled=false} end} end
modules.StudioEconomyMode=function()return {SessionOwned=true,Enabled=false,SessionGoldItemId=61} end
local inventory=require("ItemStackInventory").Create(require("ItemCatalog"),2,function()return "unique-item-id" end,require("OwnershipKind"))
Players.PlayerRemoving:Connect(function(owner) inventory.Remove(owner) end)
local itemsCommitted=signal()
local heldReceipt
local holdNextReceipt=false
local function grant(who,items)
    local ok,_,reason=inventory.Apply({[who]={take={},give=items}})
    if ok then
        local stamp=require("ServerEventOrder").Next()
        if holdNextReceipt then
            heldReceipt={who,who.Character,items,stamp};holdNextReceipt=false
        else
            itemsCommitted:Fire(who,who.Character,items,stamp)
        end
    end
    return ok,reason
end
loaded.ItemInventoryService={Committed=itemsCommitted,Grant=grant}
local shopCount=0
loaded.ShopService={GetTitle=function(id)assert(id=="main");return "Smithy" end}
loaded.NpcInteractionPresentation={ContinueKey="go"}
local allow=true
loaded.NpcInteractionService={Start=function()end,IsAllowed=function()return allow end,
  Bind=function(npc,root,key,callback)bound[npc]={callback=callback,root=root} end}
loaded.DialogService={
    Role=function(id) if id=="shop" then return "smith",{nameKey="smith"} end end,
    Payload=function(id)
        if id=="shop" then return {actions={{type="open_shop",shopId="main"}},dialogKind="service"},"smith" end
    end,DisplayName=function()return "Smith" end,WithRoute=function(d)return d end,
}
local function def(id,giver,ender,steps,rewards)
    return {id=id,version=1,giverNpcId=giver,turnInNpcId=ender,title=id,description="",dialogs={offer="Offer"},objectives=steps,
        rewards={items=rewards or {}}}
end
local catalog={quests={},questDefinitions={},questPresentation={menu_named={title="Starter Supplies"}},
    assignments={shop="smith"},roles={smith={nameKey="smith"}}}
loaded.NpcSpawnRegistry={definitions={shop={assetSlug="warsmith",name="Smith"},talker={assetSlug="guard",name="Guard"}}}
catalog.questDefinitions.test=def("test","giver","shop",{
    {id="kill_a",type="kill",targetId="monster_001",count=2},
    {id="obtain_a",type="obtain",itemId=1,count=2},
    {id="talk_a",type="talk",targetId="talker",count=1},
},{{itemId=2,count=2},{itemId=61,count=1}})
catalog.questDefinitions.bad=def("bad","bad_npc",nil,{{id="wrong",type="possess",itemId=1,count=2}})
catalog.questDefinitions.unique=def("unique","new_tools",nil,{{id="get_axe",type="obtain",itemId=39,count=1}})
catalog.questDefinitions.direct=def("direct","direct_npc",nil,{},{{itemId=1,count=2},{itemId=61,count=1}})
catalog.questDefinitions.direct.completionMode="instant"
local named=def("menu_named","menu_npc",nil,{},{{itemId=61,count=1}})
named.completionMode="instant";named.dialogs.offer="The rewards are in this bag."
named.title=nil
local oldQuest=def("menu_old","menu_npc",nil,{},{{itemId=61,count=1}})
oldQuest.completionMode="instant";oldQuest.dialogs.offer="Old replica";oldQuest.title="Truncated old replica"
catalog.questDefinitions.menu_named=named
catalog.questDefinitions.menu_old=oldQuest
catalog.questDefinitions.invalid_direct=def("invalid_direct","invalid_direct_npc","different",{},{{itemId=61,count=1}})
catalog.questDefinitions.invalid_direct.completionMode="instant"
catalog.questDefinitions.multi=def("multi","multi_npc",nil,{
    {id="collect",type="obtain",items={{itemId=1,count=2},{itemId=2,count=2}}},
    {id="later",type="obtain",itemId=1,count=1}
})
catalog.questDefinitions.bad_items=def("bad_items","duplicate_items_npc",nil,{
    {id="bad",type="obtain",items={{itemId=1,count=2},{itemId=1,count=1}}}
})
catalog.questDefinitions.starter=def("starter","starter_npc",nil,{{id="first",type="obtain",itemId=1,count=1}})
catalog.questDefinitions.starter.startItems={{itemId=1,count=1},{itemId=61,count=1}}
loaded.NpcCatalog=catalog
require("NpcCapabilityRegistry").Register("open_shop",function()shopCount+=1 end)
local service=require("NpcDialogService")
service.Start()
local function npc(id)
    local m=actor({NpcSlug=id})
    local r={Position={}}
    return m,service.Bind(m,r,id)
end
local giver,a=npc("giver");local shop,b=npc("shop");local talker,c=npc("talker")
local notPublished,d=npc("bad_npc")
assert(a and b and c and not d)
local function view()
    local w=history[#history].view
    return w.view or w
end
local function prompt(n,who)
    time+=1
    bound[n].callback({player=who or p,npc=n,root=bound[n].root})
end
local function click(data,who)
    time+=1
    remotes.NpcInteractionSelect.OnServerEvent:Fire(who or p,data)
end
local function intent(name)
    for _,button in ipairs(view().options or {}) do if button.questIntent==name then return button.id end end
    error("missing " .. name)
end
local function viewQuest()
    for _,button in ipairs(view().options or {}) do
        if button.type=="authored_quest_view" then click(button.id);return end
    end
    error("missing quest")
end
loaded.Balance={Monster=function(id)if id=="monster_001" then return {nameEn="Ash beast",nameRu="Dust"} end end}
loaded.LanguageState={Current=function() return "en-us" end}
loaded.NpcText={Phrase=function(_,alt)return alt end,Name=function(_,_,alt)return alt or "NPC" end}
loaded.ShopUi={frame=function(parent,name)local o={};parent[name]=o;return o end,itemIcon=function()return {}end,text=function(parent)local o={};parent.nameLabel=o;return o end}
local card=require("AuthoredQuestCard")
local function cardTexts(quest)
    local widgets={}
    card.Mount(quest,function(name)local widget={};widgets[name]=widget;return widget end,widgets)()
    return widgets
end
local death=require("ActorDamageSignals")
local function killed(caster, target, amount)
    time+=1
    death.Publish((caster or p).Character,target,1,amount or 1,true)
end
local function monster(id)
    return actor({Game1MonsterRuntime=true,MonsterQuestTargetId=id,MonsterSlug="visual_placeholder"})
end

-- A giver preview is not AddQuest. No ender offer before Accept; normal shop direct entry remains.
prompt(shop);assert(shopCount==1)
killed(p,monster("monster_001"));assert(grant(p,{[1]=2}))
prompt(giver)
assert(view().authoredQuest.status=="offer" and view().authoredQuest.objectives[1].current==0)
assert(view().authoredQuest.rewards[2].itemId==61 and inventory.Count(p,61)==0)
local accept=intent("accept")
local preAccept=require("ServerEventOrder").Next()
local messages=#history
click(accept,other); assert(#history==messages)
allow=false;click(accept);assert(#history==messages);allow=true
click(accept)
assert(view().authoredQuest.status=="active" and view().authoredQuest.objectives[1].current==0)
local cardAfterAccept=cardTexts(view().authoredQuest)
assert(cardAfterAccept.QuestPhase.Text=="Current objective: 1/3")
assert(cardAfterAccept.QuestObjective_1.Text:find("Ash beast (0/2)",1,true))
assert(cardAfterAccept.QuestReward_2.Text:find("Gold",1,true))
click(accept);assert(view().authoredQuest.status=="active")
killed(other,monster("monster_001"));killed(p,monster("monster_003"));killed(p,monster("visual_placeholder"))
killed(p,monster("monster_001"),0)
local repeated=monster("monster_001")
killed(p,repeated);killed(p,repeated)
prompt(giver)
assert(view().authoredQuest.objectives[1].current==1)
assert(view().authoredQuest.objectives[2].current==0)
local count=#history;prompt(talker);assert(#history==count) -- wrong step
killed(p,monster("monster_001"))
itemsCommitted:Fire(p,p.Character,{[1]=2},preAccept) -- deferred delivery of a pre-Accept grant
assert(grant(p,{[1]=2}))
prompt(giver)
assert(view().authoredQuest.objectives[1].current==2 and view().authoredQuest.objectives[2].current==2)
prompt(talker);click(intent("talk"))
assert(view().authoredQuest.status=="ready") -- last Talk confirmation stays in the same card
assert(cardTexts(view().authoredQuest).QuestPhase.Text=="Turn in to: Smith")
prompt(giver);assert(view().authoredQuest.status=="ready" and view().authoredQuest.turnInNpc.actorKey=="actors.warsmith") -- giver not ender
for _,btn in ipairs(view().options) do assert(btn.questIntent~="claim") end
prompt(shop);viewQuest()
assert(view().authoredQuest.status=="ready")
local claim=intent("claim")
click(claim)
assert(view().authoredQuest.status=="ready") -- 2 distinct rewards cannot fit one free slot
assert(inventory.Count(p,2)==0 and inventory.Count(p,61)==0)
assert(inventory.Apply({[p]={take={[1]=4},give={}}}))
claim=intent("claim")
click(claim)
assert(view().authoredQuest.status=="completed")
assert(cardTexts(view().authoredQuest).QuestPhase.Text=="Quest completed")
click(claim);assert(inventory.Count(p,2)==2 and inventory.Count(p,61)==1)
local back
for _,btn in ipairs(view().options) do if btn.type=="authored_quest_back" then back=btn.id end end
assert(back); click(back)
assert(view().options[1].type=="open_shop");click(view().options[1].id)
assert(shopCount==2)
prompt(shop);assert(shopCount==3)
Players.PlayerRemoving:Fire(p)
assert(inventory.Count(p,2)==0 and inventory.Count(p,61)==0)
prompt(giver);assert(view().authoredQuest.status=="offer")
local toolNpc,boundToolNpc=npc("new_tools")
assert(boundToolNpc)
prompt(toolNpc);click(intent("accept"))
assert(grant(p,{[1]=1}))
assert(inventory.Purchase(p,{[1]=1},{[39]=1}))
itemsCommitted:Fire(p,p.Character,{[39]=1},require("ServerEventOrder").Next())
prompt(toolNpc);assert(view().authoredQuest.status=="ready" and inventory.Count(p,39)==1)

-- Instant reward: a read-only offer, no quest log entry or accept phase, and one authenticated selection.
Players.PlayerRemoving:Fire(p)
local direct,validDirect=npc("direct_npc")
local _,badDirect=npc("invalid_direct_npc")
assert(validDirect and not badDirect)
assert(grant(p,{[1]=5,[2]=2}))
prompt(direct)
local offer=view()
assert(offer.authoredQuest.status=="offer" and #offer.authoredQuest.objectives==0 and #offer.options==1)
assert(card.Label(offer.options[1])=="Take" and cardTexts(offer.authoredQuest).QuestObjectives==nil)
assert(offer.authoredQuest.title==nil and offer.authoredQuest.presentationTitle==nil)
assert(cardTexts(offer.authoredQuest).QuestInstantReply.Text=="Offer")
assert(cardTexts(offer.authoredQuest).QuestTitle.Text=="Reward dialogue")
assert(inventory.Count(p,61)==0)
local token=intent("claim_instant")
local seen=#history
click(token,other); assert(#history==seen)
allow=false;click(token);assert(#history==seen);allow=true
click(token)
assert(view().authoredQuest.status=="offer" and view().questFailure=="inventory_full")
assert(inventory.Count(p,1)==5 and inventory.Count(p,61)==0)
assert(inventory.Apply({[p]={take={[1]=5,[2]=2},give={}}}))
token=intent("claim_instant")
click(token)
assert(view().close==true and view().kind=="authored_quest_reply")
click(token)
assert(inventory.Count(p,1)==2 and inventory.Count(p,61)==1)
prompt(direct)
assert(view().authoredQuest.status=="completed" and #view().options==0)

-- Multiple immediate offers use explicit presentation names and never menu-label their replicas.
local menu,validMenu=npc("menu_npc")
assert(validMenu)
prompt(menu)
assert(not view().authoredQuest and #view().options==2)
local first, second=table.unpack(view().options)
assert(first.label=="Starter Supplies" and first.questCompletionMode=="instant" and card.Label(first)=="Starter Supplies")
assert(second.label==nil and second.questCompletionMode=="instant" and card.Label(second)=="Reward dialogue")
click(first.id)
assert(view().authoredQuest.id=="menu_named" and view().authoredQuest.text=="The rewards are in this bag.")
assert(view().authoredQuest.title==nil and view().authoredQuest.presentationTitle=="Starter Supplies")
assert(cardTexts(view().authoredQuest).QuestTitle.Text=="Starter Supplies")
assert(inventory.Count(p,61)==1) -- previewing another offer doesn't grant
local backToken
for _,option in ipairs(view().options) do if option.type=="authored_quest_back" then backToken=option.id end end
assert(backToken);click(backToken);click(view().options[2].id)
assert(view().authoredQuest.id=="menu_old" and view().authoredQuest.text=="Old replica"
    and view().authoredQuest.presentationTitle==nil)

-- Grouped Obtain progresses each required item separately, with no overflow into the next stage.
Players.PlayerRemoving:Fire(p)
local multi,validMulti=npc("multi_npc")
local _,invalidMulti=npc("duplicate_items_npc")
assert(validMulti and not invalidMulti)
prompt(multi)
local beforeAccept=require("ServerEventOrder").Next()
click(intent("accept"))
itemsCommitted:Fire(p,p.Character,{[1]=9,[2]=9},beforeAccept)
itemsCommitted:Fire(other,other.Character,{[1]=2,[2]=2},require("ServerEventOrder").Next())
itemsCommitted:Fire(p,p.Character,{[61]=1},require("ServerEventOrder").Next())
prompt(multi);assert(view().authoredQuest.objectives[1].items[1].current==0)
itemsCommitted:Fire(p,p.Character,{[1]=2147483647},require("ServerEventOrder").Next())
prompt(multi)
local group=view().authoredQuest.objectives[1]
assert(group.active and group.items[1].current==2 and group.items[2].current==0)
local text=cardTexts(view().authoredQuest).QuestObjective_1.Text
assert(text:find("Wood (2/2)",1,true) and text:find("Planks (0/2)",1,true))
itemsCommitted:Fire(p,p.Character,{[2]=1},require("ServerEventOrder").Next())
prompt(multi);assert(view().authoredQuest.objectives[1].items[2].current==1)
itemsCommitted:Fire(p,p.Character,{[1]=3,[2]=1},require("ServerEventOrder").Next())
prompt(multi)
assert(view().authoredQuest.objectives[2].active and view().authoredQuest.objectives[2].current==0)
itemsCommitted:Fire(p,p.Character,{[1]=1},require("ServerEventOrder").Next())
prompt(multi);assert(view().authoredQuest.status=="ready")

-- Source items are batched before the quest activates. Deferred delivery still cannot credit Obtain.
Players.PlayerRemoving:Fire(p)
local starter,validStarter=npc("starter_npc")
assert(validStarter)
assert(grant(p,{[1]=5,[2]=2}))
prompt(starter)
local startOffer=view().authoredQuest
assert(cardTexts(startOffer).QuestStartItem_1.Text:find("Wood",1,true))
token=intent("accept")
assert(inventory.Count(p,61)==0)
click(token)
assert(view().authoredQuest.status=="offer" and view().questFailure=="inventory_full")
assert(inventory.Count(p,1)==5 and inventory.Count(p,61)==0)
assert(inventory.Apply({[p]={take={[1]=5,[2]=2},give={}}}))
holdNextReceipt=true
token=intent("accept")
click(token)
assert(view().authoredQuest.status=="active" and view().authoredQuest.objectives[1].current==0)
assert(inventory.Count(p,1)==1 and inventory.Count(p,61)==1)
itemsCommitted:Fire(table.unpack(heldReceipt))
click(token)
prompt(starter)
assert(view().authoredQuest.objectives[1].current==0 and inventory.Count(p,61)==1)
assert(grant(p,{[1]=1}))
prompt(starter);assert(view().authoredQuest.status=="ready")
return true
`;

const activatedFile = process.env.GAME1_QUEST_ACTIVATED_MANIFEST;
function lua(value) {
  if (value === null || value === undefined) return 'nil';
  if (typeof value !== 'object') return JSON.stringify(value);
  return '{'+(Array.isArray(value)?value.map(lua):Object.entries(value).map(([k,v])=>'['+lua(k)+']='+lua(v))).join(',')+'}';
}
function activationTest() {
  const serialized=JSON.parse(readFileSync(activatedFile,'utf8')).properties.Value;
  const snapshot=JSON.parse(serialized);
  const started=snapshot.questDefinitions.quest_2;
  const kill=started.objectives[0], obtain=started.objectives[1], talk=started.objectives[2];
  assert.deepEqual(started.objectives.map(r=>r.type),['kill','obtain','talk']);
  assert.ok(started.giverNpcId !== started.turnInNpcId && talk.targetId !== started.giverNpcId && talk.targetId !== started.turnInNpcId);
  assert.deepEqual(started.rewards.items,[{itemId:2,count:2},{itemId:61,count:1}]);
  const spawn=JSON.parse(readFileSync(resolve(activatedFile,'..','npc-spawns.json'),'utf8'));
  const published= [
    'local serialized = '+lua(serialized),
    'local published = '+lua(snapshot),
    'Agent.JSONDecode=function(_,text)assert(text==serialized);return published end',
    'local find=t.WaitForChild',
    'function t:WaitForChild(n) return if n=="QuestDialogData" then {Value=serialized} else find(self,n) end',
    'loaded.NpcSpawnRegistry={definitions='+lua(spawn.npcDefinitions)+'}',
    'loaded.LanguageContract={Translate=function(_,key) return key end}',
    'loaded.QuestService={Route=function() return {},nil end}',
    'loaded.DialogService=nil',
    'modules.DialogService=function()\n'+read('src/server/npc/DialogService.luau')+'\nend',
    'local catalog=require("NpcCatalog")',
  ].join('\n');
  const setup=defs.split('-- A giver preview is not AddQuest.')[0]
    .replace(/local catalog=\{quests=.*?\nloaded\.NpcCatalog=catalog/s,published)
    .replaceAll('"giver"',lua(started.giverNpcId))
    .replaceAll('"talker"',lua(talk.targetId))
    .replaceAll('"shop"',lua(started.turnInNpcId))
    .replace('assert(id=="main")','assert(id=="village_blacksmith")');
  return setup+[
    'local killId, obtainId, obtainCount = '+[kill.targetId,obtain.itemId,obtain.count].map(lua).join(','),
    'prompt(shop);assert(shopCount==1)',
    'prompt(giver)',
    'for _, option in ipairs(view().options) do if option.label=='+lua(started.title)+' then click(option.id);break end end',
    'assert(view().authoredQuest.id=="quest_2" and view().authoredQuest.status=="offer")',
    'assert(view().authoredQuest.objectives[1].targetId==killId and view().authoredQuest.rewards[2].itemId==61)',
    'click(intent("accept"));assert(view().authoredQuest.status=="active" and view().authoredQuest.objectives[1].current==0)',
    'for _=1,'+kill.count+' do killed(p,monster(killId)) end',
    'assert(grant(p,{[obtainId]=obtainCount}))',
    'prompt(talker);assert(view().authoredQuest.text=='+lua(talk.dialogText)+')',
    'click(intent("talk"));assert(view().authoredQuest.status=="ready")',
    'assert(view().authoredQuest.turnInNpc.actorKey=="actors.warsmith")',
    'for _, button in ipairs(view().options) do assert(button.questIntent~="claim") end',
    'assert(inventory.Apply({[p]={take={[obtainId]=obtainCount},give={}}}))',
    'prompt(shop);viewQuest();local token=intent("claim");click(token)',
    'assert(view().authoredQuest.status=="completed")',
    'click(token);assert(inventory.Count(p,2)==2 and inventory.Count(p,61)==1)',
    'return true',
  ].join('\n');
}


const quickFile = process.env.GAME1_QUEST_QUICK_MANIFEST;
function quickTest() {
  const serialized=JSON.parse(readFileSync(quickFile,'utf8')).properties.Value;
  const snapshot=JSON.parse(serialized);
  const defsById=Object.values(snapshot.questDefinitions);
  const direct=defsById.find(row=>row.completionMode==='instant');
  const starter=defsById.find(row=>row.startItems?.length && row.objectives[0]?.items?.length>1);
  assert.ok(direct && starter && direct.giverNpcId===starter.giverNpcId);
  assert.deepEqual(direct.objectives,[]);
  assert.equal(direct.turnInNpcId,direct.giverNpcId);
  assert.equal(starter.turnInNpcId,starter.giverNpcId);
  const requirements=starter.objectives[0].items;
  const first=requirements[0], second=requirements[1];
  assert.ok(starter.startItems.some(row=>row.itemId===first.itemId));
  const spawn=JSON.parse(readFileSync(resolve(quickFile,'..','npc-spawns.json'),'utf8'));
  const jimm=Object.keys(snapshot.assignments).find(key=>snapshot.assignments[key]==='jimm');
  const incoming=[
    'local serialized = '+lua(serialized),
    'local published = '+lua(snapshot),
    'Agent.JSONDecode=function(_,text)assert(text==serialized);return published end',
    'local find=t.WaitForChild',
    'function t:WaitForChild(n) return if n=="QuestDialogData" then {Value=serialized} else find(self,n) end',
    'loaded.NpcSpawnRegistry={definitions='+lua(spawn.npcDefinitions)+'}',
    'loaded.LanguageContract={Translate=function(_,key) return key end}',
    'loaded.QuestService={Route=function() return {},nil end}',
    'loaded.DialogService=nil',
    'modules.DialogService=function()\n'+read('src/server/npc/DialogService.luau')+'\nend',
    'local catalog=require("NpcCatalog")',
  ].join('\n');
  const setup=defs.split('-- A giver preview is not AddQuest.')[0]
    .replace(/local catalog=\{quests=.*?\nloaded\.NpcCatalog=catalog/s,incoming)
    .replaceAll('"giver"',lua(direct.giverNpcId))
    .replaceAll('"shop"',lua(jimm))
    .replace('assert(a and b and c and not d)','assert(a and b and not d)')
    .replace('assert(id=="main")','assert(id=="village_blacksmith")');
  const countSpec=rows=>'{'+rows.map(row=>'['+row.itemId+']='+row.count).join(',')+'}';
  return setup+[
    'local direct,starter='+[direct,starter].map(lua).join(','),
    'local function choose(q)',
    '  prompt(giver)',
    '  if not view().authoredQuest then for _,option in ipairs(view().options) do if (q.completionMode=="instant" and option.questCompletionMode=="instant") or option.label==q.title and q.title~=nil then click(option.id);break end end end',
    '  assert(view().authoredQuest.id==q.id)',
    'end',
    'choose(direct)',
    'assert(view().authoredQuest.text==direct.dialogs.offer and #view().options==2)',
    'assert(#view().authoredQuest.objectives==0 and cardTexts(view().authoredQuest).QuestObjectives==nil)',
    'local directReward='+countSpec(direct.rewards.items),
    'for id in pairs(directReward) do assert(inventory.Count(p,id)==0) end',
    'local token=intent("claim_instant");click(token);assert(view().close==true);click(token)',
    'for id,n in pairs(directReward) do assert(inventory.Count(p,id)==n) end',
    'assert(inventory.Apply({[p]={take=directReward,give={}}}))',
    'choose(starter)',
    'assert(cardTexts(view().authoredQuest).QuestStartingItems.Text=="Given on acceptance")',
    'local source='+countSpec(starter.startItems),
    'for id in pairs(source) do assert(inventory.Count(p,id)==0) end',
    'holdNextReceipt=true;token=intent("accept");click(token)',
    'for id,n in pairs(source) do assert(inventory.Count(p,id)==n) end',
    'itemsCommitted:Fire(table.unpack(heldReceipt));click(token);prompt(giver)',
    'if not view().authoredQuest then for _,option in ipairs(view().options) do if option.label and option.label:find(starter.title,1,true) then click(option.id);break end end end',
    'local stage=view().authoredQuest.objectives[1];assert(stage.active and stage.items[1].current==0 and stage.items[2].current==0)',
    'assert(grant(p,{['+first.itemId+']='+first.count+'}))',
    'assert(inventory.Apply({[p]={take={['+first.itemId+']=inventory.Count(p,'+first.itemId+')},give={}}}))',
    'prompt(giver);if not view().authoredQuest then for _,option in ipairs(view().options) do if option.label and option.label:find(starter.title,1,true) then click(option.id);break end end end',
    'stage=view().authoredQuest.objectives[1];assert(stage.active and stage.items[1].current=='+first.count+' and stage.items[2].current==0)',
    'assert(grant(p,{['+second.itemId+']='+second.count+'}))',
    'prompt(giver);if not view().authoredQuest then for _,option in ipairs(view().options) do if option.label and option.label:find(starter.title,1,true) then click(option.id);break end end end',
    'stage=view().authoredQuest.objectives[1];assert(not stage.active and stage.items[2].current=='+second.count+')',
    'return true',
  ].join('\n');
}

try {
  const source=bootstrap+Object.entries(modules).map(([m,c])=>`\nmodules.${m}=function()\n${c}\nend\n`).join('')+defs;
  try { assert.deepEqual(await vm.loadstring(source,'npc-quest-runtime-v1',true)(),[true]); } catch(e) { const i=Number(String(e).match(/:(\d+):/)?.[1]); if(i) console.error(source.split('\n').slice(i-3,i+2).join('\n')); throw e; }
  if (activatedFile) {
    const n=read('src/server/npc/NpcCatalog.luau');
    const runtime=source.slice(0,source.length-defs.length)+'\nmodules.NpcCatalog=function()\n'+n+'\nend\n'+activationTest();
    try {assert.deepEqual(await vm.loadstring(runtime,'activated-exact-browser-quest',true)(),[true]);}
    catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(runtime.split('\n').slice(line-2,line+1));throw e;}
    console.log('PASS: exact browser/API activated StringValue, real NpcCatalog and runtime: giver→kill→obtain→talk→ender→Gold and item.');
  }
  if (quickFile) {
    const n=read('src/server/npc/NpcCatalog.luau');
    const runtime=source.slice(0,source.length-defs.length)+'\nmodules.NpcCatalog=function()\n'+n+'\nend\n'+quickTest();
    try {assert.deepEqual(await vm.loadstring(runtime,'activated-direct-and-source-items',true)(),[true]);}
    catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(runtime.split('\n').slice(line-2,line+1));throw e;}
    console.log('PASS: exact browser/API activated instant and starting gift/grouped Obtain through NpcCatalog and NPC flow.');
  }
  console.log('PASS: giver/turn-in authorization, preview without grants, active-only death/obtain/talk, once-only capacity-atomic claim, rejoin scope and untouched shop.');
} finally {vm.destroy();}
