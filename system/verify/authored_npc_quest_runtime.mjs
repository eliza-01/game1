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
  DialogService:'server/npc',NpcQuestFlow:'server/npc',NpcQuestRuntime:'server/npc',NpcDialogService:'server/npc',NpcPlacedRole:'server/npc',
  QuestGuideDestination:'server/npc',
  NpcInteractionPolicy:'server/npc',NpcCapabilityRegistry:'server/npc',ItemInventoryService:'server/inventory',
  ItemStackInventory:'server/inventory',OwnershipKind:'shared/items',ActorDamageSignals:'server/combat',ServerEventOrder:'server'
})) {
  const code=read('src/'+dir+'/'+name+'.luau');
  vm.loadstring(code,name,true);
  modules[name]=code;
}
vm.loadstring(read('src/client/npc/NpcDialogController.luau'),'dialog-client',true);
modules.AuthoredQuestCard = read('src/client/npc/AuthoredQuestCard.luau');
modules.QuestJournalCopy = read('src/client/npc/QuestJournalCopy.luau');
vm.loadstring(modules.AuthoredQuestCard,'quest-card',true);
vm.loadstring(read('src/server/monster/MonsterInitialAttributes.luau'),'placed-monster',true);
const bootstrap=`
local function signal()
    local calls={}
    return {Connect=function(_,f)table.insert(calls,f)end,
        Fire=function(_,...) for _,f in ipairs(calls) do f(...) end end}
end
local remotes, bound, history, guidance, journalSignals={}, {}, {}, {}, {}
local world={NPCs={},Monsters={}}
local workspace={FindFirstChild=function(_,key) if world[key] then return {GetChildren=function()return world[key]end} end end}
local mt={}
local Vector3={new=function(x,y,z)return setmetatable({X=x,Y=y,Z=z},mt)end}
mt.__sub=function(a,b)return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
mt.__index={Dot=function(a,b)return a.X*b.X+a.Y*b.Y+a.Z*b.Z end}
local function part(p)
    local pos=if p then Vector3.new(p.x,p.y,p.z) else Vector3.new(0,0,0)
    return {Position=pos,IsA=function(_,class)return class=="BasePart" end}
end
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
    return {Parent=true,GetAttribute=function(_,n) return attrs[n] end, SetAttribute=function(_,n,value) attrs[n]=value end,
        FindFirstChild=function()return part()end,IsA=function(_,class)return class=="Model" end}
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
        if view.kind=="authored_quest_guide" then table.insert(guidance,{owner=who,view=view})
        elseif view.kind=="authored_quest_journal" then table.insert(journalSignals,{owner=who,view=view})
        else table.insert(history,{owner=who,view=view}) end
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
loaded.MonsterSpawnRegistry={records={}}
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
local function def(id,giver,ender,steps,rewards)
    return {id=id,version=1,giverNpcId=giver,turnInNpcId=ender,title=id,description="",dialogs={offer="Offer"},objectives=steps,
        rewards={items=rewards or {}}}
end
local catalog={schemaVersion=3,questDefinitions={},questPresentation={menu_named={title="Starter Supplies"}},
    roles={smith={nameKey="smith",shopId="main"},buffer={nameKey="buffer",bufferId="buffer_001"},mixed={nameKey="mixed",shopId="main",bufferId="buffer_001"}},buffers={buffer_001={title="Buffs"}}}
loaded.NpcSpawnRegistry={definitions={shop={assetSlug="warsmith",name="Smith"},talker={assetSlug="guard",name="Guard"}},
    records={{npcDefinitionId="shop",monsterSlug="warsmith",roleId="smith"},{npcDefinitionId="talker",monsterSlug="guard"}}}
loaded.LanguageContract={Translate=function(_,key) if key=="smith" then return "Smith" end; return key end}
catalog.questDefinitions.test=def("test","giver","shop",{
    {id="kill_a",type="kill",targetId="monster_0001",count=2},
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
local bufferCount=0
require("NpcCapabilityRegistry").Register("open_buffer",function(_,_,action) assert(action.bufferId=="buffer_001");bufferCount+=1 end)
local service=require("NpcDialogService")
service.Start()
local function npc(id)
    local records=loaded.NpcSpawnRegistry
    local definition=records.definitions[id]
    local slug=if definition then definition.assetSlug else id
    local selected
    for _,record in ipairs(records.records or {}) do if record.npcDefinitionId==id then selected=record;break end end
    local m=actor({NpcSlug=slug})
    local r=part(selected and selected.position)
    if selected then
        m.PrimaryPart=r
        m:SetAttribute("LifeState","Alive");m:SetAttribute("Game1NpcRuntime",true)
        m:SetAttribute("NpcDefinitionId",id);m:SetAttribute("SpawnId",selected.spawnId)
        table.insert(world.NPCs,m)
    end
    return m,service.Bind(m,r,id,selected)
end
local giver,a=npc("giver");local shop,b=npc("shop");local talker,c=npc("talker")
local notPublished,d=npc("bad_npc")
assert(a and b and c and not d)
local function view()
    local w=history[#history].view
    return w.view or w
end
local function journal(action,id,who,trackingRevision)
    time+=.25
    return remotes.NpcQuestJournal.OnServerInvoke(who or p,action,id,trackingRevision)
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
loaded.Balance={Monster=function(id)if id=="monster_0001" then return {nameEn="Ash beast",nameRu="Dust"} end end}
loaded.LanguageState={Current=function() return "en-us" end}
loaded.NpcText={Phrase=function(_,alt)return alt end,Name=function(_,_,alt)return alt or "NPC" end}
loaded.ShopUi={frame=function(parent,name)local o={};parent[name]=o;return o end,itemIcon=function()return {}end,text=function(parent)local o={};parent.nameLabel=o;return o end}
local card=require("AuthoredQuestCard")
local copy=require("QuestJournalCopy")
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

-- A giver preview is not AddQuest. Journal never projects an unopened definition or creates a guide.
local blank=journal("snapshot")
assert(blank.ready and blank.revision==0 and blank.activeTotal==0 and blank.completedTotal==0 and #blank.quests==0)
assert(not journal("detail","test").quest and not journal("track","test").ok and #journalSignals==0)
assert(journal("detail","test",other).error=="quest_unavailable")
prompt(shop);assert(shopCount==1)
killed(p,monster("monster_0001"));assert(grant(p,{[1]=2}))
prompt(giver)
assert(view().authoredQuest.status=="offer" and view().authoredQuest.objectives[1].current==0)
assert(view().authoredQuest.rewards[2].itemId==61 and inventory.Count(p,61)==0)
assert(view().authoredQuest.finalRewards[2].itemId==61
    and #view().authoredQuest.actionPayout==0 and not view().authoredQuest.actionPayoutIsFinal)
local accept=intent("accept")
local preAccept=require("ServerEventOrder").Next()
local messages=#history
click(accept,other); assert(#history==messages)
allow=false;click(accept);assert(#history==messages);allow=true
click(accept)
assert(view().authoredQuest.status=="active" and view().authoredQuest.objectives[1].current==0)
assert(view().authoredQuest.actionPayout==nil and view().authoredQuest.finalRewards[2].itemId==61)
local startedJournal=journal("snapshot")
assert(startedJournal.trackedQuestId=="test" and startedJournal.activeTotal==1 and startedJournal.completedTotal==0)
assert(startedJournal.quests[1].id=="test" and startedJournal.quests[1].status=="active")
assert(startedJournal.quests[1].objectiveIndex==1 and startedJournal.quests[1].objectiveTotal==3)
assert(startedJournal.quests[1].currentCount==0 and startedJournal.quests[1].currentGoal==2)
local nextKill=startedJournal.quests[1].currentObjective
assert(nextKill.type=="kill" and nextKill.targetId=="monster_0001" and nextKill.current==0 and nextKill.count==2)
assert(not startedJournal.quests[1].objectives and #journal("snapshot",nil,other).quests==0)
local firstDetail=journal("detail","test")
assert(firstDetail.revision==startedJournal.revision and firstDetail.quest.objectives[1].targetId=="monster_0001")
assert(firstDetail.quest.objectives[3].status=="pending" and firstDetail.quest.objectives[3].text==nil)
assert(journalSignals[#journalSignals].owner==p and journalSignals[#journalSignals].view.revision==startedJournal.revision)
local cardAfterAccept=cardTexts(view().authoredQuest)
assert(cardAfterAccept.QuestPhase.Text=="") -- active-step ordinal is not gameplay progress
assert(cardAfterAccept.QuestNextObjective.Text:find("Do: Defeat: Ash beast",1,true)
    and cardAfterAccept.QuestNextObjective.Text:find("0/2",1,true))
assert(cardAfterAccept.QuestReward_2.nameLabel.Text:find("Gold",1,true)
    and cardAfterAccept.QuestExchangeGive==nil)
click(accept);assert(view().authoredQuest.status=="active")
killed(other,monster("monster_0001"));killed(p,monster("monster_0003"));killed(p,monster("visual_placeholder"))
killed(p,monster("monster_0001"),0)
local repeated=monster("monster_0001")
killed(p,repeated);killed(p,repeated)
local progressedJournal=journal("snapshot")
assert(progressedJournal.revision==startedJournal.revision+1 and progressedJournal.quests[1].currentCount==1)
assert(journal("detail","test").quest.objectives[1].current==1)
assert(journalSignals[#journalSignals].view.revision==progressedJournal.revision)
prompt(giver)
assert(view().authoredQuest.objectives[1].current==1)
assert(view().authoredQuest.objectives[2].current==0)
local count=#history;prompt(talker);assert(#history==count) -- wrong step
killed(p,monster("monster_0001"))
itemsCommitted:Fire(p,p.Character,{[1]=2},preAccept) -- deferred delivery of a pre-Accept grant
assert(grant(p,{[1]=2}))
prompt(giver)
assert(view().authoredQuest.objectives[1].current==2 and view().authoredQuest.objectives[2].current==2)
prompt(talker);click(intent("talk"))
assert(view().authoredQuest.status=="ready") -- last Talk confirmation stays in the same card
local readyJournal=journal("detail","test")
assert(readyJournal.quest.status=="ready" and readyJournal.quest.turnInNpc.actorKey=="actors.warsmith")
local readySummary=journal("snapshot")
assert(readySummary.quests[1].turnInNpcId=="shop" and readySummary.quests[1].turnInNpc.actorKey=="actors.warsmith")
assert(not readySummary.quests[1].currentObjective)
assert(readyJournal.quest.objectives[3].status=="completed" and readyJournal.quest.rewards[2].itemId==61)
assert(journal("track","test").revision==readyJournal.revision) -- reselecting does not duplicate guide/events
assert(cardTexts(view().authoredQuest).QuestNextObjective.Text=="Do: Turn in to: Smith")
prompt(giver);assert(view().authoredQuest.status=="ready" and view().authoredQuest.turnInNpc.actorKey=="actors.warsmith") -- giver not ender
for _,btn in ipairs(view().options) do assert(btn.questIntent~="claim") end
prompt(shop);viewQuest()
assert(view().authoredQuest.status=="ready")
local claimView=view().authoredQuest
local claimCard=cardTexts(claimView)
assert(claimView.actionPayoutIsFinal and claimView.actionPayout[2].itemId==61
    and claimCard.QuestRewards==nil and claimCard.QuestExchangeGive.Text=="You'll receive now")
local claim=intent("claim")
click(claim)
assert(view().authoredQuest.status=="ready") -- 2 distinct rewards cannot fit one free slot
assert(inventory.Count(p,2)==0 and inventory.Count(p,61)==0)
assert(inventory.Apply({[p]={take={[1]=4},give={}}}))
claim=intent("claim")
click(claim)
assert(view().authoredQuest.status=="completed")
local completedJournal=journal("track","test")
assert(not completedJournal.ok and completedJournal.activeTotal==0 and completedJournal.completedTotal==1)
assert(not completedJournal.trackedQuestId and completedJournal.quests[1].status=="completed")
assert(cardTexts(view().authoredQuest).QuestPhase.Text=="Quest completed")
click(claim);assert(inventory.Count(p,2)==2 and inventory.Count(p,61)==1)
local back
for _,btn in ipairs(view().options) do if btn.type=="authored_quest_back" then back=btn.id end end
assert(back); click(back)
assert(view().options[1].type=="open_shop");click(view().options[1].id)
assert(shopCount==2)
prompt(shop);assert(shopCount==3)
local records=loaded.NpcSpawnRegistry.records
for _,role in ipairs({"buffer","mixed"}) do loaded.NpcSpawnRegistry.definitions[role]={assetSlug="guard",name=role};table.insert(records,{npcDefinitionId=role,monsterSlug="guard",roleId=role}) end
local onlyBuffer,bufBound=npc("buffer");local mixed,mixedBound=npc("mixed");assert(bufBound and mixedBound)
local prior=#history;prompt(onlyBuffer);assert(bufferCount==1 and #history==prior)
prompt(mixed);assert(#view().options==2 and view().options[1].type=="open_shop" and view().options[2].type=="open_buffer")
click(view().options[2].id);assert(bufferCount==2)
prompt(mixed);click(view().options[1].id);assert(shopCount==4)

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
assert(offer.authoredQuest.actionPayoutIsFinal and offer.authoredQuest.finalRewards[1].itemId==1
    and offer.authoredQuest.actionPayout[2].itemId==61 and offer.authoredQuest.exchange==nil)
assert(card.Label(offer.options[1])=="Take" and cardTexts(offer.authoredQuest).QuestObjectives==nil)
assert(offer.authoredQuest.title==nil and offer.authoredQuest.presentationTitle==nil)
assert(offer.authoredQuest.text=="Offer" and copy.Title(offer.authoredQuest)=="Reward dialogue")
local instantCard=cardTexts(offer.authoredQuest)
assert(instantCard.QuestTitle==nil and instantCard.QuestRewards==nil
    and instantCard.QuestExchangeGive_2.nameLabel.Text:find("Gold",1,true))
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
assert(copy.Title(view().authoredQuest)=="Starter Supplies" and cardTexts(view().authoredQuest).QuestTitle==nil)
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
local groupedJournal=journal("snapshot")
assert(groupedJournal.quests[1].currentCount==1 and groupedJournal.quests[1].currentGoal==2)
local nextGroup=groupedJournal.quests[1].currentObjective
assert(nextGroup.type=="obtain" and nextGroup.grouped and nextGroup.current==1 and nextGroup.count==2)
assert(journal("detail","multi").quest.objectives[1].items[2].current==0)
local text=cardTexts(view().authoredQuest).QuestNextObjective.Text
assert(text:find("Wood 2/2",1,true) and text:find("Planks 0/2",1,true))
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
assert(not startOffer.actionPayoutIsFinal and #startOffer.finalRewards==0
    and #startOffer.actionPayout==2 and startOffer.actionPayout[2].itemId==61 and startOffer.exchange==nil)
assert(cardTexts(startOffer).QuestExchangeGive_1.nameLabel.Text:find("Wood",1,true))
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
prompt(giver);click(intent("accept"))
local competing=journal("snapshot")
assert(competing.trackedQuestId=="test" and competing.activeTotal==2)
local navBefore=#guidance
local picked=journal("track","starter")
assert(picked.ok and picked.revision==competing.revision+1 and picked.trackedQuestId=="starter" and picked.quests[1].status=="ready")
assert(#guidance==navBefore+1 and guidance[#guidance].owner==p and guidance[#guidance].view.revision==picked.revision)
assert(not journal("track","starter",other).ok and not journal("detail","starter",other).quest)
assert(#guidance==navBefore+1 and journal("track","starter").revision==picked.revision)
local onTest=journal("track","test")
assert(onTest.trackedQuestId=="test" and #guidance==navBefore+2)
assert(not journal("untrack","starter",nil,picked.trackingRevision).ok)
assert(not journal("untrack","test",other,onTest.trackingRevision).ok)
assert(journal("untrack","test").error=="journal_request_invalid" and #guidance==navBefore+2)
local off=journal("untrack","test",nil,onTest.trackingRevision)
assert(off.ok and off.trackingMuted and not off.trackedQuestId and off.activeTotal==2)
assert(off.trackingRevision==onTest.trackingRevision+1 and off.revision==onTest.revision+1)
local stop=guidance[#guidance].view
assert(#guidance==navBefore+3 and stop.muted and not stop.tracking and not stop.target and stop.revision==off.revision)
local retry=journal("untrack","test",nil,onTest.trackingRevision)
assert(retry.ok and retry.revision==off.revision and #guidance==navBefore+3)
killed(p,monster("monster_0001"))
assert(journal("detail","test").quest.objectives[1].current==1 and #guidance==navBefore+3)
prompt(starter);click(intent("claim"))
assert(journal("detail","starter").quest.status=="completed")
local during=journal("snapshot")
assert(during.trackingMuted and during.trackingRevision==off.trackingRevision and #guidance==navBefore+3)
assert(not journal("track","starter").ok and not journal("untrack","starter",nil,off.trackingRevision).ok)
local resumed=journal("track","test")
assert(resumed.ok and resumed.trackedQuestId=="test" and not resumed.trackingMuted)
assert(#guidance==navBefore+4 and guidance[#guidance].view.tracking and not guidance[#guidance].view.muted)
assert(not journal("untrack","test",nil,onTest.trackingRevision).ok)
assert(journal("snapshot").trackedQuestId=="test" and #guidance==navBefore+4)
Players.PlayerRemoving:Fire(p)
local rejoin=journal("snapshot")
assert(rejoin.revision==0 and rejoin.trackingRevision==0 and not rejoin.trackingMuted and #rejoin.quests==0)
-- The display cap is history-only and explicit, with no manufactured completion.
local defs={}
for i=1,23 do
    local key="history_"..tostring(i)
    local row=def(key,"giver",nil,{},{{itemId=2,count=1}})
    row.completionMode="instant"
    defs[key]=row
end
local past=require("NpcQuestFlow").Create(defs,function()return true end,function()return true end,
    function()return true end,function()return 1 end)
for i=1,23 do assert(past.Perform(other,"giver","history_"..tostring(i),"claim_instant",i)) end
local historySummary=past.Journal(other)
assert(historySummary.completedTotal==23 and historySummary.activeTotal==0 and #historySummary.quests==20)
assert(historySummary.quests[1].id=="history_23" and historySummary.quests[20].id=="history_4")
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
    'loaded.NpcSpawnRegistry={definitions='+lua(spawn.npcDefinitions)+',records='+lua(Object.values(spawn.records))+'}',
    'loaded.LanguageContract={Translate=function(_,key) return key end}',
    'loaded.DialogService=nil',
    'modules.DialogService=function()\n'+read('src/server/npc/DialogService.luau')+'\nend',
    'local catalog=require("NpcCatalog")',
  ].join('\n');
  const monsterSpawns=JSON.parse(read('src/server/monster/MonsterSpawnRegistry.luau').match(/\[==\[(.*?)\]==\]/s)[1]).records;
  const chooseMonster=monsterSpawns.find(rec=>rec.balanceId===kill.targetId&&rec.enabled!==false&&rec.placeId===0);
  assert.ok(chooseMonster,'real fixture kill target must be an authored population');
  const useMonster='loaded.MonsterSpawnRegistry={records='+lua(monsterSpawns)+'}';
  const authoredTalk=Object.values(spawn.records).find(rec=>rec.npcDefinitionId===talk.targetId);
  const authoredTurnIn=Object.values(spawn.records).find(rec=>rec.npcDefinitionId===started.turnInNpcId);
  assert.ok(authoredTalk&&authoredTurnIn);
  const setup=defs.split('-- A giver preview is not AddQuest.')[0]
    .replace('loaded.MonsterSpawnRegistry={records={}}',useMonster)
    .replace(/local catalog=\{schemaVersion=3.*?\nloaded\.NpcCatalog=catalog/s,published)
    .replaceAll('"giver"',lua(started.giverNpcId))
    .replaceAll('"talker"',lua(talk.targetId))
    .replaceAll('"shop"',lua(started.turnInNpcId))
    .replace('assert(id=="main")','assert(id=="village_blacksmith")');
  return setup+[
    'local killId, obtainId, obtainCount = '+[kill.targetId,obtain.itemId,obtain.count].map(lua).join(','),
    'prompt(shop);assert(shopCount==1)',
    'prompt(giver)',
    'for _, option in ipairs(view().options) do if option.label=='+lua(started.title)+' then click(option.id);break end end',
    'assert(view().authoredQuest.id=="quest_2" and view().authoredQuest.status=="offer" and #guidance==0)',
    'assert(view().authoredQuest.objectives[1].targetId==killId and view().authoredQuest.rewards[2].itemId==61)',
    'local function guided(i,point,tracking)',
    '  assert(#guidance==i and guidance[i].owner==p and guidance[i].view.tracking==tracking)',
    '  local data=guidance[i].view; if i>1 then assert(data.revision>guidance[i-1].view.revision) end',
    '  if point then assert(data.target and data.target.X==point.x and data.target.Y==point.y and data.target.Z==point.z) else assert(data.target==nil) end',
    'end',
    'local live='+lua(chooseMonster)+';local actual=monster(killId);actual:SetAttribute("LifeState","Alive");actual:SetAttribute("SpawnId",live.spawnId);actual.PrimaryPart=part(live.position);table.insert(world.Monsters,actual)',
    'click(intent("accept"));assert(view().authoredQuest.status=="active" and view().authoredQuest.objectives[1].current==0)',
    'local jd=journal("detail","quest_2");assert(jd.quest.description==catalog.questDefinitions.quest_2.description and jd.quest.objectives[1].targetId==killId)',
    'assert(jd.quest.objectives[3].status=="pending" and jd.quest.objectives[3].text==nil and not journal("detail","quest_2",other).quest)',
    'guided(1,live.position,true);killed(other,monster(killId));killed(p,monster("wrong_visual_slug"));guided(1,live.position,true)',
    'for _=1,'+kill.count+' do killed(p,monster(killId)) end',
    'guided(2,nil,true)', 
    'assert(grant(p,{[obtainId]=obtainCount}))',
    'local j2=journal("detail","quest_2");assert(j2.revision>jd.revision and j2.quest.objectives[2].current==obtainCount and j2.quest.objectives[3].status=="active")',
    'assert(j2.quest.objectives[3].npc.actorKey and j2.quest.objectives[3].text=='+lua(talk.dialogText)+')',
    'guided(3,'+lua(authoredTalk.position)+',true)',
    'prompt(talker);assert(view().authoredQuest.text=='+lua(talk.dialogText)+');guided(3,'+lua(authoredTalk.position)+',true)',
    'click(intent("talk"));assert(view().authoredQuest.status=="ready");guided(4,'+lua(authoredTurnIn.position)+',true)',
    'assert(view().authoredQuest.turnInNpc.actorKey=="actors.warsmith")',
    'for _, button in ipairs(view().options) do assert(button.questIntent~="claim") end',
    'assert(inventory.Apply({[p]={take={[obtainId]=obtainCount},give={}}}))',
    'prompt(shop);viewQuest();local token=intent("claim");click(token)',
    'assert(view().authoredQuest.status=="completed");guided(5,nil,false)',
    'click(token);assert(inventory.Count(p,2)==2 and inventory.Count(p,61)==1);guided(5,nil,false)',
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
  const jimm=Object.values(spawn.records).find(record=>snapshot.roles[record.roleId]?.shopId)?.npcDefinitionId;
  const incoming=[
    'local serialized = '+lua(serialized),
    'local published = '+lua(snapshot),
    'Agent.JSONDecode=function(_,text)assert(text==serialized);return published end',
    'local find=t.WaitForChild',
    'function t:WaitForChild(n) return if n=="QuestDialogData" then {Value=serialized} else find(self,n) end',
    'loaded.NpcSpawnRegistry={definitions='+lua(spawn.npcDefinitions)+',records='+lua(Object.values(spawn.records))+'}',
    'loaded.LanguageContract={Translate=function(_,key) return key end}',
    'loaded.DialogService=nil',
    'modules.DialogService=function()\n'+read('src/server/npc/DialogService.luau')+'\nend',
    'local catalog=require("NpcCatalog")',
  ].join('\n');
  const setup=defs.split('-- A giver preview is not AddQuest.')[0]
    .replace(/local catalog=\{schemaVersion=3.*?\nloaded\.NpcCatalog=catalog/s,incoming)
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
    "assert(cardTexts(view().authoredQuest).QuestExchangeGive.Text==\"You'll receive now\")",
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


const exchangeFile=process.env.GAME1_QUEST_EXCHANGE_MANIFEST;
function exchangeRuntime(declarations) {
 const serialized=JSON.parse(readFileSync(exchangeFile,'utf8')).properties.Value, snapshot=JSON.parse(serialized);
 const author=snapshot.questDefinitions.quest_3, terminal=snapshot.questDefinitions.fixture_terminal_jimm;
 const simple=snapshot.questDefinitions.fixture_start_finish, instant=snapshot.questDefinitions.fixture_instant_trade;
 assert.ok(author?.version===2&&terminal?.objectives.at(-1)?.endsQuest&&simple?.objectives.length===0&&instant?.completionMode==='instant');
 assert.deepEqual(terminal.objectives[0].itemActions.take.map(x=>[x.itemId,x.count]),[[2,2],[3,2],[4,2],[61,2]]);
 assert.deepEqual(terminal.objectives[0].itemActions.give.map(x=>[x.itemId,x.count]),[[39,1],[41,1]]);
 const spawn=JSON.parse(readFileSync(resolve(exchangeFile,'..','npc-spawns.json'),'utf8'));
 const items=JSON.parse(read('assets/manifests/items.json')).items;
 assert.ok(items.some(x=>x.id===39&&x.kind==='tool')&&items.some(x=>x.id===41&&x.kind==='tool'));
 const extra=Object.fromEntries(Object.entries({
    NpcCatalog:'server/npc',DialogService:'server/npc',OwnedInventorySession:'server/inventory',
    RewardReceipts:'server/inventory',DevInventoryConfig:'shared/inventory',
 }).map(([name,dir])=>[name,read('src/'+dir+'/'+name+'.luau')]));
 const pre=bootstrap
    .replace('local world=', 'local heldOwnedEvent,holdOwnedEvent=nil,false;local rewardPackets={}\nlocal world=')
    .replace('    v.Parent=v','    v.Parent=v\n    function v:FindFirstChild(n) return if n=="Game1Remotes" then v else remotes[n] end')
    .replace('return {Character=actor({LifeState="Alive"}),Parent=Players,GetAttribute=function() return nil end}',
       'return {Character=actor({LifeState="Alive"}),Parent=Players,GetAttribute=function() return nil end,fixturePlayer=true,IsA=function(_,s)return s=="Player" end}')
    .replace('local Agent = {GenerateGUID=function()guid+=1;return "nonce"..guid end}',
       'local function typeof(v)return if type(v)=="table" and v.fixturePlayer then "Instance" else type(v) end\nlocal Agent = {GenerateGUID=function()guid+=1;return string.format("00000000-0000-0000-0000-%012x",guid) end}')
    .replace('function v:WaitForChild(name) return setmetatable({key=name},{__index=v}) end',
       'function v:WaitForChild(name) if name=="QuestDialogData" then return {Value=literalQuestData} end; return setmetatable({key=name},{__index=v}) end')
    .replace('return {Event=e,Fire=function(_,...)e:Fire(...)end}',
       'return {Event=e,Fire=function(_,...)if holdOwnedEvent then heldOwnedEvent={signal=e,args={...}};holdOwnedEvent=false else e:Fire(...) end end}')
    .replace('local obj={OnServerEvent=signal(),FireClient=function(_,who,view)',
       'local obj={OnServerEvent=signal(),IsA=function(_,k)return k==class end,SetAttribute=function()end,FireClient=function(self,who,view)')
    .replace('if view.kind=="authored_quest_guide" then',
       'if self.Name=="RewardReceipt" then table.insert(rewardPackets,{owner=who,view=view});return end\n        if self.Name=="ItemInventoryChanged" then return end\n        if view.kind=="authored_quest_guide" then');
 const fromAsset=[
    'local liveCatalog='+lua(snapshot),
    'Agent.JSONDecode=function(_,text)assert(text==literalQuestData);return liveCatalog end',
    'loaded.NpcSpawnRegistry={definitions='+lua(spawn.npcDefinitions)+',records='+lua(Object.values(spawn.records))+'}',
    'loaded.LanguageContract={Translate=function(_,key) return key end}',
    'loaded.DialogService=nil',
    'local catalog=require("NpcCatalog")',
    'local id='+lua(terminal.giverNpcId),
    'catalog.questDefinitions.test_causal={id="test_causal",version=2,title="Causal test",description="",giverNpcId=id,turnInNpcId=id,'+
       'rewards={items={}},dialogs={offer="Take the supplies."},objectives={{id="give_a",type="talk",count=1,targetId=id,dialogText="Take ore.",itemActions={give={{itemId=3,count=1}}}},'+
       '{id="obtain_a",type="obtain",itemId=3,count=1}}}',
    'local invalid = table.clone(catalog.questDefinitions.fixture_terminal_jimm); invalid.id="test_bad_terminal";invalid.finishTakeItems={{itemId=3,count=1}};catalog.questDefinitions[invalid.id]=invalid',
    'local disguised = table.clone(catalog.questDefinitions.fixture_start_finish); disguised.id="test_bad_v1";disguised.version=1;catalog.questDefinitions[disguised.id]=disguised',
 ].join('\n');
 const actualBag=[
    'loaded.WoodCarryService={Start=function()end,SetCount=function()end}',
    'loaded.WeaponEquipService={ResolveItem=function()return nil end}',
    'loaded.HouseKeys={Snapshot=function()return {}end}',
    'loaded.ConsumableUse={Resolve=function()return nil end}',
    'loaded.CharacterHealing={}',
    'local bag=require("ItemInventoryService");bag.Start()',
    'local function grant(who,rows) return bag.Grant(who,rows) end',
 ].join('\n');
 const configured=defs.split('-- A giver preview is not AddQuest.')[0]
   .replace(/local templates = \{.*?\nmodules.ItemCatalog=/s,
     'local templates={};for _,row in ipairs('+lua(items)+') do templates[row.id]=row end\nmodules.ItemCatalog=')
   .replace(/local inventory=require.*?\nloaded\.ItemInventoryService=\{Committed=itemsCommitted,Grant=grant\}/s,actualBag)
   .replace(/local catalog=\{schemaVersion=3.*?\nloaded\.NpcCatalog=catalog/s,fromAsset)
   .replace('assert(id=="main")','assert(id=="village_blacksmith")')
   .replaceAll('"giver"',lua(terminal.giverNpcId)).replaceAll('"shop"',lua(terminal.turnInNpcId))
   .replace('assert(a and b and c and not d)','assert(a and b and not d)');
 return 'local literalQuestData='+lua(serialized)+'\n'+pre+declarations+
    Object.entries(extra).map(([m,c])=>'\nmodules.'+m+'=function()\n'+c+'\nend\n').join('')+configured+String.raw`
 local Authority=require("NpcQuestRuntime")
 local function decoded(questId)
     return Authority.View(p,id,questId)
 end
 local function menuSelect(questId)
     prompt(giver)
     local quest=catalog.questDefinitions[questId]
     local label=(catalog.questPresentation or {})[questId]
     if not view().authoredQuest or view().authoredQuest.id~=questId then
         local index=0
         for _,candidate in ipairs(Authority.Options(p,id)) do
             if candidate.status~="completed" then
                 index+=1
                 if candidate.id==questId then
                     local option=view().options[index]
                     assert(option.type=="authored_quest_view" and option.label==(label and label.title or quest.title))
                     click(option.id);break
                 end
             end
         end
     end
     assert(view().authoredQuest.id==questId,"expected "..questId.." saw "..view().authoredQuest.id)
 end
 local function reset()
     Players.PlayerRemoving:Fire(p)
     assert(#bag.Snapshot(p)==0)
     table.clear(guidance);table.clear(rewardPackets)
 end
 local function amount(id,n)
     assert(bag.Count(p,id)==n,tostring(id)..": "..bag.Count(p,id).." vs "..n)
 end
 local stackIds={2,3,4,61}
 local function quartet(n)
     for _,stackId in ipairs(stackIds) do amount(stackId,n) end
 end
 local function checkTools()
     local seen,slots={},{}
     for _,row in ipairs(bag.Snapshot(p)) do
         if row.itemId==39 or row.itemId==41 then
             assert(row.kind=="tool" and row.quantity==1 and row.slug==templates[row.itemId].slug)
             assert(#row.instanceId==36 and not seen[row.instanceId] and not slots[row.itemId])
             seen[row.instanceId]=true;slots[row.itemId]=row.slot
         end
     end
     assert(slots[39] and slots[41] and slots[39]~=slots[41]);amount(39,1);amount(41,1)
 end
 local function panel(k, take, give)
     assert(k and #k.take==take and #k.give==give)
 end
 assert(not decoded("test_bad_terminal") and not decoded("test_bad_v1"))
 local terminalId="fixture_terminal_jimm"
 menuSelect(terminalId)
 assert(view().authoredQuest.status=="offer" and #guidance==0)
 quartet(0);panel(view().authoredQuest.exchange,0,4)
 local terminalOffer=view().authoredQuest
 assert(not terminalOffer.actionPayoutIsFinal and #terminalOffer.actionPayout==4 and #terminalOffer.finalRewards==2)
 for index,id in ipairs({2,3,4,61}) do
     assert(terminalOffer.actionPayout[index].itemId==id and terminalOffer.actionPayout[index].count==2)
 end
 assert(terminalOffer.finalRewards[1].itemId==39 and terminalOffer.finalRewards[2].itemId==41)
 click(intent("accept"));quartet(2)
 assert(#rewardPackets==1 and rewardPackets[1].view.source=="quest")
 assert(guidance[#guidance].view.tracking)
 local active=view().authoredQuest
 assert(active.status=="active" and active.action=="finish_talk" and active.text==catalog.questDefinitions[terminalId].objectives[1].dialogText)
 assert(card.Label(view().options[1])=="Exchange and finish")
 panel(active.exchange,4,2)
 assert(active.actionPayoutIsFinal and #active.actionPayout==2 and #active.finalRewards==2)
 for index,id in ipairs({39,41}) do
     assert(active.actionPayout[index].itemId==id and active.actionPayout[index].count==1
         and active.finalRewards[index].itemId==id and active.finalRewards[index].count==1)
 end
  local jj=journal("detail",terminalId)
  assert(jj.quest.objectives[1].endsQuest and jj.quest.turnInText==active.text)
   assert(active.objectives[1].endsQuest and active.objectives[1].hasExchange)
   assert(jj.quest.currentObjective.endsQuest and jj.quest.currentObjective.hasExchange
       and jj.quest.currentObjective.targetId==active.turnInNpcId)
  panel(jj.quest.objectives[1].exchange,4,2);panel(jj.quest.finishExchange,4,2)
  assert(jj.quest.rewards[1].itemId==39 and jj.quest.rewards[2].itemId==41)
  assert(not journal("detail",terminalId,other).quest)
 local texts=cardTexts(active)
 assert(texts.QuestExchangeTake.Text=="You'll hand over" and texts.QuestExchangeGive.Text=="You'll receive now"
     and texts.QuestRewards==nil and texts.QuestNextObjective.Text=="Do: Exchange items")
 assert(texts.QuestExchangeGive_1.nameLabel.Text:find(templates[39].name,1,true))
 local wrong=intent("finish_talk")
 local hist=#history
 click(wrong,other);assert(#history==hist)
 allow=false;click(wrong);assert(#history==hist);allow=true
 assert(not Authority.Perform(p,"wrong_npc",terminalId,"finish_talk",active.actionStageId))
 assert(not Authority.Perform(p,id,terminalId,"finish_talk","wrong_step"))
 assert(bag.Take(p,{[61]=2}))
 local onReject=bag.Revision(p)
 click(wrong);assert(view().questFailure=="insufficient_items" and bag.Revision(p)==onReject)
 amount(2,2);amount(3,2);amount(4,2);amount(61,0);amount(39,0)
 assert(grant(p,{[2]=1,[3]=1,[4]=1,[61]=3}))
 assert(grant(p,{[1]=26*templates[1].maxStack}))
 assert(#bag.Snapshot(p)==30)
 local crowded=bag.Revision(p);local receipts=#rewardPackets
 click(intent("finish_talk"));assert(view().questFailure=="inventory_full")
 quartet(3);amount(39,0);amount(41,0);assert(bag.Revision(p)==crowded and #rewardPackets==receipts)
 assert(view().authoredQuest.status=="active" and view().authoredQuest.text==active.text)
 assert(view().authoredQuest.actionPayoutIsFinal and #view().authoredQuest.actionPayout==2)
 assert(bag.Take(p,{[2]=1,[3]=1,[4]=1,[61]=1}))
 assert(#bag.Snapshot(p)==30) -- the valid exchange itself frees the equipment slots
 local success=intent("finish_talk");local before=bag.Revision(p)
 click(success);assert(view().close==true and bag.Revision(p)==before+1 and #rewardPackets==receipts+1)
 assert(#rewardPackets[#rewardPackets].view.items==2 and rewardPackets[#rewardPackets].view.source=="quest")
 click(success);assert(bag.Revision(p)==before+1 and #rewardPackets==receipts+1)
 checkTools();quartet(0)
 assert(decoded(terminalId).status=="completed" and decoded(terminalId).action==nil and not guidance[#guidance].view.tracking)
 assert(decoded(terminalId).actionPayout==nil and not decoded(terminalId).actionPayoutIsFinal)
 assert(not bag.QuestExchange(p,{[39]=1},{[61]=1}));checkTools()

 reset()
 menuSelect("quest_3");click(intent("accept"));quartet(2)
 local standard=view().authoredQuest
 panel(standard.exchange,4,2)
 assert(not standard.actionPayoutIsFinal and #standard.actionPayout==2 and #standard.finalRewards==0)
 click(intent("talk"));checkTools();quartet(0)
 assert(view().authoredQuest.status=="ready")
 assert(view().authoredQuest.text==catalog.questDefinitions.quest_3.dialogs.ready)
 local standardBefore=bag.Revision(p)
 click(intent("claim"));assert(decoded("quest_3").status=="completed" and bag.Revision(p)==standardBefore)
 checkTools()

 reset()
 menuSelect("fixture_start_finish");panel(view().authoredQuest.exchange,1,1)
 local startTrade=view().authoredQuest
 assert(not startTrade.actionPayoutIsFinal and startTrade.actionPayout[1].itemId==39 and startTrade.finalRewards[1].itemId==41)
 local startCard=cardTexts(startTrade)
 assert(startCard.QuestRewards.Text=="Reward" and startCard.QuestReward_1.nameLabel.Text:find(templates[41].name,1,true))
 assert(startCard.QuestExchangeGive.Text=="You'll receive now"
     and startCard.QuestExchangeGive_1.nameLabel.Text:find(templates[39].name,1,true))
 click(intent("accept"));assert(view().authoredQuest.status=="offer" and view().questFailure=="insufficient_items")
 amount(39,0);assert(grant(p,{[3]=1}))
 click(intent("accept"));assert(view().authoredQuest.status=="ready" and #view().authoredQuest.objectives==0)
 amount(3,0);amount(39,1);panel(view().authoredQuest.exchange,1,1)
 local finishTrade=view().authoredQuest
 assert(finishTrade.actionPayoutIsFinal and finishTrade.actionPayout[1].itemId==41 and finishTrade.finalRewards[1].itemId==41)
 click(intent("claim"));assert(view().questFailure=="insufficient_items" and view().authoredQuest.status=="ready")
 assert(grant(p,{[4]=1}));local claim=intent("claim")
 click(claim);click(claim)
 assert(decoded("fixture_start_finish").status=="completed")
 amount(4,0);checkTools()

 reset()
 menuSelect("fixture_instant_trade");panel(view().authoredQuest.exchange,1,1)
 local instantTrade=view().authoredQuest
 assert(instantTrade.actionPayoutIsFinal and instantTrade.actionPayout[1].itemId==39 and instantTrade.finalRewards[1].itemId==39)
 assert(#guidance==0 and card.Label(view().options[1])=="Confirm")
 click(intent("claim_instant"));assert(view().questFailure=="insufficient_items" and view().authoredQuest.status=="offer")
 assert(grant(p,{[3]=2}));local direct=intent("claim_instant")
 click(direct);assert(view().close==true and decoded("fixture_instant_trade").status=="completed")
 local instantJournal=journal("detail","fixture_instant_trade")
 assert(instantJournal.quest.status=="completed" and instantJournal.quest.completionMode=="instant")
 assert(instantJournal.quest.title==nil and instantJournal.quest.presentationTitle==catalog.questPresentation.fixture_instant_trade.title)
 assert(journal("track","fixture_instant_trade").ok==false)
 click(direct);amount(3,0);amount(39,1);assert(#guidance==0)

 reset()
 menuSelect("test_causal");click(intent("accept"))
 holdOwnedEvent=true
 click(intent("talk"))
 assert(view().authoredQuest.objectives[2].active and view().authoredQuest.objectives[2].current==0)
 assert(heldOwnedEvent and heldOwnedEvent.args[3][3]==1)
 heldOwnedEvent.signal:Fire(table.unpack(heldOwnedEvent.args))
 assert(decoded("test_causal").objectives[2].current==0)
 holdOwnedEvent=false
 assert(grant(p,{[1]=1}))
 local purchaseReceipts=#rewardPackets
 assert(bag.Purchase(p,{[1]=1},{[3]=1}))
 assert(#rewardPackets==purchaseReceipts+1 and rewardPackets[#rewardPackets].view.source=="purchase")
 assert(decoded("test_causal").status=="ready")
 return true
 `;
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
  if(exchangeFile) {
    const declarations=source.slice(bootstrap.length,source.length-defs.length);
    const exchangeSource=exchangeRuntime(declarations);
    try {assert.deepEqual(await vm.loadstring(exchangeSource,'actual-quest-exchanges',true)(),[true]);}
    catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(exchangeSource.split('\n').slice(line-2,line+1));throw e;}
    console.log('PASS: exact v2 API fixture; one start, normal finish/instant/terminal Talk exchanges; real inventory capacity, retries, unique equipment and causal guard.');
  }
  console.log('PASS: giver/turn-in authorization, preview without grants, active-only death/obtain/talk, once-only capacity-atomic claim, rejoin scope and untouched shop.');
} finally {vm.destroy();}
