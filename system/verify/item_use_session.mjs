// Optional: set LUAU_WEB_MODULE=file:///.../luau-web/src/index.js.
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const source = path => fs.readFileSync(fileURLToPath(new URL(path, root)), 'utf8');
const inventory = 'src/server/inventory/';
const tested = [
  'src/client/HudIconArt.luau', 'src/client/inventory/DevInventoryController.luau',
  'src/client/inventory/DevInventoryView.luau', 'src/client/inventory/InventoryPanel.luau',
  'src/server/character/CharacterHealing.luau', inventory+'ConsumableUse.luau',
  inventory+'ItemInventoryService.luau', inventory+'ItemStackInventory.luau',
  'src/server/weapon/WeaponSelectionService.luau', 'src/shared/items/ItemCatalog.luau',
];
const lua = await LuauState.createAsync();
try {
  for (const path of tested) lua.loadstring(source(path), path, true);
  const stack = source(inventory+'ItemStackInventory.luau');
  const use = source(inventory+'ConsumableUse.luau');
  const hp = source('src/server/character/CharacterHealing.luau');
  const service = source(inventory+'ItemInventoryService.luau');
  await lua.loadstring([
    'local function node(name) return {Name = name, WaitForChild = function(_,n) return node(n) end} end',
    'local Players = {PlayerRemoving = {Connect = function() end}}',
    'local Shared = node("Game1Shared")',
    'local Remotes = {children = {}, FindFirstChild = function(self,n) return self.children[n] end}',
    'local RS = {WaitForChild = function() return Shared end, FindFirstChild = function() return Remotes end}',
    'local game = {GetService = function(_, key) return if key == "Players" then Players else RS end}',
    'local Instance = {new = function(kind) if kind == "BindableEvent" then return {Event={},Fire=function() end} end; return setmetatable({IsA = function(_,k) return kind == k end, FireClient = function() end},{__newindex = function(t,k,v) if k == "Parent" then v.children[t.Name]=t end; rawset(t,k,v) end}) end}',
    'local now = 0; local os = {clock = function() now += 1; return now end}',
    'local function typeof(v) return if type(v) == "table" and v.mockPlayer then "Instance" else type(v) end',
    'local rows = {[1] = {id=1,slug="soup",name="Soup",kind="material",maxStack=5,use={effect="restore_hp",amount=13}}, [2] = {id=2,slug="food_draft",kind="material",maxStack=5,use={effect="pending"}}, [3] = {id=3,slug="wood",kind="material",maxStack=9999}, [4] = {id=4,slug="retired",kind="material",maxStack=5,retired=true,use={effect="restore_hp",amount=13}}}',
    'local modules = {ItemCatalog = {Get=function(id) return rows[id] end}, DevInventoryConfig={InventorySlots=10,StarterTypes={}}, StudioEconomyMode={Enabled=false}, WoodCarryService={Start=function() end,SetCount=function() end}, HouseKeys={Snapshot=function() return {} end}, PublishedDebugAccess={}}',
    'local function require(ref) return assert(modules[ref.Name],ref.Name) end',
    'modules.OwnershipKind = (function()', source('src/shared/items/OwnershipKind.luau'), 'end)()',
    'modules.ServerEventOrder = (function()', source('src/server/ServerEventOrder.luau'), 'end)()',
    'modules.ItemStackInventory = (function()', stack, 'end)()',
    'modules.ConsumableUse = (function()', use, 'end)()',
    'modules.CharacterHealing = (function()', hp, 'end)()',
    'modules.RewardReceipts = {Start=function()end,Deltas=function() return {} end,Items=function()end}',
    'local container = node("inventory"); container.Parent = node("server"); local script = {Parent=container}',
    'local svc = (function()', service, 'end)()',
    'local attrs = {HP=45,MaxHP=50,LifeState="Alive",Damageable=true}',
    'local avatar = {Parent=true,GetAttribute=function(_,a) return attrs[a] end,SetAttribute=function(_,a,v) attrs[a]=v end}',
    'local p = {mockPlayer=true,IsA=function(_,k) return k=="Player" end,Parent=Players,Character=avatar}',
    'svc.Start()',
    'assert(svc.Grant(p,{[1]=2,[2]=1,[3]=1}))',
    'local request = Remotes.children.ConsumeInventoryItem.OnServerInvoke',
    'local get = Remotes.children.GetItemInventory.OnServerInvoke',
    'local before = get(p); assert(before.revision == 1 and before.items[1].consumable and not before.items[2].consumable)',
    'assert(request(p,1,before.revision,{}).error == "character_unavailable")',
    'assert(request(p,2,before.revision,avatar).error == "item_unusable")',
    'assert(request(p,3,before.revision,avatar).error == "item_unusable")',
    'assert(request(p,4,before.revision,avatar).error == "item_unusable")',
    'assert(request(p,999,before.revision,avatar).error == "item_unusable")',
    'assert(get(p).revision == before.revision and attrs.HP == 45)',
    'assert(request(p,1,before.revision,avatar).ok and attrs.HP == 50)',
    'local after = get(p); assert(after.revision == before.revision+1 and after.items[1].quantity == 1)',
    'assert(request(p,1,before.revision,avatar).error == "inventory_changed")',
    'assert(request(p,1,after.revision,avatar).error == "health_does_not_need_restore")',
    'assert(get(p).items[1].quantity == 1 and get(p).revision == after.revision)',
    'attrs.HP = 20; assert(request(p,1,after.revision,avatar).ok and attrs.HP == 33)',
    'assert(request(p,1,get(p).revision,avatar).error == "insufficient_items" and attrs.HP == 33)',
    'assert(get(p).items[1].itemId ~= 1)',
    'return true',
  ].join('\n'), 'verified item use path', true)();
  console.log('PASS: 10 Luau files; server RPC, stack ownership, capped effect, stale retry, no-op/invalid rejection and character guard');
} finally { lua.destroy(); }
