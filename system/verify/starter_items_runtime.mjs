// Exact saved Options projection -> actual world entry / session inventory ownership.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const registry=execFileSync(process.env.PYTHON||'python',['system/verify/test_starter_items_options.py','--projection'],{cwd:root,encoding:'utf8'});
const items=JSON.parse(read('assets/manifests/items.json')).items;
const asLua=v=>v===null?'nil':typeof v==='string'?JSON.stringify(v):typeof v!=='object'?String(v):
  Array.isArray(v)?'{'+v.map(asLua).join(',')+'}':'{'+Object.entries(v).map(([k,x])=>'['+asLua(k)+']='+asLua(x)).join(',')+'}';
const files={
    GameOptions:'src/shared/GameOptions.luau', DevInventoryConfig:'src/shared/inventory/DevInventoryConfig.luau',
    OwnershipKind:'src/shared/items/OwnershipKind.luau', StarterItems:'src/server/inventory/StarterItems.luau',
    StudioEconomyMode:'src/server/inventory/StudioEconomyMode.luau', ItemStackInventory:'src/server/inventory/ItemStackInventory.luau',
    OwnedInventorySession:'src/server/inventory/OwnedInventorySession.luau', ItemInventoryService:'src/server/inventory/ItemInventoryService.luau',
    CharacterRespawnEquipment:'src/server/character/CharacterRespawnEquipment.luau',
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
        `local templates=${asLua(items)}\nlocal generated=(function()\n${registry}\nend)()`,
        String.raw`
local Players,Workspace
local functions,loaded,remotes={},{},{}
local mode,configured,statsBeforeCharacter,pending,unmounted,brokenRig,bounds,rendererFail
local receipts,notes,warning,events,serial=0,0,"",0,0
local function signal()
    local callbacks={}
    return {Connect=function(_,callback) table.insert(callbacks,callback) end,
        Fire=function(_,...) for _,callback in ipairs(callbacks) do callback(...) end end}
end
local function node(name)
    return {Name=name,WaitForChild=function(_,key) return node(key) end,
        FindFirstChild=function(_,key) if name=="ReplicatedStorage" or name=="Game1Remotes" then return remotes[key] end end}
end
local function object(kind)
    local attrs={}
    return {kind=kind,IsA=function(_,value)return kind==value end,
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
        if self.Name=="RewardReceipt" then receipts+=1 end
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
    end,EquipItem=function(character,item,silent)
        assert(silent==true) -- same normal OwnedInventorySession.Use call, no startup weapon / stub
        if rendererFail then return false,"grip_missing" end
        equipCount+=1
        character:SetAttribute("EquippedWeaponSlug",item.modelSlug)
        character:SetAttribute("EquippedWeaponBalanceId",item.balanceId)
        character:SetAttribute("EquippedWeaponHands",if item.id==8 then "both_left" else "right")
        return true
    end,Unequip=function(c)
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
function functions.ItemCatalog()return {Get=lookup}end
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
local function selectedCharacter()return {},1,"human_male","Player","human_male","human","male"end
local function templateFor()return {}end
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
local CharacterCreationProfileStore={List=function()return {},nil,false end}
local WeaponEquipService=Weapons
local Inventory={FindFirstChild=function(_,key) return node(key) end}
local StudioEconomyMode, RespawnEquipment
local function testEnvironment(which, rows, flags)
    mode,configured=which,rows
    unmounted=flags and flags.noVisual
    rendererFail=flags and flags.gripFailure
    brokenRig=false
    loaded={}
    services={}
    Players,Workspace={PlayerRemoving=signal()},{}
    remotes={Game1Remotes=node("Game1Remotes")}
    services.Players,services.ReplicatedStorage,services.RunService=Players,node("ReplicatedStorage"),RunService
    services.HttpService={GenerateGUID=function() serial+=1;return string.format("00000000-0000-4000-8000-%012x",serial) end}
    services.ServerStorage=object("ServerStorage")
    if mode=="pg" then services.ServerStorage:SetAttribute("Game1StudioOwnedInventory",true) end
    StudioEconomyMode,RespawnEquipment=module("StudioEconomyMode"),module("CharacterRespawnEquipment")
    InventoryApi=module("ItemInventoryService")
    InventoryApi.Start()
    InventoryApi.Committed:Connect(function() events+=1 end)
    receipts,notes,warning,events,equipCount,legacyStarts,debugStarts,wood=0,0,"",0,0,0,0,0
    local p=object("Player")
    p.Name,p.UserId,p.Parent="owner",15,Players
    return setmetatable(p,{
        __index=function(self,key) if key=="Character" then return rawget(self,"actor") end end,
        __newindex=function(self,key,value)
            if key=="Character" then
                if value then statsBeforeCharacter=value:GetAttribute("EquippedItemInstanceId") end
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
    if mode~="pg" then
        local before,_,revision=snapshot(p)
        if revision==0 then assert(next(before)==nil) end
    end
    return g:FinishArrival(p,"human_male",nil,nil,7,nil,false).ok
end
for _,which in ipairs({"studio","published"}) do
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
for _,which in ipairs({"roster","pg"}) do
    local protected=testEnvironment(which)
    assert(enter(protected))
    assert(equipCount==0 and notes==0 and receipts==0 and events==0)
    if which=="roster" then assert(not next((snapshot(protected)))) else assert(pgStarts==1 and remotes.GetItemInventory==nil) end
end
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
print("starter items: actual published/session spawn, Gold, unique gear, ordinary respawn, mode gates and atomic denial; real GrantFish to GetItemInventory quality projection PASS")
`
    ].join('\n');
    await vm.loadstring(code,'starter-items actual services',true)();
} finally { vm.destroy(); }
