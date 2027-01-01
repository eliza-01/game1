// Exact saved Options projection -> actual world entry / session inventory ownership.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const registry=execFileSync(process.env.PYTHON||'python',['system/verify/test_starter_items_options.py','--projection'],{cwd:root,encoding:'utf8'});
const items=JSON.parse(read('assets/manifests/items.json')).items;
const upgradeSettings=JSON.parse(read('config/mechanics/enchant-presets.json'));
upgradeSettings.presentation??=Object.fromEntries(JSON.parse(read('config/mechanics/enchant-fx-schema.json')).presentationFields.map(f=>[f.key,f.default]));
const balanceData=JSON.parse(read('config/balance/gameplay.json'));
const npcCatalog=JSON.parse(JSON.parse(read('assets/manifests/quest-dialogs.model.json')).properties.Value);
const asLua=v=>v===null?'nil':typeof v==='string'?JSON.stringify(v):typeof v!=='object'?String(v):
  Array.isArray(v)?'{'+v.map(asLua).join(',')+'}':'{'+Object.entries(v).map(([k,x])=>'['+asLua(k)+']='+asLua(x)).join(',')+'}';
const files={
    GameOptions:'src/shared/GameOptions.luau', DevInventoryConfig:'src/shared/inventory/DevInventoryConfig.luau',
    OwnershipKind:'src/shared/items/OwnershipKind.luau', StarterItems:'src/server/inventory/StarterItems.luau',
    StudioEconomyMode:'src/server/inventory/StudioEconomyMode.luau', ItemStackInventory:'src/server/inventory/ItemStackInventory.luau',
    OwnedInventorySession:'src/server/inventory/OwnedInventorySession.luau', ItemInventoryService:'src/server/inventory/ItemInventoryService.luau',
    ProfileInventoryState:'src/server/inventory/ProfileInventoryState.luau', NpcQuestFlow:'src/server/npc/NpcQuestFlow.luau',
    NpcQuestRuntime:'src/server/npc/NpcQuestRuntime.luau', NpcBufferService:'src/server/npc/NpcBufferService.luau',
    CharacterRespawnEquipment:'src/server/character/CharacterRespawnEquipment.luau',
    CharacterSpawnProfile:'src/server/character/CharacterSpawnProfile.luau',
    UpgradePolicy:'src/shared/weapon/UpgradePolicy.luau', WeaponUpgradeTransaction:'src/server/inventory/WeaponUpgradeTransaction.luau', Balance:'src/shared/balance/Balance.luau', EquipmentGrade:'src/shared/balance/EquipmentGrade.luau',
    CharacterCreationGateway:'src/server/character/CharacterCreationGateway.luau',
    RewardReceipts:'src/server/inventory/RewardReceipts.luau',
};
const character=read('src/server/character/CharacterService.luau');
const from=character.indexOf('createCharacter = function('), until=character.indexOf('function CharacterService.IsAvailable',from);
const delegate=character.match(/function\(player: Player, archetype: string, selected: any\?, location: CFrame\?\): Model\?\s*\n\s*return createCharacter[^\n]+\n\s*end,/);
assert.ok(from>=0&&until>from&&delegate, 'World entry/character source not found');
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
try {
    vm.loadstring(character,'CharacterService',true);
    for(const [name,path] of Object.entries(files)) vm.loadstring(read(path),name,true);
    const code=[
        `local templates=${asLua(items)}\nlocal npcCatalog=${asLua(npcCatalog)}\nlocal balanceData=${asLua(balanceData)}\nlocal upgradeSettings=${asLua(upgradeSettings)}\nlocal generated=(function()\n${registry}\nend)()`,
        String.raw`
local Players,Workspace
local Random={new=function()return {NextNumber=function()return 0 end}end}
local functions,loaded,remotes={},{},{}
local mode,configured,statsBeforeCharacter,pending,unmounted,brokenRig,bounds,rendererFail
local receipts,notes,warning,events,serial=0,0,"",0,0
local upgradeReceipts={}
local function signal()
    local callbacks={}
    return {Connect=function(_,callback) table.insert(callbacks,callback) end,
        Fire=function(_,...) for _,callback in ipairs(callbacks) do callback(...) end end}
end
local function node(name)
    return {Name=name,WaitForChild=function(_,key) return node(key) end,
        FindFirstChild=function(_,key)
            if name=="inventory" then return node(key) end
            if name=="ReplicatedStorage" or name=="Game1Remotes" then return remotes[key] end
        end}
end
local function object(kind)
    local attrs={}
    return {kind=kind,FindFirstChild=function()return nil end,IsA=function(_,value)return kind==value end,
        GetAttribute=function(_,key)return attrs[key] end,
        SetAttribute=function(_,key,value)attrs[key]=value end,
        Destroy=function(self) self.Destroying:Fire(); self.Parent=nil; self.destroyed=true end,
        Destroying=signal(),GetAttributeChangedSignal=function()return signal()end}
end
local function typeof(v) return if type(v)=="table" and v.kind then "Instance" else type(v) end
local function warn(message) warning=tostring(message) end
local equipCount,legacyStarts,debugStarts,pgStarts,wood=0,0,0,0,0
local script={Parent=node("inventory")};script.Parent.Parent=node("server")
local services={}
local game={GetService=function(_,k)return assert(services[k],k)end}
local Instance={new=function(kind)
    local o=object(kind)
    if kind=="Model" then return o end
    if kind=="BindableEvent" then o.Event=signal();o.Fire=function(self,...) self.Event:Fire(...) end;return o end
    o.FireClient=function(self,p,data)
        if self.Name=="RewardReceipt" then
            receipts+=1
            if data.source=="upgrade" then table.insert(upgradeReceipts,{player=p,data=data}) end
        end
        if self.Name=="ItemInventoryChanged" then
            assert(p.Character and p.Character.Parent==Workspace)
            notes+=1
        end
    end
    return setmetatable(o,{__newindex=function(self,key,value)
        rawset(self,key,value); if key=="Parent" then remotes[self.Name]=self end
    end})
end}
local function lookup(id)for _,row in ipairs(templates) do if row.id==id then return row end end end
local Options,Prepared,InventoryApi
local Weapons={ResolveItem=function(item)
        if unmounted or item.modelSlug==nil or item.modelSlug=="" then return nil end
        return {weaponType=if item.id==8 then "bow" else "sword"}
    end,EquipItem=function(character,item,silent,rank)
        assert(silent==true) -- same normal OwnedInventorySession.Use call, no startup weapon / stub
        if rendererFail then return false,"grip_missing" end
        equipCount+=1
        character:SetAttribute("EquippedWeaponSlug",item.modelSlug)
        character:SetAttribute("EquippedWeaponBalanceId",item.balanceId)
        character:SetAttribute("EquippedWeaponUpgradeRank",rank or 0)
        character:SetAttribute("EquippedWeaponHands",if item.id==8 then "both_left" else "right")
        return true
    end,ApplyOwnedUpgrade=function(c,item,rank) c:SetAttribute("EquippedWeaponUpgradeRank",rank);return true end,Unequip=function(c)
        c:SetAttribute("EquippedWeaponSlug","")
        c:SetAttribute("EquippedWeaponHands",nil)
    end,EquipStartup=function()legacyStarts+=1 end,
    InitializeEquipmentAudio=function()end}
local function require(ref)
    local key=ref.Name
    if loaded[key]==nil then loaded[key]=assert(functions[key],key)() end
    return loaded[key]
end
local function module(key) return require({Name=key}) end
local ConfigStorage
function functions.GameOptionsRegistry()
    local result=table.clone(generated)
    if configured then result.starterItems=configured end
    result.characterCreation={enabled=mode=="roster"}
    return result
end
function functions.ItemCatalog()return {Get=lookup,GetBySlug=function(slug)for _,row in ipairs(templates)do if row.slug==slug then return row end end end}end
function functions.BalanceRegistry()return balanceData end
function functions.EnchantPresetData()return upgradeSettings end
function functions.FishQuality()return {Valid=function(item,q)return item and item.slug=="fish_herring" and type(q)=="number" and q%1==0 and q>=1 and q<=5 end}end
function functions.WeaponEquipService()return Weapons end
function functions.WoodCarryService()return {Start=function()end,SetCount=function(_,n) wood=n end}end
function functions.HouseKeys()return {Snapshot=function() return {} end}end
function functions.ConsumableUse()return {Resolve=function()end}end
function functions.CharacterHealing()return {}end
function functions.ServerEventOrder()return {Next=function() events+=1;return events end}end
function functions.FaceEmotionService()return {Bind=function()end}end
function functions.StudioOwnedInventory()return {Start=function()pgStarts+=1 end}end
function functions.CharacterRosterGateway()return {}end
function functions.CharacterCreationSavedColorStore()return {}end
function functions.ArrivalPlots()return {Reserve=function(p,i)
    assert(p:GetAttribute("CharacterCreationPending")==true and i==7);return true
end,Confirm=function()end,List=function()return {}end,Release=function()end}end
local CharacterService={}
local CharacterAssetTemplate,creationSelections,spawning,deathContexts = {},{},{},{}
local createCharacter
local RunService={IsStudio=function()return mode~="published" end}
local SpawnAssets={
    Select=function()return {},1,"human_male","Player","human_male","human","male"end,
    TemplateFor=function()return {}end,
}
local function destroyPreviousCharacter(player)
    if player.Character then player.Character:Destroy();player.Character=nil end
end
local GameplayTestLoadout={
    Get=function(p)return if p:GetAttribute("Game1GameplayTestActive") then {} else nil end,
    Mark=function()end, Origin=function()return "test"end,
    Apply=function()debugStarts+=1; return true end,
}
local Stats={Initialize=function(c)c:SetAttribute("LifeState","Alive")end}
local CharacterStatsService=Stats
local CharacterProgressionService,PlayerSpatialIndex=nil,{Invalidate=function()end}
local Progression={
    LevelForPlayer=function()return 1 end,
    Attach=function(p,c)
        local gold=InventoryApi.Count(p,61)
        if module("StudioEconomyMode").SessionGoldItemId then
            c:SetAttribute("Game1SessionGoldMirror",true)
            c:SetAttribute("Gold",gold)
        end
    end,
}
local CharacterRigService={Build=function()
    if brokenRig then return nil end
    return {visual={},navigationRoot={SetNetworkOwner=function() end}}
end,Finish=function()end,SpawnCFrame=function()return "public-square"end}
local EntityHitboxService={Attach=function()return {count=1}end,Detach=function()end}
local DeathLifecycleService={Cancel=function()end}
local VoidRecovery={Watch=function()end}
local Destination={Resolve=function()return "plaza"end}
local selectedProfile
local CharacterCreationProfileStore={List=function()return {},nil,false end,Get=function()return selectedProfile end,Ready=function()return true end}
function functions.CharacterCreationProfileStore()return CharacterCreationProfileStore end
function functions.NpcCatalog()return npcCatalog end
function functions.NpcPlacedRole()return {QuestName=function(id)return id end}end
function functions.QuestGuideDestination()return {Resolve=function()return nil end}end
function functions.ActorDamageSignals()return {Event=signal()}end
local appliedBuffs={}
function functions.BufferEffects()return {Resolve=function(effect)return {effect=effect}end,CanReceive=function()return true end,Apply=function(character,def)appliedBuffs[def.effect]=true;return true end}end
function functions.NpcInteractionService()return {IsAllowed=function()return true end}end

local WeaponEquipService=Weapons
local StudioEconomyMode, RespawnEquipment, SpawnProfile
local function testEnvironment(which, rows, flags)
    mode,configured=which,rows
    selectedProfile=if which=="roster" then {id="profile_a",xp=0,gold=7} elseif which=="published" then {id="profile_auto",xp=0,gold=0} else nil
    appliedBuffs={}
    unmounted=flags and flags.noVisual
    rendererFail=flags and flags.gripFailure
    brokenRig=false
    loaded={}
    services={}
    Players,Workspace={PlayerRemoving=signal()},{}
    remotes={Game1Remotes=node("Game1Remotes")}
    services.Players,services.ReplicatedStorage,services.RunService=Players,node("ReplicatedStorage"),RunService
    Players.GetPlayerFromCharacter=function(_,actor)return actor and actor.owner end
    services.HttpService={GenerateGUID=function() serial+=1;return string.format("00000000-0000-4000-8000-%012x",serial) end}
    services.ServerStorage=object("ServerStorage")
    if mode=="pg" then services.ServerStorage:SetAttribute("Game1StudioOwnedInventory",true) end
    StudioEconomyMode,RespawnEquipment=module("StudioEconomyMode"),module("CharacterRespawnEquipment")
    SpawnProfile=module("CharacterSpawnProfile")
    InventoryApi=module("ItemInventoryService")
    InventoryApi.Start()
    if which=="roster" or which=="published" then module("NpcQuestRuntime").Start(function()end,function()end);module("NpcBufferService").Start() end
    InventoryApi.Committed:Connect(function() events+=1 end)
    receipts,notes,warning,events,equipCount,legacyStarts,debugStarts,wood=0,0,"",0,0,0,0,0
    upgradeReceipts={}
    local p=object("Player")
    p.Name,p.UserId,p.Parent="owner",15,Players
    return setmetatable(p,{
        __index=function(self,key) if key=="Character" then return rawget(self,"actor") end end,
        __newindex=function(self,key,value)
            if key=="Character" then
                if value then statsBeforeCharacter=value:GetAttribute("EquippedItemInstanceId");value.owner=self end
                rawset(self,"actor",value)
            else rawset(self,key,value) end
        end,
    })
end
`,
        ...Object.entries(files).map(([name,path])=>'functions.'+name+'=function()\n'+read(path)+'\nend'),
        character.slice(character.indexOf('local function canReturn('),until),
        'local defaultSpawn='+delegate[0].slice(0,-1),
        String.raw`
local function gateway()
    return module("CharacterCreationGateway").new(false,function()return true end,defaultSpawn,
        function()end,{},destroyPreviousCharacter,{selectionEnabled=true})
end
local function snapshot(p)
    local view=remotes.GetItemInventory.OnServerInvoke(p)
    assert(view.ready)
    local counts,ids={},{}
    for _,row in ipairs(view.items) do
        counts[row.itemId]=(counts[row.itemId] or 0)+row.quantity
        if row.instanceId then ids[row.itemId]=row.instanceId end
    end
    return counts,ids,view.revision
end
local function enter(p)
    local g=gateway()
    g:Join(p)
    assert(p.Character==nil and p:GetAttribute("CharacterCreationPending")==true)
    if mode=="roster" or mode=="published" then assert(not remotes.GetItemInventory.OnServerInvoke(p).ready)
    elseif mode~="pg" then
        local before,_,revision=snapshot(p)
        if revision==0 then assert(next(before)==nil) end
    end
    return g:FinishArrival(p,"human_male",nil,nil,7,nil,false).ok
end
for _,which in ipairs({"studio"}) do
    local player=testEnvironment(which)
    assert(StudioEconomyMode.SessionOwned and StudioEconomyMode.SessionGoldItemId==61)
    -- Template failure still gets no items; a subsequent successful world entry gets them once.
    brokenRig=true; assert(not enter(player)); assert(not next((snapshot(player))))
    brokenRig=false; assert(enter(player)); assert(player.Character:GetAttribute("LifeState")=="Alive")
    local counts,ids,revision=snapshot(player)
    assert(revision==1 and counts[1]==3 and counts[5]==1 and counts[40]==1 and counts[61]==2)
    assert(ids[5]~=ids[40] and #ids[5]==36 and #ids[40]==36)
    assert(statsBeforeCharacter==ids[5] and player.Character:GetAttribute("EquippedWeaponBalanceId")=="weapon_001")
    assert(player.Character:GetAttribute("EquippedWeaponHands")=="right" and player.Character:GetAttribute("Gold")==2)
    assert(equipCount==1 and notes==1 and wood==3 and receipts==0 and events==0 and legacyStarts==0)
    local previous=player.Character
    previous:SetAttribute("LifeState","DeathIdle")
    previous:SetAttribute("ReturnToTownAvailable",true)
    local nextActor=assert(createCharacter(player,"human_male",true,nil,nil,{previous=previous,destination="square"}))
    assert(previous.destroyed and nextActor:GetAttribute("LifeState")=="Reviving")
    assert(nextActor:GetAttribute("EquippedItemInstanceId")==ids[5] and nextActor:GetAttribute("Gold")==2)
    local _,stillIds,stillRevision=snapshot(player)
    assert(stillRevision==1 and stillIds[5]==ids[5] and equipCount==2 and notes==1 and receipts==0)
    -- Even re-entering the same Player on an empty character model cannot refill the same session owner.
    destroyPreviousCharacter(player); assert(enter(player))
    local _,retained,lastRevision=snapshot(player)
    assert(lastRevision==1 and retained[5]==ids[5] and notes==1)
    Players.PlayerRemoving:Fire(player)
    local delivered,_,zero=snapshot(player)
    assert(zero==0 and not next(delivered))
end
local empty=testEnvironment("studio",{})
assert(enter(empty))
assert(not next((snapshot(empty))) and equipCount==0 and notes==0)
local later=testEnvironment("studio",{{itemId=8,quantity=1,equip=true}})
assert(enter(later))
assert(snapshot(later)[8]==1 and later.Character:GetAttribute("EquippedWeaponHands")=="both_left")
local protected=testEnvironment("pg")
assert(enter(protected))
assert(equipCount==0 and notes==0 and receipts==0 and events==0 and pgStarts==1 and remotes.GetItemInventory==nil)
-- Actual world-entry adapter, inventory, quest runtime and paid NPC buffer share one selected profile.
local roster=testEnvironment("roster")
assert(StudioEconomyMode.RosterOwned and StudioEconomyMode.SessionGoldItemId==61)
local profileA=selectedProfile
assert(enter(roster),warning)
local a,idsA,revisionA=snapshot(roster)
assert(a[61]==9 and profileA.gold==9 and a[5]==1 and profileA.gameplayInventory.schemaVersion==1)
local quests=module("NpcQuestRuntime")
local ron=npcCatalog.questDefinitions.quest_2.giverNpcId
local options=quests.Options(roster,ron);assert(#options==3)
assert(quests.Perform(roster,ron,"quest_2","accept"))
assert(InventoryApi.Count(roster,61)==10 and profileA.gold==10)
local npc=object("Model");npc:SetAttribute("NpcRoleId","r_0995834cd5224828963e48e4988daab8")
assert(module("NpcBufferService").Open(roster,npc,"buffer_001"))
local purchase=remotes.NpcBufferPurchase.OnServerInvoke(roster,"might")
assert(purchase.ok and appliedBuffs.might and InventoryApi.Count(roster,61)==5 and profileA.gold==5)
assert(InventoryApi.GrantFish(roster,76,3))
local scroll=assert(module("ItemCatalog").GetBySlug("upgrade_scroll_d"))
assert(InventoryApi.Grant(roster,{[scroll.id]=1}))
local _,upgradeIds,upgradeRev=snapshot(roster)
local upgraded=remotes.UpgradeOwnedWeapon.OnServerInvoke(roster,upgradeIds[5],upgradeRev,roster.Character,scroll.id)
assert(upgraded.ok and upgraded.success and upgraded.rank==1 and upgraded.attack==16)
assert(InventoryApi.Count(roster,scroll.id)==0 and roster.Character:GetAttribute("EquippedWeaponUpgradeRank")==1)
assert(#upgradeReceipts==1 and upgradeReceipts[1].player==roster)
local paidUpgrade=upgradeReceipts[1].data
assert(paidUpgrade.character==roster.Character and paidUpgrade.outcome=="success" and paidUpgrade.serial>0
    and #paidUpgrade.spent==1 and paidUpgrade.spent[1].itemId==scroll.id and paidUpgrade.spent[1].amount==-1)
assert(not remotes.UpgradeOwnedWeapon.OnServerInvoke(roster,upgradeIds[5],upgradeRev,roster.Character,scroll.id).ok)
assert(#upgradeReceipts==1,"rejected replay must not publish an outcome")
local profileB={id="profile_b",xp=0,gold=0}
destroyPreviousCharacter(roster);selectedProfile=profileB
assert(enter(roster),warning);local b,idsB,revisionB=snapshot(roster)
assert(b[61]==2 and idsB[5]~=idsA[5] and revisionB>revisionA and #quests.Options(roster,ron)==3)
assert(quests.View(roster,ron,"quest_2").status=="offer" and not b[76])
destroyPreviousCharacter(roster);selectedProfile=profileA
assert(enter(roster),warning);local a2,idsA2,revisionA2=snapshot(roster)
assert(a2[61]==5 and a2[76]==1 and idsA2[5]==idsA[5] and revisionA2>revisionB)
assert(quests.View(roster,ron,"quest_2").status=="active")
assert(not quests.Perform(roster,ron,"quest_2","accept"))
assert(profileA.gameplayInventory.items and profileA.gameplayQuests.rows[1].id=="quest_2")
-- Selection/save boundary blocks purchases until the active profile is restored.
roster:SetAttribute("CharacterCreationPending",true)
assert(not InventoryApi.Take(roster,{[61]=1}))
assert(not remotes.NpcBufferPurchase.OnServerInvoke(roster,"earth").ok)
roster:SetAttribute("CharacterCreationPending",false)
-- Resume from the isolated GP actor without another starter grant or losing the owned GUID.
roster.Character:SetAttribute("Game1GameplayTestOwner",roster.UserId)
local restored=assert(createCharacter(roster,"human_male"))
assert(restored:GetAttribute("Game1GameplayProfileId")==profileA.id)
assert(restored:GetAttribute("EquippedItemInstanceId")==idsA[5] and InventoryApi.Count(roster,61)==5)
assert(quests.View(roster,ron,"quest_2").status=="active")
assert(quests.Perform(roster,ron,"quest_4","claim_instant"))
assert(InventoryApi.Count(roster,61)==1005 and not quests.Perform(roster,ron,"quest_4","claim_instant"))
-- Reconstruct the server-side engines from only the profile checkpoint.
local restoredProfile=profileA
local rejoined=testEnvironment("published")
assert(StudioEconomyMode.RosterOwned and not module("GameOptions").CharacterCreationSettings().enabled)
selectedProfile=restoredProfile
assert(enter(rejoined),warning)
assert(InventoryApi.Count(rejoined,61)==1005 and InventoryApi.Count(rejoined,76)==1)
local q2=module("NpcQuestRuntime")
assert(q2.View(rejoined,ron,"quest_2").status=="active" and q2.View(rejoined,ron,"quest_4").status=="completed")
assert(not q2.Perform(rejoined,ron,"quest_4","claim_instant"))
local got=remotes.GetItemInventory.OnServerInvoke(rejoined);local fishQuality
for _, row in ipairs(got.items) do if row.itemId==76 then fishQuality=row.quality end end
assert(fishQuality==3)
local foundRank
for _,row in ipairs(got.items) do if row.instanceId==upgradeIds[5] then foundRank=row.upgradeRank end end
assert(foundRank==1 and rejoined.Character:GetAttribute("EquippedWeaponUpgradeRank")==1, tostring(foundRank).."/"..tostring(rejoined.Character:GetAttribute("EquippedWeaponUpgradeRank")))
print("profile gameplay: isolated profiles, migrated gold, Ron quests, paid buff, GP return, exact gear and fish quality, published reload with creation OFF and no double claims PASS")
local fresh=testEnvironment("published")
assert(StudioEconomyMode.RosterOwned and not module("GameOptions").CharacterCreationSettings().enabled)
assert(enter(fresh),warning)
assert(selectedProfile.gameplayInventory.schemaVersion==1 and InventoryApi.Count(fresh,61)==2)
assert(InventoryApi.Count(fresh,5)==1 and fresh.Character:GetAttribute("Game1GameplayProfileId")==selectedProfile.id)


local tester=testEnvironment("studio")
tester:SetAttribute("Game1GameplayTestActive",true)
assert(enter(tester));assert(not next((snapshot(tester))) and debugStarts==1 and equipCount==0)
local before=testEnvironment("studio")
before.Character=object("Model");before.Character.Parent=Workspace
assert(InventoryApi.Grant(before,{[61]=1}))
destroyPreviousCharacter(before)
assert(enter(before));assert(snapshot(before)[61]==1 and snapshot(before)[5]==nil and equipCount==0)
for _,flags in ipairs({{noVisual=true},{gripFailure=true}}) do
    local p=testEnvironment("studio",nil,flags)
    assert(enter(p));local c,ids,r=snapshot(p)
    assert(c[5]==1 and #ids[5]==36 and r==1 and notes==1 and events==0)
    assert(p.Character:GetAttribute("EquippedItemInstanceId")==nil and warning:find("starter%-items"))
end
local over=testEnvironment("studio",{{itemId=5,quantity=30,equip=true},{itemId=61,quantity=1}})
assert(enter(over)); local counts,_,rev=snapshot(over)
assert(not next(counts) and rev==0 and warning:find("inventory_full") and notes==0)
for _,rows in ipairs({
    {{itemId=5,quantity=1},{itemId=999,quantity=1}},
    {{itemId=5,quantity=1},{itemId=5,quantity=1}},
    {{itemId=61,quantity=1,equip=true}},
    {{itemId=5,quantity=1.5}},
}) do
    local rejected=testEnvironment("studio",rows)
    assert(enter(rejected))
    local absent,_,version=snapshot(rejected)
    assert(not next(absent) and version==0 and notes==0 and warning:find("starter%-items"))
end
local angler=testEnvironment("studio",{})
assert(enter(angler))
assert(InventoryApi.GrantFish(angler,76,3))
assert(InventoryApi.GrantFish(angler,76,5))
assert(InventoryApi.GrantFish(angler,76,3))
assert(not InventoryApi.GrantFish(angler,76,0))
local caught=remotes.GetItemInventory.OnServerInvoke(angler)
assert(caught.ready and #caught.items==2 and caught.items[1].quality==3 and caught.items[1].quantity==2 and caught.items[2].quality==5 and caught.items[2].quantity==1)
assert(caught.items[1].itemId==76 and caught.items[2].itemId==76)
-- Isolated authoring fixture forces a real failed roll (not a rejected RPC).
local savedChance=upgradeSettings.upgrade.successByRank[1]
upgradeSettings.upgrade.successByRank[1]=0
local failedOwner=testEnvironment("studio",{{itemId=5,quantity=1,equip=true},{itemId=scroll.id,quantity=1}})
assert(enter(failedOwner))
local _,failIds,failRev=snapshot(failedOwner)
assert(not remotes.UpgradeOwnedWeapon.OnServerInvoke(failedOwner,failIds[5],failRev,{},scroll.id).ok)
assert(#upgradeReceipts==0 and InventoryApi.Count(failedOwner,scroll.id)==1)
local failed=remotes.UpgradeOwnedWeapon.OnServerInvoke(failedOwner,failIds[5],failRev,failedOwner.Character,scroll.id)
assert(failed.ok and failed.success==false and failed.rank==0 and InventoryApi.Count(failedOwner,scroll.id)==0)
assert(#upgradeReceipts==1 and upgradeReceipts[1].player==failedOwner
    and upgradeReceipts[1].data.character==failedOwner.Character
    and upgradeReceipts[1].data.outcome=="fail" and upgradeReceipts[1].data.serial>0)
upgradeSettings.upgrade.successByRank[1]=savedChance
print("starter items: actual published/session spawn, Gold, unique gear, ordinary respawn, mode gates and atomic denial; real GrantFish and upgrade success/failure receipt PASS")
`
    ].join('\n');
    try { await vm.loadstring(code,'starter-items actual services',true)(); } catch(error) { const n=Number(String(error).match(/services.*?:(\d+):/)?.[1]); if(n) console.error(code.split('\n').slice(n-4,n+3).map((line,i)=>`${n-3+i}: ${line}`).join('\n')); throw error; }
} finally { vm.destroy(); }
