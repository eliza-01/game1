import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
const root = process.env.GAME1_ROOT || process.cwd();
const override = process.env.GAME1_STAGED;
const luau = process.env.LUAU_WEB_MODULE;
// Node's JSPI backend cannot contain caught Luau errors; verify actual retry in Asyncify.
delete WebAssembly.Suspending;
const {LuauState} = await import(luau && !luau.startsWith('file:') ? pathToFileURL(luau).href : luau || 'luau-web');
const paths = {
  OwnershipKind:'src/shared/items/OwnershipKind.luau',
  Profiles:'src/server/character/CharacterCreationProfileStore.luau',
  Roster:'src/server/character/CharacterProfileRoster.luau',
  Progression:'src/server/character/CharacterProgressionService.luau',
  Plan:'src/server/npc/PurchaseQuestPlan.luau',
  Quest:'src/server/npc/PurchaseQuestProgress.luau',
  Text:'src/client/npc/PurchaseQuestText.luau',
};
function read(path) {return readFileSync(override && existsSync(join(override,path))?join(override,path):join(root,path),'utf8');}
function lua(v) {
  return v===null?'nil':typeof v==='string'?JSON.stringify(v):typeof v!=='object'?String(v):
    Array.isArray(v)?'{'+v.map(lua).join(',')+'}':'{'+Object.entries(v).map(([k,x])=>'['+lua(k)+']='+lua(x)).join(',')+'}';
}
const content=JSON.parse(JSON.parse(read('assets/manifests/quest-dialogs.model.json')).properties.Value);
// Freeze the historical material-only offers for roster and old per-tool receipts.
for(const page of content.shops.village_blacksmith.pages) {
 page.recipes=page.recipes.filter(recipe=>recipe.product.slug!=='newbie_pickaxe');
 for(const recipe of page.recipes) if(recipe.product.slug==='newbie_axe')
  recipe.ingredients=recipe.ingredients.filter(item=>item.slug!=='gold');
}
const items=JSON.parse(read('assets/manifests/items.json')).items;
const vm=await LuauState.createAsync();
try {
  const built=Object.entries(paths).map(([name,path])=>{
    const code=read(path);
    vm.loadstring(code,name,true);
    return 'modules.'+name+'=function()\n'+code+'\nend';
  });
  const globals=[
    'local catalog='+lua(content),
    'local itemRows='+lua(items),
  ];
  const first=[
    'local function node() return {WaitForChild=function(_,name) return nodeRef(name) end} end',
  ];
  const pre=[
    'local modules, cache={},{}',
    'local function nodeRef(name) return {Name=name,WaitForChild=function(_,n) return nodeRef(n) end} end',
    'local script={Parent={Parent=nodeRef("Server"),WaitForChild=function(_,n) return nodeRef(n) end}}',
    'local Players={}; local playersByCharacter={}',
    'function Players:GetPlayerFromCharacter(c) return playersByCharacter[c] end',
    'local function signal() local f; return {Connect=function(_,fn) f=fn end,Fire=function(_,...) if f then f(...) end end} end',
    'Players.PlayerRemoving=signal()',
    'local damage=signal(); local rosterEnabled=true; local data,faults = {},{}; local guid,writes = 0,0; local during',
    'local function copy(t) if type(t)~="table" then return t end; local o={};for k,v in pairs(t) do o[k]=copy(v) end;return o end',
    'local db={GetAsync=function(_,key) return copy(data[key]) end}',
    'db.UpdateAsync=function(_,key,fn) writes+=1; local mode=table.remove(faults,1); if mode=="before" then error(mode) end; local candidate=fn(copy(data[key])); if during then local cb=during; during=nil; cb() end; if candidate then data[key]=copy(candidate) end; if mode=="after" then error(mode) end; return copy(candidate) end',
    'local RS=nodeRef("ReplicatedStorage")',
    'local Http={GenerateGUID=function() guid+=1; return "test-"..guid end}',
    'local Studio={IsStudio=function() return false end}',
    'local game={GetService=function(_,n) return ({Players=Players,ReplicatedStorage=RS,DataStoreService={GetDataStore=function()return db end},RunService=Studio,HttpService=Http})[n] end}',
    'local function warn(_) end',
    'local function object() local a={};return {attrs=a,GetAttribute=function(_,n)return a[n] end,SetAttribute=function(_,n,v)a[n]=v end} end',
    'local function actor(p) local c=object();playersByCharacter[c]=p;p.Character=c;return c end',
    'local function player(id) local p=object();p.UserId=id;p.Parent=Players;actor(p);return p end',
    'local cap=9007199254740991',
    'local balance={NormalizeGold=function(v)return math.clamp(math.floor(v or 0),0,cap)end,NormalizeXP=function(v)return v or 0 end,LevelForXP=function()return 1 end}',
    'local items={};for _,row in ipairs(itemRows) do items[row.slug]=row end; items.newbie_pickaxe=nil',
    'local recipientGold={};local materials, grants, reject, issued = {},0,false,{}; local opened',
    'local function equip(modelSlug) for _,it in pairs(items) do if it.modelSlug==modelSlug then return {status="PUBLISHED",modelAssetId=123,balanceId=it.balanceId} end end end',
    'cache={CharacterProfileRoster=false,GameplayTestLoadout={Get=function()return nil end},GameOptions={CharacterCreationSettings=function()return {enabled=rosterEnabled} end},ActorDamageSignals={Event=damage},Balance=balance,StudioEconomyMode={Enabled=false},NpcCatalog=catalog,ItemCatalog={GetBySlug=function(s)return items[s]end},',
    'CharacterProgressionView={Publish=function(c,xp,gold)c:SetAttribute("Gold",gold);c:SetAttribute("XP",xp)end},RewardReceipts={Gold=function(c,n) assert(n==2); table.insert(recipientGold,c) end},',
    'NpcInteractionService={AfterWindowOpened=function(fn)opened=fn end},WeaponEquipService={GetAvailable=equip,ResolveItem=function(item)return equip(item.modelSlug) end},ItemInventoryService={Grant=function(p,give) if reject then return false,"inventory_full" end; grants+=1;materials[p]=(materials[p] or 0)+1;issued[p]=issued[p] or {}; for id,n in pairs(give) do issued[p][id]=(issued[p][id] or 0)+n end; return true end}}',
    'local alias={CharacterProfileRoster="Roster", CharacterCreationProfileStore="Profiles",CharacterProgressionService="Progression",PurchaseQuestPlan="Plan"}',
    'local function require(ref)local n=ref.Name; if not cache[n] then cache[n]=assert(modules[alias[n] or n],n)() end;return cache[n] end',
  ];
  const test=[
    'local Profiles=require({Name="CharacterCreationProfileStore"}); local P=require({Name="CharacterProgressionService"}); local Q=modules.Quest(); P.Start(); Q.Start()',
    'local ron,jimm;for id,role in pairs(catalog.assignments)do if role=="ron" then ron=id elseif role=="jimm" then jimm=id end end',
    'assert(ron and jimm and catalog.quests.greetings.purchase.rewardGold==2)',
    'local npc=object();npc:SetAttribute("NpcDefinitionId",jimm)',
    'local function exact(p,count) for _,slug in ipairs({"planks","steel","iron_ore"}) do assert(issued[p][items[slug].id]==count,slug) end end',
    'local function accept(p) return Q.Accept(p,p.Character,ron,"greetings") end',
    'local function visit(p) opened(p,p.Character,npc,"blacksmith",{shopId="village_blacksmith"}) end',
    'local function balanceOf(p) return p:GetAttribute("CharacterGold") end',
    'local function seed(p,id,gold)local key="player_"..p.UserId;data[key]={schemaVersion=2,revision="seed",selectedId=id,characters={{id=id,archetype="human_male",appearance={},gold=gold,xp=0}}};return key end',
    'local function setup(p) assert(Profiles.Load(p)); P.Attach(p,p.Character) end',
    'local function amount(key) return data[key].characters[1].gold end',
    'local function receipt(key) return data[key].characters[1].questGoldReceipts and data[key].characters[1].questGoldReceipts.greetings end',
    'local guest=player(10);rosterEnabled=false;P.Attach(guest,guest.Character); reject=true;assert(select(2,accept(guest))=="inventory_full" and balanceOf(guest)==0 and #recipientGold==0)',
    'reject=false;assert(accept(guest)=="accepted" and balanceOf(guest)==2 and #recipientGold==1 and materials[guest]==1 and writes==0); exact(guest,2)',
    'assert(accept(guest)=="accepted" and balanceOf(guest)==2 and #recipientGold==1 and materials[guest]==1)',
    'actor(guest);P.Attach(guest,guest.Character);visit(guest);assert(accept(guest)=="complete" and balanceOf(guest)==2 and #recipientGold==1)',
    'rosterEnabled=true;local a=player(11);local ka=seed(a,"a",7);setup(a);faults={"after"}',
    'local target=object();target:SetAttribute("Game1MonsterRuntime",true);target:SetAttribute("RewardGold",3);target:SetAttribute("RewardXP",12)',
    'during=function()damage:Fire(a.Character,target,5,5,true) end',
    'assert(accept(a)=="accepted" and amount(ka)==9 and receipt(ka)==2 and #recipientGold==2 and balanceOf(a)==12 and Profiles.Get(a).xp==12)',
    'assert(Profiles.Save(a) and amount(ka)==12 and receipt(ka)==2)',
    'setup(a); assert(accept(a)=="accepted" and #recipientGold==2 and amount(ka)==12 and materials[a]==1)',
    'local b=player(12);local kb=seed(b,"b",19);setup(b);faults={"before","before"}',
    'assert(select(2,accept(b))=="quest_gold_unavailable" and materials[b]==1 and amount(kb)==19 and not receipt(kb) and #recipientGold==2)',
    'visit(b);setup(b);assert(accept(b)=="complete" and amount(kb)==21 and receipt(kb)==2 and #recipientGold==3 and materials[b]==1)',
    'local c=player(13);local kc=seed(c,"c",cap-1);setup(c);assert(select(2,accept(c))=="quest_gold_capacity" and amount(kc)==cap-1 and not receipt(kc))',
    'local function assertOtherRosterCannotUseOldPackage()',
    '  local stored=data[ka]; local id="other"; table.insert(stored.characters,{id=id,archetype="human_male",appearance={},gold=5});stored.selectedId=id;stored.revision="next";actor(a);setup(a);',
    '  assert(accept(a)=="accepted" and balanceOf(a)==5 and #recipientGold==3 and materials[a]==1);',
    'end; assertOtherRosterCannotUseOldPackage()',
    'local quest=catalog.quests.greetings.purchase; local budget=quest.materialBudget;quest.materialBudget=nil',
    'local old=player(14);rosterEnabled=false;P.Attach(old,old.Character);assert(accept(old)=="accepted");exact(old,1);visit(old);quest.materialBudget=budget',
    'assert(accept(old)=="accepted" and materials[old]==2 and balanceOf(old)==2); exact(old,2)',
    'assert(accept(old)=="accepted" and materials[old]==2); exact(old,2)',
    'local open=catalog.shops[quest.shopId].pages[1].recipes',
    'items.newbie_pickaxe={id=41,slug="newbie_pickaxe",kind="tool",modelSlug="fixture_pickaxe",balanceId="fixture_balance"}',
    'open[#open+1]={id="fixture-pick", product={slug="newbie_pickaxe",count=1}, ingredients={{slug="planks",count=2}}}',
    'assert(accept(b)=="complete" and materials[b]==1 and amount(kb)==21 and #recipientGold==4); exact(b,2)',
    'assert(accept(old)=="accepted" and materials[old]==2 and balanceOf(old)==2); exact(old,2)',
    'local latest=player(15);P.Attach(latest,latest.Character);assert(accept(latest)=="accepted");exact(latest,2); assert(balanceOf(latest)==2)',
    'assert(modules.Text().Status("en-us","failed","quest_gold_unavailable")=="Materials granted. Try again to claim the Gold.")',
    'return true',
  ];
  await vm.loadstring([...globals,...pre,...built,...test].join('\n'),'Ron reward through actual quest and profile modules',true)();
  console.log('PASS: live catalog +2 once; session without roster; exact roster CAS; retry after committed timeout and failed write after Jimm; exact receipt; concurrent combat; legacy material top-up, future expensive pickaxe never exceeds fixed material budget, stale roster, capacity');
} finally {vm.destroy();}
