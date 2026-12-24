import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url),read=p=>readFileSync(new URL(p,root),'utf8');
const modules={Policy:'src/shared/weapon/UpgradePolicy.luau',Inventory:'src/server/inventory/ItemStackInventory.luau',Tx:'src/server/inventory/WeaponUpgradeTransaction.luau',Kind:'src/shared/items/OwnershipKind.luau',Profile:'src/server/inventory/ProfileInventoryState.luau'};
const config=JSON.parse(read('config/balance/gameplay.json'));
const items=JSON.parse(read('assets/manifests/items.json')).items;
const data=JSON.parse(read('config/mechanics/enchant-presets.json'));
const lua=v=>v==null?'nil':typeof v==='string'?JSON.stringify(v):typeof v!=='object'?String(v):Array.isArray(v)?'{'+v.map(lua).join(',')+'}':'{'+Object.entries(v).map(([k,x])=>'['+lua(k)+']='+lua(x)).join(',')+'}';
const vm=await LuauState.createAsync({print:console.log});try {
const source=[...Object.entries(modules).map(([key,path])=>`local ${key}=(function()\n${read(path)}\nend)()`),
`local rows=${lua(items)}\nlocal rules=${lua(config.rules)}\nlocal settings=${lua(data)}`,
String.raw`local byId,bySlug={},{}
for _,row in ipairs(rows) do byId[row.id]=row;bySlug[row.slug]=row end
local catalog={Get=function(id)return byId[id] end,GetBySlug=function(slug)return bySlug[slug] end}
local balance={Rules=rules,Weapon=function(id)if id=="weapon_001" then return {level=1,damage=15} elseif id=="weapon_009" then return {level=20,damage=75} end end,Grade={ForLevel=function(l)return if l<20 then "D" else "C" end},WeaponDamage=function(p,r)return math.floor(p.damage*(1+r*rules.upgradePercent/100)+.5)end}
local id=0;local inv=Inventory.Create(catalog,30,function()id+=1;return string.format("00000000-0000-4000-8000-%012x",id)end,Kind)
local d,c=assert(bySlug.upgrade_scroll_d),assert(bySlug.upgrade_scroll_c)
settings.upgrade.successByRank={100,100,90,85,80,75,70,65,60,55,50,50,50,50,50,50,50,50,50,50}
settings.upgrade.failureRank=2
for i,chance in ipairs(settings.upgrade.successByRank) do assert(Policy.Chance(settings,i-1)==chance) end
assert(Policy.FailureRank(settings,0)==0 and Policy.FailureRank(settings,1)==1 and Policy.FailureRank(settings,6)==2)
assert(Policy.ScrollSlug("S+")=="upgrade_scroll_s_plus" and not Policy.ScrollSlug("Newbie"));assert(Policy.GradeForScroll(d)=="D" and Policy.GradeForScroll(c)=="C" and Policy.GradeForScroll(byId[5])==nil)
assert(inv.InitializeOwner("a",{[5]=2,[13]=1,[d.id]=5}))
local first,second,other
for _,row in ipairs(inv.Snapshot("a"))do if row.itemId==5 then if first then second=row.instanceId else first=row.instanceId end elseif row.itemId==13 then other=row.instanceId end end
local rev=inv.Revision("a")
local function call(g,r,v,owner)return Tx.Attempt(inv,owner or "a",g,r,catalog,balance,Policy,settings,function()return v end)end
assert(not Tx.Attempt(inv,"a",first,rev,catalog,balance,Policy,settings,function()error("mismatch must not roll")end,c.id));assert(not call(other,rev,.1));assert(inv.Count("a",d.id)==5 and inv.Revision("a")==rev)
assert(not call(first,rev,.1,"b"));assert(inv.Revision("a")==rev)
local ok,why,result=call(first,rev,.9999);assert(ok and result.success and result.rank==1 and result.attack==16)
assert(inv.Count("a",d.id)==4 and inv.Revision("a")==rev+1)
assert(not call(first,rev,.1));assert(inv.Count("a",d.id)==4)
local ok2,_,result2=call(first,inv.Revision("a"),.9999);assert(ok2 and result2.rank==2 and result2.attack==17)
local record={};Profile.Capture(inv,"a",record,61,first)
local recovered=Inventory.Create(catalog,30,function()error("must restore existing id")end,Kind)
assert(Profile.Prepare(recovered,"x",record,nil,61));local restored,untouched
for _,r in ipairs(recovered.Snapshot("x")) do if r.instanceId==first then restored=r.upgradeRank elseif r.instanceId==second then untouched=r.upgradeRank end end
assert(restored==2 and untouched==nil)
local ok3,_,tier3=call(first,inv.Revision("a"),.8999);assert(ok3 and tier3.success and tier3.rank==3 and tier3.attack==18)
local ok4,_,tier4=call(first,inv.Revision("a"),.8499);assert(ok4 and tier4.success and tier4.rank==4)
local ok5,_,failed=call(first,inv.Revision("a"),.8);assert(ok5 and not failed.success and failed.rank==2 and failed.attack==17)
assert(inv.Count("a",d.id)==0 and inv.Count("a",5)==2)
assert(not call(first,inv.Revision("a"),0))
local fake=table.clone(settings);fake.upgrade={successByRank=settings.upgrade.successByRank,failureRank=2,bindings={["weapon_stub_001"]={["2"]=settings.presets[1].id}}}
assert(Policy.Preset(fake,"weapon_stub_001",2)==settings.presets[1].settings)
assert(not Policy.Preset(fake,"weapon_stub_002",2) and not Policy.Preset(fake,"weapon_stub_001",0))
assert(not recovered.Restore("bad",{{slot=1,itemId=d.id,quantity=1,upgradeRank=2}}))
-- Exercise the full supported rank range with the live configured maximum.
assert(rules.maxUpgrade==20 and Policy.MaxStoredRank==20)
assert(inv.InitializeOwner("max",{[5]=1,[d.id]=21}))
local maxGuid
for _,row in ipairs(inv.Snapshot("max"))do if row.itemId==5 then maxGuid=row.instanceId end end
assert(maxGuid)
for rank=1,20 do
 local success,_,result=call(maxGuid,inv.Revision("max"),0,"max")
 assert(success and result.success and result.rank==rank and result.attack==15+rank)
end
local capRev=inv.Revision("max")
local allowed,reason=call(maxGuid,capRev,0,"max")
assert(not allowed and reason=="upgrade_maximum" and inv.Count("max",d.id)==1 and inv.Revision("max")==capRev)
local cappedRecord={};Profile.Capture(inv,"max",cappedRecord,61,maxGuid)
assert(Profile.Prepare(recovered,"savedMax",cappedRecord,nil,61))
local found=false
for _,row in ipairs(recovered.Snapshot("savedMax"))do if row.instanceId==maxGuid then found=row.upgradeRank==20 end end
assert(found)
fake.upgrade.bindings.weapon_stub_001["20"]=settings.presets[1].id
assert(Policy.Preset(fake,"weapon_stub_001",20)==settings.presets[1].settings and not Policy.Preset(fake,"weapon_stub_001",21))
print("upgrade: exact grade, independent GUID, revision replay, safe +1/+2, rank-specific rolls, failure reset +2, scroll debit, profile restore, isolated FX assignments PASS")
`].join('\n');
await vm.loadstring(source,'weapon-upgrade',true)();
} finally {vm.destroy()}
