// Optional offline Luau VM test: install luau-web separately or set LUAU_WEB_MODULE to its entry URL.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');
const model = JSON.parse(read('assets/manifests/quest-dialogs.model.json'));
const fixture = JSON.parse(model.properties.Value);
const liveItems = JSON.parse(read('assets/manifests/items.json')).items;
// Test the established service wiring independent of a draft's live bindings.
fixture.dialogs.jimm_blacksmith.actions = [{type:'open_shop',shopId:'village_blacksmith'}];
fixture.dialogs.ron_welcome.actions = [{type:'open_shop',shopId:'village_blacksmith'}];
delete fixture.quests.greetings.purchase;
// Exercise the absent → registered sequence explicitly; v2 already includes the actual #41.
for (const page of fixture.shops.village_blacksmith.pages) {
  page.recipes=page.recipes.filter(row=>row.product.slug!=='newbie_pickaxe');
  for(const recipe of page.recipes) if(recipe.product.slug==='newbie_axe')
    recipe.ingredients=recipe.ingredients.filter(item=>item.slug!=='gold');
}
const ronDefinition=Object.keys(fixture.assignments).find(key=>fixture.assignments[key]==='ron');
fixture.roles.route_fixture={dialog:'route_fixture',nameKey:'quests.ron'};
fixture.dialogs.route_fixture={kind:'story',quest:'route_fixture'};
fixture.assignments.npc_fixture_route='route_fixture';
fixture.quests.route_fixture={targetNpcId:ronDefinition,route:{path:[[10,0,0],[20,0,0]]}};
const quote = v => typeof v === 'string' ? JSON.stringify(v) : typeof v !== 'object' ? String(v)
  : Array.isArray(v) ? '{'+v.map(quote).join(',')+'}' : '{'+Object.entries(v).map(([k,x])=>'['+quote(k)+']='+quote(x)).join(',')+'}';
const vm = await LuauState.createAsync();
const server = ['NpcInteractionService','NpcCatalog','NpcCapabilityRegistry','NpcInteractionPolicy','DialogService','QuestService','PurchaseQuestPlan','PurchaseQuestProgress','PurchaseQuestTutorial','NpcDialogService','ShopService','ShopOfferBook'];
const client = ['NpcModal','NpcDialogController','PurchaseQuestText','ShopWindow','ShopQuestFocus','ShopUi','ShopDetail','QuestDirectionGuide','NpcPromptController','NpcPromptLocalization','NpcText'];
const modules = {};
modules.OwnershipKind = 'modules.OwnershipKind=function()\n'+read('src/shared/items/OwnershipKind.luau')+'\nend';
modules.HudIconArt = 'modules.HudIconArt=function()\n'+read('src/client/HudIconArt.luau')+'\nend';
for (const [side, names] of [['server', server], ['client', client], ['shared',['NpcInteractionPresentation']]]) {
  for (const name of names) {
    const source = read('src/'+side+'/npc/'+name+'.luau');
    vm.loadstring(source, name, true);
    modules[name] = 'modules.'+name+'=function()\n'+source+'\nend';
  }
}
const catalog = JSON.parse(read('assets/manifests/game-localization.json'));
Object.assign(catalog.groups.quests, JSON.parse(read('system/control-center/localization/npc-dialog-text-v1.json')));
const textEntries = Object.fromEntries(Object.values(catalog.groups).flatMap(Object.entries).map(([k,v])=>[k,v.translations]));
const test = `
local function signal()
    local callbacks = {}
    local function connect(_,f) callbacks[f]=true; return {Disconnect=function() callbacks[f]=nil end} end
    return {Connect=connect, Once=function(self,f)
        local con; con=connect(self,function(...) con.Disconnect(); f(...) end); return con end,
        Fire=function(self,...) for f in table.clone(callbacks) do f(...) end end}
end
local remotes,registry,history = {},{},{}
local guid, vectors, decodes, now = 0,0,0,0
local os={clock=function()return now end}
local playerGui={GetAttributeChangedSignal=function()return signal()end}
local Players={PlayerRemoving=signal(),LocalPlayer={CharacterRemoving=signal(),CharacterAdded=signal(),
    WaitForChild=function() return playerGui end,GetAttribute=function() return false end}}
local root={Position={}}
local function actor() return {GetAttribute=function() return nil end} end
local function newPlayer()
    return {Character=actor(),Parent=Players,GetAttribute=function() return false end}
end
local player=newPlayer()
Players.LocalPlayer.Character=player.Character
local openAllowed = true
local pending = {}
local task = {defer=function(f,...) table.insert(pending,table.pack(f,...)) end,delay=function() end}
local function flush()
    for _,args in ipairs(pending) do args[1](table.unpack(args,2,args.n)) end
    table.clear(pending)
end
local dictionary = ${quote(textEntries)}
local activeLocale = "ru-ru"
local locale={Translate=function(keyLocale,key) return dictionary[key] and dictionary[key][keyLocale] or key end}
local clientLocale={Has=function(key) return dictionary[key] ~= nil end,
    Translate=function(key) return locale.Translate(activeLocale,key) end,
    Current=function() return activeLocale end, Changed=signal()}
local added, removed, tags = signal(), signal(), {}
local collection = {HasTag=function(_,prompt,tag)return prompt.testNPC==true and tag==tags.prompt end,
    GetInstanceAddedSignal=function(_,tag) assert(tag==tags.prompt); return added end,
    GetInstanceRemovedSignal=function(_,tag) assert(tag==tags.prompt); return removed end, GetTagged=function()return {} end}
local RuntimeWindow
local Interaction = {Start=function() end,IsAllowed=function() return openAllowed end,
    AfterWindowOpened=function(f) RuntimeWindow.AfterWindowOpened(f) end,
    Bind=function(npc,r,key,callback) registry[npc]=function(p)
        if openAllowed then callback({player=p,npc=npc,root=r}) end -- validated server prompt
    end end,
    OpenWindow=function(p,npc,kind,payload)
        RuntimeWindow.OpenWindow(p,npc,kind,payload)
    end}
local fixture = ${quote(fixture)}
local http={GenerateGUID=function() guid+=1; return tostring(guid) end, JSONDecode=function() decodes+=1;return fixture end}
local function wait(self,name)
    if name=="QuestDialogData" then return {Value="authorized test fixture"} end
    if name=="Game1Remotes" then return {WaitForChild=function(_,key) return remotes[key] end} end
    return setmetatable({Name=name},{__index=self})
end
local x={WaitForChild=wait}
local script={Parent=setmetatable({Parent=x},{__index=x})}
local touchInput={PreferredInput="Touch",TouchEnabled=true,InputChanged=signal(),InputEnded=signal(),WindowFocusReleased=signal(),
    GetPropertyChangedSignal=function()return signal()end,GetFocusedTextBox=function()return nil end}
local nativePrompts={PromptShown=signal(),PromptHidden=signal(),PromptButtonHoldBegan=signal(),PromptButtonHoldEnded=signal()}
local guiService={GetPropertyChangedSignal=function()return signal()end,MenuIsOpen=false}
local game={GetService=function(_,k) return ({Players=Players,ReplicatedStorage=x,HttpService=http,CollectionService=collection,
    GuiService=guiService,UserInputService=touchInput,ProximityPromptService=nativePrompts})[k] end}
local Vector3={new=function(a,b,c) vectors+=1; return {X=a,Y=b,Z=c,tag="Vector3"} end}
local function typeof(v) if type(v)=="table" and v.tag=="Vector3" then return v.tag end; return type(v) end
local function empty() return {} end
local vecmt={__sub=function(a,b)return {Magnitude=math.abs(a.X-b.X)+math.abs(a.Y-b.Y)}end}
local function position(x,y)return setmetatable({X=x,Y=y},vecmt)end
local UDim,UDim2,Vector2,Color3 = {new=empty},{fromScale=empty,fromOffset=empty,new=empty},{new=position},{fromRGB=empty,new=empty}
local Enum=setmetatable({},{__index=function() return setmetatable({},{__index=function(_,k)return k end}) end})
local created={}
local delayRouteReply, deferredRouteReply = false, nil
local Instance={new=function(kind)
    if kind=="RemoteEvent" or kind=="RemoteFunction" then
        local r={OnClientEvent=signal(),OnServerEvent=signal(),
            IsA=function(_,key) return key==kind end,
            FireServer=function(self,token) self.OnServerEvent:Fire(player,token) end,
            FireClient=function(self,p,data)
                if self.Name=="NpcInteractionOpened" then table.insert(history,{name=data.windowType,data=data.payload,npc=data.npc})
                else table.insert(history,{name=self.Name,data=data}) end
                if delayRouteReply and data.kind=="quest_result" then deferredRouteReply=data; return end
                self.OnClientEvent:Fire(data)
            end}
        return setmetatable(r,{__newindex=function(self,k,v) rawset(self,k,v); if k=="Parent" then remotes[self.Name]=self end end})
    end
    local object={kind=kind,Activated=signal(),Destroying=signal(),AbsoluteContentSize={Y=0},SetAttribute=function(self,k,v) self[k]=v end}
    function object:GetPropertyChangedSignal() return signal() end
    function object:Destroy() self.Destroying:Fire(); self.dead=true end
    table.insert(created,object)
    return object
end}
local templates = {}
for _,row in ipairs(${quote(liveItems)}) do templates[row.slug]=row end
templates.newbie_pickaxe=nil
local grants, grantCalls = 0, 0
local navigationStarts, iconMounts, canShowTools = 0, {}, true
local guideActive, guideStops = false, 0
local full = false
local modules,cache={}, {StudioEconomyMode={Enabled=false}, ItemInventoryService={Grant=function(p,amounts)
       grantCalls+=1
       if full then return false,"inventory_full" end
       local isAxe = amounts[2]==1 and amounts[3]==1 and amounts[4]==1
       local isPickaxe = amounts[2]==2 and amounts[3]==nil and amounts[4]==1
       assert(isAxe or isPickaxe)
       for itemId in pairs(amounts) do assert(itemId==2 or itemId==3 or itemId==4) end
       grants+=1
       return true
    end}, RewardReceipts={},
    WeaponEquipService={ResolveItem=function(item)
        if item.modelSlug ~= "" and item.balanceId ~= "" then
            return {status="PUBLISHED",modelAssetId="123",balanceId=item.balanceId}
        end
    end},
    ItemCatalog={GetBySlug=function(slug) return templates[slug] end,
        Get=function(id) for _,row in pairs(templates)do if row.id==id then return row end end end},
    QuestDirectionGuide={Start=function(target,path,requiresInteraction)
        assert(typeof(target)=="Vector3" and requiresInteraction==true)
        navigationStarts+=1; guideActive=true
    end,Stop=function() if guideActive then guideStops+=1 end; guideActive=false end},
    LanguageContract=locale,LanguageState=clientLocale,NpcSpawnRegistry={records={}},NpcInteractionService=Interaction}
local function require(ref)
    local k=ref.Name; if not cache[k] then cache[k]=assert(modules[k],k)() end; return cache[k]
end
${Object.values(modules).join('\n')}
RuntimeWindow=modules.NpcInteractionService()
local atlas=modules.HudIconArt().Bindings
cache.HudIcons = {Has=function(key) return canShowTools and atlas[key] ~= nil end,
    Mount=function(parent,key)
        assert(atlas[key] and type(atlas[key].Image)=="string" and atlas[key].Rect[3]>0)
        table.insert(iconMounts,{parent=parent,key=key,binding=atlas[key]})
    end}
local function mod(name) return require({Name=name}) end
-- Native ProximityPrompt UI is tested in npc_prompt_presentation.mjs.
cache.NpcPromptController={Start=function() mod("NpcPromptLocalization").Start() end}
local function spawn(role)
    local id; for k,v in fixture.assignments do if v==role then id=k end end
    local attrs={NpcSlug=if role=="jimm" then "warsmith" else "guard_02",NpcDefinitionId=id}
    local npc={Name="Same display name",SetAttribute=function(self,k,v) attrs[k]=v end,GetAttribute=function(self,k) return attrs[k] end}
    assert(mod("NpcDialogService").Bind(npc,root,id)); return npc
end
mod("NpcDialogService").Start(); mod("NpcDialogService").Start(); mod("ShopService").Start()
local ron,jimm=spawn("ron"),spawn("jimm")
assert(decodes==1 and vectors==0)
assert(jimm:GetAttribute("NpcDisplayName")=="Jimm")
assert(jimm:GetAttribute("NpcDisplayNameKey")=="quests.jimm" and jimm:GetAttribute("NpcActorNameKey")=="actors.warsmith")
assert(mod("NpcText").Name(jimm:GetAttribute("NpcDisplayNameKey"), "actors.warsmith", "NPC")=="Джимм")
assert(mod("NpcText").Name("quests.untranslated_name", "actors.warsmith", "NPC")=="Кузнец")
assert(mod("NpcText").Phrase("quests.untranslated_text")=="")
tags.prompt = mod("NpcInteractionPresentation").PromptTag
local prompt={GetAttribute=function(_,n) return jimm:GetAttribute(n) end,
    IsA=function(_,kind) return kind=="ProximityPrompt" end,
    FindFirstAncestorOfClass=function() return jimm end, GetAttributeChangedSignal=function() return signal() end}
mod("NpcPromptLocalization").Start(); added:Fire(prompt)
assert(prompt.ActionText=="Поговорить" and prompt.ObjectText=="Джимм")
activeLocale="en-us"; clientLocale.Changed:Fire()
assert(prompt.ActionText=="Talk" and prompt.ObjectText=="Jimm")
removed:Fire(prompt)
activeLocale="ru-ru"; clientLocale.Changed:Fire()
assert(prompt.ObjectText=="Jimm")
registry[jimm](player)
assert(history[#history].name=="blacksmith" and history[#history].data.pages[1].id=="page_1" and vectors==0)
registry[ron](player)
local choice=history[#history]
assert(choice.data.displayName=="Ron")
assert(choice.name=="NpcDialogOpened" and #choice.data.options==2 and choice.data.path==nil and vectors==0)
assert(choice.data.options[1].labelKey=="quests.continue")
assert(choice.data.options[2].label=="Weapon Shop" and choice.data.options[2].labelKey==nil)
remotes.NpcInteractionSelect.OnServerEvent:Fire(player,choice.data.options[2].id)
assert(history[#history].name=="blacksmith" and vectors==0)
registry[ron](player)
remotes.NpcInteractionSelect.OnServerEvent:Fire(player,history[#history].data.options[1].id)
local dialog=history[#history]
assert(dialog.name=="NpcDialogOpened" and dialog.data.kind=="quest_result" and dialog.data.nameKey==nil
    and #dialog.data.path==#fixture.quests.greetings.route.path)
assert(vectors==#dialog.data.path and dialog.data.target==dialog.data.path[#dialog.data.path])
-- A different shop can have the same literal as an existing localized source.
-- The client must preserve it in both RU and EN, while the quest action translates.
fixture.shops.other_shop={title="Джимм",titleKey="quests.jimm",pages={}}
local actions=fixture.dialogs.ron_welcome.actions
table.insert(actions,{type="open_shop",shopId="other_shop",labelKey="quests.ron"})
table.insert(actions,{type="open_shop",shopId="absent",labelKey="quests.open_blacksmith"})
fixture.shops.untitled={title="  ",pages={}}
table.insert(actions,{type="open_shop",shopId="untitled"})
mod("NpcDialogController").Start(); mod("NpcDialogController").Start()
local function list(prefix, field)
    local matches={}
    for _,o in created do if o.kind==prefix and o[field] then table.insert(matches,o) end end
    return matches
end
registry[ron](player)
local first=history[#history]
local allScreens=list("ScreenGui","Name")
local initial=allScreens[#allScreens]
assert(#allScreens==1 and initial.Name=="Game1NpcDialog")
assert(first.data.toolKeys[1]=="quests.pickaxe" and first.data.toolKeys[2]=="quests.axe")
assert(iconMounts[1].key=="Dialogue" and iconMounts[2].key=="newbie_pickaxe" and iconMounts[3].key=="newbie_axe")
assert(iconMounts[2].binding.Rect[1]~=iconMounts[3].binding.Rect[1])
assert(templates.newbie_pickaxe==nil)
local firstButtons=list("TextButton","LayoutOrder")
firstButtons[1].Activated:Fire()
assert(initial.dead and navigationStarts==1 and #list("ScreenGui","Name")==1) -- no second card
assert(history[#history].data.kind=="quest_result" and history[#history].data.textKey==nil)
remotes.NpcDialogOpened:FireClient(player,history[#history].data)
assert(navigationStarts==1 and #list("ScreenGui","Name")==1) -- duplicate reply is ignored
local held=#history
openAllowed=false
registry[jimm](player)
assert(guideActive and guideStops==0 and #history==held) -- proximity/rejected prompt cannot confirm arrival
openAllowed=true
remotes.NpcDialogOpened:FireClient(player,{kind="quest_route_reached",targetNpcId=jimm:GetAttribute("NpcDefinitionId"),character=actor()})
assert(guideActive and guideStops==0) -- do not use a previous character's arrival
canShowTools=false
registry[ron](player)
assert(#list("ScreenGui","Name")==2 and #iconMounts==4) -- just Dialogue; captions still render
assert(guideActive and guideStops==0) -- Ron has the same displayed instance name but a different definition
local withoutIcons = list("ScreenGui","Name")[2]
local firstTokenAfterClose=history[#history].data.options[1].id
local firstInteractionAfterClose=history[#history].data.interactionId
canShowTools=true
registry[ron](player)
assert(not withoutIcons.dead and #list("ScreenGui","Name")==2)
assert(history[#history].data.options[1].id==firstTokenAfterClose and history[#history].data.interactionId==firstInteractionAfterClose)
withoutIcons:Destroy()
registry[ron](player)
assert(withoutIcons.dead and #list("ScreenGui","Name")==3)
assert(history[#history].data.interactionId==firstInteractionAfterClose) -- real reopen after closing, same valid token
local diagnostic=history[#history]
local buttons={}
for _,o in created do if o.kind=="TextButton" and o.LayoutOrder then buttons[o.LayoutOrder]=o end end
assert(#diagnostic.data.options==3 and #buttons==3)
assert(buttons[1].Text=="Понятно" and buttons[2].Text=="Weapon Shop" and buttons[3].Text=="Джимм")
assert(buttons[3].Game1ManualLocale and buttons[3].AutoLocalize==false)
activeLocale="en-us"; clientLocale.Changed:Fire()
assert(buttons[1].Text=="Got it" and buttons[2].Text=="Weapon Shop" and buttons[3].Text=="Джимм")
remotes.NpcInteractionSelect.OnServerEvent:Fire(player,diagnostic.data.options[3].id)
local second=history[#history].data
assert(second.shopId=="other_shop" and second.title=="Джимм" and second.titleKey==nil)
registry[jimm](player)
assert(history[#history-1].data.kind=="quest_route_reached" and history[#history].name=="blacksmith")
assert(not guideActive and guideStops==1) -- stop before the direct shop window
table.clear(actions)
table.insert(actions,{type="open_shop",shopId="untitled"})
registry[ron](player)
assert(history[#history].name=="NpcDialogOpened")
-- Use the current authoring shape: Ron offers the quest; Jimm alone has the shop.
fixture.quests.greetings.purchase={shopId="village_blacksmith",toolSlugs={"newbie_axe","newbie_pickaxe"}}
table.clear(actions)
now+=31 -- fixture authoring change: expire the old offer before the new phase
local function answer(p,i)
    registry[ron](p)
    assert(history[#history].name=="NpcDialogOpened")
    local token=history[#history].data.options[i].id
    remotes.NpcInteractionSelect.OnServerEvent:Fire(p,token)
    return history[#history].data, token
end
flush()
registry[jimm](player); flush() -- cannot complete before the authoritative grant.
registry[ron](player)
assert(#history[#history].data.options==1 and history[#history].data.options[1].acceptsPurchase==true)
assert(history[#history].data.toolKeys==nil and #history[#history].data.questRewards==3)
activeLocale="ru-ru"; clientLocale.Changed:Fire()
local seen={}
for i=#created,1,-1 do
 local child=created[i]
 local parent=child.Parent
 if parent and parent.Name=="DialogueContent" then
  if child.Name=="QuestInstruction" then assert(child.Visible and child.Text=="Купи кирку и топор!"); seen.instruction=true end
  if child.Name and child.Name:match("^QuestReward_") then seen[child.LayoutOrder]=true end
  if child.Name=="Dialogue" then break end
 end
end
assert(seen.instruction and seen[3] and seen[4] and seen[5])
local rule=mod("PurchaseQuestPlan")
local itemCatalog=cache.ItemCatalog
local initialPlan=assert(rule.Resolve(fixture,itemCatalog,"greetings"))
assert(#initialPlan.packages==1 and initialPlan.packages[1].slug=="newbie_axe")
assert(initialPlan.packages[1].key=="greetings__newbie_axe")
local package=initialPlan.packages[1].materials
assert(package[2]==1 and package[3]==1 and package[4]==1 and package[1]==nil)
full=true
local fail=answer(player,1)
assert(fail.status=="failed" and fail.failure=="inventory_full" and fail.target==nil and grants==0)
full=false
local accepted, oldToken=answer(player,1)
assert(accepted.status=="accepted" and accepted.target and grants==1)
remotes.NpcInteractionSelect.OnServerEvent:Fire(player,oldToken)
assert(grants==1 and grantCalls==2)
local function latestContinue()
    for i=#created,1,-1 do
        local item=created[i]
        if item.kind=="TextButton" and item.LayoutOrder==1 then item.Activated:Fire(); return end
    end
    error("missing dialogue action")
end
registry[ron](player); latestContinue()
assert(guideActive and navigationStarts==2)
local smithActions=fixture.dialogs.jimm_blacksmith.actions
-- Jimm can expose choices: reaching the prompt closes navigation, but not the quest.
table.insert(smithActions,{type="open_shop",shopId="other_shop"})
registry[jimm](player); flush()
assert(history[#history-1].data.kind=="quest_route_reached" and #history[#history].data.options==2)
assert(not guideActive and guideStops==2)
table.remove(smithActions)
assert(answer(player,1).status=="accepted" and grants==1)
table.insert(actions,{type="open_shop",shopId="village_blacksmith"})
answer(player,2); flush()
assert(answer(player,1).status=="accepted" and grants==1) -- same shop at Ron isn't the right NPC.
table.clear(actions)
openAllowed=false
registry[jimm](player); flush()
openAllowed=true
assert(answer(player,1).status=="accepted" and grants==1)
local validTitle=fixture.shops.village_blacksmith.title
fixture.shops.village_blacksmith.title="  "
registry[jimm](player); flush()
fixture.shops.village_blacksmith.title=validTitle
assert(answer(player,1).status=="accepted" and grants==1)
-- A successful open scoped to an old character must not finish the new character.
registry[jimm](player)
player.Character=actor()
Players.LocalPlayer.Character=player.Character
flush()
assert(answer(player,1).status=="accepted" and grants==1)
registry[jimm](player)
assert(history[#history].name=="blacksmith")
flush()
registry[jimm](player); flush()
local complete=answer(player,1)
assert(complete.status=="complete" and complete.target==nil and grants==1)
-- A structurally registered pickaxe can require a package even before a visual is authored.
templates.newbie_pickaxe={id=41,slug="newbie_pickaxe",kind="tool",subtype="equipment",name="Plain pickaxe",iconKey="",modelSlug="",balanceId=""}
local shopUi=mod("ShopUi"); local artCount=#iconMounts
local black=shopUi.itemIcon({},"newbie_pickaxe",38)
assert(black.Name=="UnillustratedItem" and black.BackgroundColor3==shopUi.ItemPlaceholder and #iconMounts==artCount)
local sell=fixture.shops.village_blacksmith.pages[1].recipes
sell[#sell+1]={id="fixture_pick",product={slug="newbie_pickaxe",count=1},
    ingredients={{slug="planks",count=2},{slug="steel",count=1}}}
local jimmActions=fixture.dialogs.jimm_blacksmith.actions
fixture.dialogs.jimm_blacksmith.actions={}
local wrongNpc, why=rule.Resolve(fixture,itemCatalog,"greetings")
assert(wrongNpc==nil and why=="quest_shop_not_at_target")
fixture.dialogs.jimm_blacksmith.actions=jimmActions
sell[#sell].ingredients[3]={wallet="gold",count=25}
local invalid=rule.Resolve(fixture,itemCatalog,"greetings")
assert(#invalid.packages==1 and invalid.packages[1].slug=="newbie_axe")
sell[#sell].ingredients[3]=nil
local plan=rule.Resolve(fixture,itemCatalog,"greetings")
assert(#plan.packages==2 and plan.packages[2].key=="greetings__newbie_pickaxe")
local newPack=plan.packages[2].materials
assert(newPack[2]==2 and newPack[3]==nil and newPack[4]==1)
assert(answer(player,1).status=="accepted" and grants==2 and grantCalls==3)
assert(answer(player,1).status=="accepted" and grants==2 and grantCalls==3)
registry[jimm](player); flush()
assert(answer(player,1).status=="complete" and grants==2 and grantCalls==3)
Players.PlayerRemoving:Fire(player)
player=newPlayer()
Players.LocalPlayer.Character=player.Character
assert(answer(player,1).status=="accepted" and grants==4) -- New ephemeral inventory, new session.
registry[ron](player); latestContinue()
assert(guideActive)
local another=spawn("route_fixture")
registry[another](player); latestContinue() -- replace Jimm with the fixture's Ron destination
local stops=guideStops
registry[jimm](player)
assert(guideActive and guideStops==stops) -- old route's arrival cannot end the new route
registry[ron](player)
assert(not guideActive and guideStops==stops+1)
local priorStarts=navigationStarts
delayRouteReply=true; latestContinue()
assert(deferredRouteReply and deferredRouteReply.target and not guideActive)
registry[jimm](player)
delayRouteReply=false
remotes.NpcDialogOpened.OnClientEvent:Fire(deferredRouteReply)
assert(not guideActive and navigationStarts==priorStarts) -- an earlier route reply cannot restart an arrived guide
local owner = mod("NpcModal")
local function gui() return {Destroying=signal(),Destroy=function(self) self.dead=true; self.Destroying:Fire() end} end
local a,b,c=gui(),gui(),gui(); owner.Show(a); owner.Show(b); assert(a.dead and not b.dead)
b:Destroy(); owner.Show(c); Players.LocalPlayer.CharacterRemoving:Fire(); assert(c.dead)

-- Each real server callback below goes through the same Ron dialog service
-- token, and the same client prompt that handles Studio/mobile touch events.
cache.NpcPromptController=nil
cache.UiInputMode={IsTouchLayout=function()return true end,WatchLayout=function()end}
cache.UiInputGuard={IsWorldSuspended=function()return false end}
local visiblePrompt=false
local touchButton={InputBegan=signal(),Activated=signal()}
cache.NpcPromptView={Create=function()
    return {Button=touchButton,Hold=function()end,Show=function(anchor)visiblePrompt=anchor~=nil end}
end}
local realRoot={Position=position(0,0),Parent={}}
function realRoot:IsA(k)return k=="BasePart"end
function player.Character:FindFirstChild(k)if k=="RootCollider" then return realRoot end end
function player.Character:GetAttribute(k)if k=="LifeState" then return "Alive" end end
function player.Character:GetAttributeChangedSignal()return signal()end
local anchor={Position=position(3,0)}
function anchor:IsA(k)return k=="BasePart"end
local engine={Style="Custom",Enabled=true,Parent=anchor,HoldDuration=0,ClickablePrompt=true,
    Destroying=signal(),testNPC=true,GetPropertyChangedSignal=function()return signal()end,
    GetAttribute=function(_,k)if k=="NpcDisplayNameKey" then return "quests.ron" end end,
    FindFirstAncestorOfClass=function()return ron end}
local nativeCount=0
function engine:InputHoldBegin()nativeCount+=1;registry[ron](player)end
function engine:InputHoldEnd()end
mod("NpcPromptController").Start()
nativePrompts.PromptShown:Fire(engine,"Touch")
assert(visiblePrompt)
local function touch(x)return {UserInputType="Touch",Position=position(x,0),UserInputState="End"}end
local before=#list("ScreenGui","Name")
local finger=touch(20)
touchButton.InputBegan:Fire(finger)
finger.Position=position(47,0);realRoot.Position=position(2,0)
touchInput.InputChanged:Fire(finger);touchInput.InputEnded:Fire(finger)
touchButton.Activated:Fire(finger);flush()
assert(nativeCount==0 and #list("ScreenGui","Name")==before and visiblePrompt)
realRoot.Position=position(0,0)
finger=touch(20);touchButton.InputBegan:Fire(finger);touchInput.InputEnded:Fire(finger);touchButton.Activated:Fire(finger);flush()
local opened=list("ScreenGui","Name")[before+1]
assert(nativeCount==1 and opened and not opened.dead and not visiblePrompt)
local ticket=history[#history].data.options[1].id
local moving=touch(38);touchButton.InputBegan:Fire(moving);moving.Position=position(70,0)
touchInput.InputChanged:Fire(moving);touchInput.InputEnded:Fire(moving);touchButton.Activated:Fire(moving);flush()
registry[ron](player) -- engine repeat while still in position
assert(nativeCount==1 and #list("ScreenGui","Name")==before+1 and not opened.dead)
assert(history[#history].data.options[1].id==ticket and not visiblePrompt)
opened:Destroy();assert(visiblePrompt)
finger=touch(20);touchButton.InputBegan:Fire(finger);touchButton.Activated:Fire(finger);touchInput.InputEnded:Fire(finger);flush()
assert(nativeCount==2 and #list("ScreenGui","Name")==before+2 and not visiblePrompt)
assert(history[#history].data.options[1].id==ticket)
return true
`;
try {
  assert.deepEqual(await vm.loadstring(test, 'npc-integration', true)(), [true]);
  console.log('PASS: '+Object.keys(modules).length+' Luau modules compiled; Jimm direct shop, Ron choices and route, single dialogue/quest result without replay, pickaxe and axe icon fallback, modal respawn, touch movement/replayed Ron/open-close-reopen; translated prompts and exact shop titles in RU/EN, distinct shops, absent/untitled filtering; real axe kit first, missing and later pickaxe, independent exact-once packages, retry, wrong shop/NPC, stale character, completion and session replay; target prompt closes only its own route, in direct and choice flows');
} finally { vm.destroy(); }
