// Offline Roblox object doubles. Optional PostgreSQL-produced fixture from test_economy_catalog_postgres.py.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const paths = [
  'src/server/inventory/StudioEconomyMode.luau', 'src/server/inventory/StudioEconomyHttp.luau',
  'src/server/inventory/OwnedInventorySession.luau', 'src/server/inventory/StudioOwnedInventory.luau',
  'src/server/inventory/ItemInventoryService.luau', 'src/server/character/CharacterService.luau',
  'src/server/bootstrap/ServiceCatalog.luau', 'src/client/inventory/DevInventoryController.luau',
  'src/client/inventory/DevInventoryView.luau', 'src/client/inventory/InventoryPanel.luau',
  'src/client/inventory/HotbarBindings.luau', 'src/shared/items/OwnershipKind.luau',
];
const root = new URL('../../', import.meta.url);
const fixture = process.env.GAME1_TEST_OWNED_FIXTURE
  ? JSON.parse(readFileSync(process.env.GAME1_TEST_OWNED_FIXTURE, 'utf8'))
  : {
      owner: { characterId: '79aaaff0-d336-4ffc-b4d6-18770f4ba663', accountId: 12 }, gearId: 9,
      snapshot: { revision: 1, items: [
        {slot:1, itemId:1, quantity:5},
        {slot:2, itemId:9, quantity:1, instanceId:'5ee92f4b-5aad-4fef-a162-f0fab73bb6ec'},
        {slot:3, itemId:9, quantity:1, instanceId:'540724f5-a414-4cf2-af99-f7fa8f7488e0'},
      ]},
    };
function lua(v) {
  if (v === null) return 'nil';
  if (typeof v === 'string') return JSON.stringify(v);
  if (typeof v !== 'object') return String(v);
  if (Array.isArray(v)) return '{' + v.map(lua).join(',') + '}';
  return '{' + Object.entries(v).map(([k,x]) => '[' + lua(k) + ']=' + lua(x)).join(',') + '}';
}
const state = await LuauState.createAsync();
const modules = [];
for (const path of paths) {
  const name = path.split('/').at(-1).replace('.luau','');
  const source = readFileSync(new URL(path, root), 'utf8');
  state.loadstring(source, path, true);
  if (paths.indexOf(path) < 4 || ['HotbarBindings','OwnershipKind'].includes(name)) modules.push('modules.' + name + '=function()\n' + source + '\nend');
}
const test = `
local fixture = ${lua(fixture)}
local flags = {studio=false, enabled=true, isolated=true, auth=true, http=true}
local callbacks = {}
local Players = {PlayerRemoving={Connect=function(_,cb) table.insert(callbacks,cb) end}}
local Storage = {GetAttribute=function(_,name)
  if name=="Game1StudioOwnedInventory" then return flags.enabled end
  if name=="Game1SessionOwnedInventory" then return false end
  assert(name=="Game1StudioEconomyIsolated"); return flags.isolated
end}
local function wait(self,name) return setmetatable({Name=name},{__index=self}) end
local any = {WaitForChild=wait}
local script = {Parent=setmetatable({Parent=any},{__index=any})}
local serviceFolder = {}
local function instance()
  return setmetatable({SetAttribute=function(self,k,v) self[k]=v end}, {__newindex=function(self,key,value)
    rawset(self,key,value)
    if key=="Parent" then value[self.Name]=self end
  end})
end
local Instance = {new=function(class) assert(class=="RemoteFunction"); return instance() end}
local now=0
local os={clock=function() now += 1; return now end}
local capture, callbacksDuringRequest = nil, nil
local calls, equipCalls = 0, 0
local failNextEquip = false
local backend=fixture.snapshot
local Http = {
  GetSecret = function(_, name)
    assert(name==(if flags.isolated then "GAME1_ISOLATED_ECONOMY_TOKEN" else "GAME1_ECONOMY_RUNTIME_TOKEN"))
    if not flags.auth then error("missing test secret") end
    return {AddPrefix=function(_,prefix) assert(prefix=="Bearer ");return "fixture header" end}
  end,
  JSONEncode = function(_, input) capture=input; return "test JSON wire body" end,
  JSONDecode = function(_, response) assert(response=="test snapshot"); return backend end,
  RequestAsync = function(_, request)
    calls += 1
    local port = if flags.isolated then "43825" else "43821"
    assert(request.Url=="http://127.0.0.1:"..port.."/api/economy/runtime/inventory")
    assert(request.Method=="POST" and request.Headers.Authorization=="fixture header")
    assert(request.Body=="test JSON wire body")
    if callbacksDuringRequest then callbacksDuringRequest() end
    if not flags.http then return {Success=false,StatusCode=503} end
    if capture.accountId ~= fixture.owner.accountId then return {Success=false,StatusCode=403} end
    return {Success=true,StatusCode=200,Body="test snapshot"}
  end,
}
local function char()
  local s={LifeState="Alive",EquippedWeaponSlug=""}
  return {GetAttribute=function(_,k) return s[k] end,SetAttribute=function(_,k,v) s[k]=v end}
end
local function actor(account) return {UserId=account,Parent=Players,Character=char()} end
local a=actor(fixture.owner.accountId)
local game={GetService=function(_,key)
  return ({Players=Players,ReplicatedStorage=any,ServerStorage=Storage,HttpService=Http,
      RunService={IsStudio=function() return flags.studio end}})[key]
end}
local modules,cache={},{
  GameOptions={CharacterCreationSettings=function()return {enabled=true}end},
  ItemCatalog={Get=function(id)
    return if id==1 then {slug="wood",kind="material",maxStack=100}
      elseif id==fixture.gearId then {slug="item_template",kind="weapon",modelSlug="fixture_blade",balanceId="weapon_001"}
      else nil end},
  DevInventoryConfig={InventorySlots=30,HotbarSlots=10,StubLetters={sword="s"}},
  WeaponEquipService={
    ResolveItem=function(item) if item.modelSlug=="fixture_blade" and item.balanceId=="weapon_001" then return {balanceId="weapon_001", weaponType="sword", modelAssetId="123", status="PUBLISHED"} end end,
    EquipItem=function(character,item)
      assert(item.modelSlug=="fixture_blade" and item.balanceId=="weapon_001")
      equipCalls += 1
      if failNextEquip then failNextEquip=false; character:SetAttribute("EquippedWeaponSlug",""); return false end
      character:SetAttribute("EquippedWeaponSlug",item.modelSlug)
      character:SetAttribute("EquippedWeaponBalanceId",item.balanceId)
      return true
    end,
    Unequip=function(character)
      character:SetAttribute("EquippedWeaponSlug","")
    end,
  },
}
local function require(ref)
  local k=if type(ref)=="table" then ref.Name else ref
  if not cache[k] then cache[k]=assert(modules[k],k)() end
  return cache[k]
end
${modules.join('\n')}
-- The enabled attribute alone must not start a published-server remote.
assert(require("StudioEconomyMode").Enabled==false and require("StudioEconomyMode").Isolated==false)
require("StudioOwnedInventory").Start(serviceFolder,function() return {} end)
assert(next(serviceFolder)==nil)
flags.studio=true
flags.enabled=false
cache.StudioEconomyMode=nil
assert(not require("StudioEconomyMode").Enabled and not require("StudioEconomyMode").Isolated)
flags.enabled=true
flags.isolated=false
cache.StudioEconomyMode=nil
cache.StudioEconomyHttp=nil
assert(require("StudioEconomyHttp").Snapshot(fixture.owner).revision==fixture.snapshot.revision)
flags.isolated=true
for _, key in {"StudioEconomyMode","StudioOwnedInventory","StudioEconomyHttp"} do cache[key]=nil end
local mode = require("StudioEconomyMode")
assert(mode.Enabled and mode.Isolated)
mode.Bind(a.Character,a.UserId,fixture.owner.characterId)
require("StudioOwnedInventory").Start(serviceFolder,function() return {} end)
local inventory = serviceFolder.GetItemInventory.OnServerInvoke
local select = serviceFolder.UseOwnedInventoryItem.OnServerInvoke
local snapshot = inventory(a)
assert(snapshot.ready and #snapshot.items==3 and capture.characterId==fixture.owner.characterId)
local gear, other
for _, row in snapshot.items do
  if row.instanceId then if gear then other=row else gear=row end
  else assert(row.kind=="material" and row.quantity==5) end
end
assert(gear and other and gear.equippable and other.instanceId~=gear.instanceId and gear.kind=="weapon")
local bindings = require("HotbarBindings").Create(cache.DevInventoryConfig)
bindings.SetItems(snapshot.items); assert(bindings.Assign(1,gear.slot))
local old=gear.slot
local moved=table.clone(gear); moved.slot=8
bindings.SetItems({moved, other})
assert(bindings.Bound(1)==8 and bindings.Bound(1)~=old)
bindings.SetItems({other})
assert(bindings.Bound(1)==nil)
assert(select(a,gear.instanceId).ok and equipCalls==1)
assert(a.Character:GetAttribute("EquippedItemInstanceId")==gear.instanceId)
assert(select(a,gear.instanceId).ok and equipCalls==1)
assert(select(a,other.instanceId).ok and equipCalls==2)
assert(a.Character:GetAttribute("EquippedItemInstanceId")==other.instanceId)
assert(select(a,"",a.Character,gear.instanceId).error=="equipment_changed")
assert(select(a,"",char(),other.instanceId).error=="character_unavailable")
assert(a.Character:GetAttribute("EquippedItemInstanceId")==other.instanceId)
assert(select(a,"",a.Character,other.instanceId).ok and a.Character:GetAttribute("EquippedItemInstanceId")==nil)
flags.http=false
assert(not inventory(a).ready and not select(a,gear.instanceId).ok and equipCalls==2)
flags.http=true
local stranger=actor(a.UserId+1)
assert(not inventory(stranger).ready)
mode.Bind(stranger.Character,stranger.UserId,fixture.owner.characterId)
assert(inventory(stranger).reason=="economy_owner_denied")
local oldChar=a.Character
callbacksDuringRequest=function() a.Character=char() end
assert(select(a,gear.instanceId).error=="character_changed")
assert(oldChar:GetAttribute("EquippedItemInstanceId")==nil and equipCalls==2)
callbacksDuringRequest=nil
for _, cb in callbacks do cb(a) end
local reconnect=actor(a.UserId)
mode.Bind(reconnect.Character,reconnect.UserId,fixture.owner.characterId)
assert(inventory(reconnect).items[gear.slot].instanceId==gear.instanceId)
assert(select(reconnect,gear.instanceId).ok and equipCalls==3)
failNextEquip=true
assert(select(reconnect,other.instanceId).error=="equip_failed")
assert(equipCalls==5 and reconnect.Character:GetAttribute("EquippedItemInstanceId")==gear.instanceId
  and reconnect.Character:GetAttribute("EquippedWeaponSlug")=="fixture_blade")
backend = {revision=2,items={{slot=1,itemId=20000000,quantity=1}}}
assert(inventory(reconnect).reason=="economy_catalog_outdated")
backend = {revision=3,items={}}
assert(inventory(reconnect).ready and reconnect.Character:GetAttribute("EquippedItemInstanceId")==nil)
return true
`;
try {
  assert.deepEqual(await state.loadstring(test, 'studio-owned-flow', true)(), [true]);
  console.log('PASS: '+paths.length+' Luau modules; Studio-only guard, owned snapshot, stable shortcuts, equip, unequip, reconnect and explicit failures.');
} finally { state.destroy(); }
