import {readFileSync as file} from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../',import.meta.url);
const read = p => file(new URL(p,root),'utf8');
const live = process.env.GAME1_TEST_LIVE_SHOP_DATA === '1';
const fixture = live ? JSON.parse(JSON.parse(read('assets/manifests/quest-dialogs.model.json')).properties.Value) : {
 roles: {jimm:{dialog:'test'}}, dialogs: {test:{actions:[{type:'open_shop',shopId:'village_blacksmith'}]}},
 shops: {village_blacksmith:{title:'Test shop',pages:[
   {id:'tools',recipes:[{product:{slug:'newbie_axe',count:1},ingredients:['iron_ore','planks','steel'].map(slug=>({slug,count:1}))}]},
   {id:'weapons',recipes:[{product:{slug:'steel',count:1},ingredients:[{slug:'iron_ore',count:1}]}]},
 ]}},
};
const opensShop = role => {
  const roleRow = fixture.roles[role];
  const dialog = fixture.dialogs[roleRow?.dialog];
  return (dialog?.actions ?? roleRow?.actions ?? []).some(action => action.type === 'open_shop' && action.shopId === 'village_blacksmith');
};
const purchaseRole = Object.keys(fixture.roles).find(opensShop);
if (!purchaseRole) throw new Error('No current binding for village_blacksmith; test the authored roles first');
const items = live ? JSON.parse(read('assets/manifests/items.json')).items : [
 {id:2,slug:'planks',kind:'material',maxStack:20},{id:3,slug:'iron_ore',kind:'material',maxStack:20},
 {id:4,slug:'steel',kind:'material',maxStack:20},{id:39,slug:'newbie_axe',kind:'tool',maxStack:1,modelSlug:'newbie_axe',balanceId:'weapon_035'},
];
function lua(v){return v === null ? 'nil' : typeof v === 'string' ? JSON.stringify(v) : typeof v !== 'object' ? String(v) : Array.isArray(v) ? '{'+v.map(lua).join(',')+'}' : '{'+Object.entries(v).map(([k,x])=>'['+lua(k)+']='+lua(x)).join(',')+'}'}
const vm = await LuauState.createAsync();
const shop = p => read('src/server/npc/'+p+'.luau');
try {
  for (const p of ['src/client/npc/ShopWindow.luau','src/client/npc/ShopDetail.luau','src/server/inventory/StudioEconomyHttp.luau']) vm.loadstring(read(p),p,true);
  const code = [
'local clock, guid, converted, durableCalls, opens, receipts = 0, 0, 0, 0, 0, 0',
'local os = {clock=function() clock += 1; return clock end}',
`local source = ${lua(fixture)}; local items = ${lua(items)}`,
'local function node(n) return {Name=n,WaitForChild=function(_,key) return node(key) end} end',
'local function bySlug(slug) for _,v in ipairs(items) do if v.slug == slug then return v end end end',
'local function byId(id) for _,v in ipairs(items) do if v.id == id then return v end end end',
'local ItemCatalog={GetBySlug=bySlug,Get=byId}',
'local Players={PlayerRemoving={Connect=function() end}}',
'local Rs=node("RS")',
'local http={GenerateGUID=function() guid += 1; return tostring(guid) end}',
'local game={GetService=function(_,k) return ({Players=Players,ReplicatedStorage=Rs,HttpService=http})[k] end}',
'local Instance={new=function() return {} end}',
`local roleId=${lua(purchaseRole)}`,
'local npc={GetAttribute=function(_,n) return if n=="NpcRoleId" then roleId else "Jimm" end}',
'local actor={}; local player={Character=actor,GetAttribute=function()return nil end}; local near=true; local window',
'local interaction={OpenWindow=function(_,_,_,data) opens += 1; window=data end,IsAllowed=function() return near end}',
'local pending={}; local lastOp; local wanted={}',
'local mode={Enabled=false,Isolated=false,Owner=function(c) assert(c==actor); return {characterId="preview",accountId=23} end}',
'local modules={ItemCatalog=ItemCatalog,NpcCatalog=source,NpcInteractionService=interaction,NpcCapabilityRegistry={Register=function() end}, StudioEconomyMode=mode}',
'modules.RewardReceipts={Deltas=function(take,give) assert(take[2]==1 and give[39]==1);return {{itemId=39,amount=1}} end, Items=function(p,rows,c,origin) assert(origin=="purchase" and p==player and c==actor and #rows==1 and rows[1].itemId==39 and rows[1].amount==1);receipts+=1 end}',
'local function require(n) return assert(modules[n.Name],n.Name) end',
'local script={Parent=node("npc")}; script.Parent.Parent=node("server")',
'modules.OwnershipKind=(function()',read('src/shared/items/OwnershipKind.luau'),'end)()',
'local stack=(function()', read('src/server/inventory/ItemStackInventory.luau'), 'end)().Create(ItemCatalog,3,nil,modules.OwnershipKind)',
'modules.ItemInventoryService={Convert=function(p,take,give,origin) assert(origin=="purchase"); converted+=1; local ok,_,why=stack.Apply({[p]={take=take,give=give}});return ok,why end}',
'modules.StudioEconomyHttp={NpcPurchase=function(owner,id,take,give) durableCalls+=1; assert(owner.accountId==23 and give[39]==1 and take[2]==1 and take[3]==1 and take[4]==1); if durableCalls==1 then lastOp=id; return nil,"economy_unavailable" end; assert(id==lastOp); return {ok=true} end}',
'modules.WeaponEquipService={ResolveItem=function(item) assert(item.modelSlug=="newbie_axe" and item.balanceId=="weapon_035");return {status="PUBLISHED",modelAssetId="42",balanceId="weapon_035"} end}',
'modules.PurchaseQuestTutorial={Open=function()return nil end}',
'modules.ShopOfferBook=(function()',shop('ShopOfferBook'),'end)()',
'local handler; Instance.new=function(kind) assert(kind=="RemoteFunction");handler={};return handler end',
'local function start() return (function()', shop('ShopService'), 'end)() end',
`local s=start();s.Start(); if not ${opensShop('jimm')} then roleId="jimm"; s.Open(player,"village_blacksmith",npc); assert(opens==0); roleId=${lua(purchaseRole)} end`,
' s.Open(player,"village_blacksmith",npc); assert(opens==1)',
'assert(window.pages[1].recipes[1].unavailable=="unsupported_offer")',
'local ore = window.pages[2].recipes[1]; assert(ore.product.slug=="steel" and ore.ingredients[1].slug=="iron_ore" and ore.unavailable==nil)',
'local key,token=ore.offerKey,window.session',
'assert(handler.OnServerInvoke(player,token,key,1).error=="insufficient_items")',
'assert(stack.Apply({[player]={take={},give={[3]=1}}}))',
'near=false; assert(handler.OnServerInvoke(player,token,key,2).error=="shop_expired" and converted==1); near=true',
'local done=handler.OnServerInvoke(player,token,key,2); assert(done.ok and done.nextSeq==3)',
'assert(handler.OnServerInvoke(player,token,key,2)==done and converted==2 and receipts==0)',
'assert(stack.Snapshot(player)[1].itemId==4 and stack.Snapshot(player)[1].quantity==1)',
'mode.Enabled=true; local owned=start();owned.Start();owned.Open(player,"village_blacksmith",npc)',
'local axe=window.pages[1].recipes[1]; assert(axe.unavailable==nil and axe.product.slug=="newbie_axe")',
'assert(handler.OnServerInvoke(player,window.session,axe.offerKey,1).error=="economy_unavailable" and receipts==0)',
'assert(handler.OnServerInvoke(player,window.session,window.pages[2].recipes[1].offerKey,1).error=="retry_same_offer")',
'assert(handler.OnServerInvoke(player,window.session,axe.offerKey,1).ok and durableCalls==2 and receipts==1)',
'assert(handler.OnServerInvoke(player,window.session,axe.offerKey,1).ok and durableCalls==2 and receipts==1)',
'mode.Isolated=true; local isolated=start();isolated.Start();isolated.Open(player,"village_blacksmith",npc)',
'assert(window.pages[2].recipes[1].unavailable=="ownership_read_only")',
'local axe=bySlug("newbie_axe");axe.retired=true;local retired=start();retired.Start();retired.Open(player,"village_blacksmith",npc)',
'assert(window.pages[1].recipes[1].unavailable=="unpublished_offer")',
 ].join('\n');
  await vm.loadstring(code,'npc-buy',true)();
  console.log('PASS: actual steel and axe recipes, shortfall/no debit, range check, replay, session stack, same durable operation ID, exactly one announced purchase receipt on durable success, read-only isolated mode');
} finally { vm.destroy() }
