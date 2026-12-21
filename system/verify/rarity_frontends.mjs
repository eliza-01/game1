// Exact desktop Control Center scripts in a disposable, offline Chromium DOM.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join, resolve, sep} from 'node:path';
import {pathToFileURL} from 'node:url';
const root=new URL('../../', import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 registration:'system/studio-plugin/modules/StudioMonsterEvolutionRegistration.luau',
 studio:'system/studio-plugin/modules/StudioMonsterTintLab.luau',
 spawn:'system/studio-plugin/modules/StudioMonsterSpawnAuthoring.luau',
 loadout:'src/client/dev/TestLoadoutController.luau',
};
const tiers=['uncommon','rare','mystic','immortal','hero'], monsters=['origin',...tiers], weapons=['common',...tiers];
const vm=await LuauState.createAsync();
try {
 for(const [name,path] of Object.entries(paths)) vm.loadstring(read(path),name,true);
 const lua=[
   'local Registration=(function()',read(paths.registration),'end)()',
   'local tiers={'+monsters.map(v=>JSON.stringify(v)).join(',')+'}',
   String.raw`local target={IsA=function(_,kind) return kind=="Model" end,
     GetAttribute=function(_,key) return ({Game1MonsterRig=true,MonsterSlug="guardian",Game1ModelAssetId=4})[key] end}
   local base={baseMonsterId="guardian",status="PUBLISHED",modelAssetId=4,sources={body={}}}
   local item={baseMonsterId="guardian",tier="uncommon",revision=7,enabled=true,status="DRAFT",canEnable=true,
     appearance={processorVersion="tint-lab-v4-exact",atlases={body={parameters={hue=10}}}}}
   local registry=Registration.new({agentBaseUrl="local-fixture",RunService={IsRunning=function() return false end},
     Selection={Get=function() return {target} end},
     HttpService={UrlEncode=function(_,slug)return slug end,RequestAsync=function(_,request)
       assert(request.Method=="GET" and request.Url=="local-fixture/api/monster-evolution?base=guardian")
       return {Success=true,Body=""}
     end,JSONDecode=function()return {profiles=tiers,bases={base},items={item}} end}})
   local inspected=registry.inspect()
   assert(inspected.profiles==tiers and inspected.items.uncommon==item)
   local snapshot,recipe=registry.load(inspected.profiles[2],inspected)
   assert(snapshot.tier=="uncommon" and snapshot.revision==7 and recipe.hue==10)
   local blank=registry.load(inspected.profiles[6],inspected)
   assert(blank.tier=="hero" and blank.revision==0)
   return true`
 ].join('\n');
 assert.deepEqual(await vm.loadstring(lua,'studio-rarity-profile-contract',true)(),[true]);
 const field=read(paths.spawn).match(/local function rarityField\(\)[\s\S]*?(?=    local function cancelDraft)/)?.[0];
 assert.ok(field,'Studio Spawn Picker entry');
 const picker=[
  'local tiers={'+monsters.map(v=>JSON.stringify(v)).join(',')+'}',
  String.raw`local draft,selected={rarity="origin"},{level=35}
  local offsets={}
  for i,tier in ipairs(tiers) do offsets[tier]=(i-1)*8 end
  local catalog={monsterRarityLimits={tiers=tiers},monsterRarityOffsets=offsets}
  local content,order,running={},0,false
  local Instance={new=function()return {}end}
  local UDim2={new=function(...)return {...}end}
  local runService={IsRunning=function()return running end}
  local items={}
  local function line(parent,class,text)
    local result={Parent=parent,Text=text,Activated={Connect=function(self,f)self.fire=f end}}
    table.insert(items,result);return result
  end
  local function label(text)return line(content,"TextLabel",text)end`,
  field,
  String.raw`rarityField()
  assert(#items==7 and items[2].Text=="● Origin" and items[3].Text=="○ Uncommon" and items[7].Text=="○ Hero")
  items[3].Activated.fire()
  assert(draft.rarity=="uncommon" and items[1].Text:find("Effective Lv.43",1,true))
  running=true;items[7].Activated.fire();assert(draft.rarity=="uncommon")
  running=false;items[7].Activated.fire();assert(draft.rarity=="hero")
  assert(items[1].Text:find("Effective Lv.75",1,true))
  return true`,
 ].join('\n');
 assert.deepEqual(await vm.loadstring(picker,'studio-rarity-spawn-picker',true)(),[true]);
} finally {vm.destroy();}
const candidates=[process.env.GAME1_CHROMIUM,
 process.env.ProgramFiles&&join(process.env.ProgramFiles,'Google','Chrome','Application','chrome.exe'),
 process.env['ProgramFiles(x86)']&&join(process.env['ProgramFiles(x86)'],'Microsoft','Edge','Application','msedge.exe'),
 '/usr/bin/chromium','/usr/bin/google-chrome'];
const browser=candidates.find(p=>p&&existsSync(p));
if(!browser){console.log('PASS: Luau Studio authoring contract; browser NOT RUN (set GAME1_CHROMIUM).');process.exit(0);}
const ids=['balance-tabs','balance-content','balance-save','balance-status','balance-reload','balance-movement-disclosure',
 'database-view','balance-panel','database-history-panel','balance-logs-panel','nav-balance','nav-asset-audit','nav-balance-logs',
 'balance-logs-refresh','monster-tint-status','monster-tint-profiles','monster-tint-sources','monster-tint-count','monster-tint-panel',
 'monster-tint-refresh','monster-tint-jump'];
const dom=ids.map(id=>'<div id="'+id+'"></div>').join('')+
 '<input id="balance-search"><select id="monster-tint-target"></select><output id="result">PENDING</output>';
const test=(weapons,monsters)=>{
 const $=window.$=id=>document.getElementById(id);
 const pass=(condition,what)=>{if(!condition)throw Error(what);};
 const result=$('result');
 window.onerror=message=>{result.textContent='FAIL: '+message;};
 window.onunhandledrejection=event=>{result.textContent='FAIL: '+event.reason;};
 const randomOrder=[5,3,1,4,0,2];
 const entries=randomOrder.map((i,n)=>({id:'weapon_0'+(n+1),type:'sword',level:1,damage:14,rarity:weapons[i]}));
 const species={id:'monster_005',nameEn:'Toad',level:5,type:'melee'};
 const offsets=Object.fromEntries(monsters.map((tier,i)=>[tier,i*8]));
 const limits={tiers:monsters,maxOffset:49,baseLevelCap:35,maxEffectiveLevel:84};
 const fixture={weaponRarities:weapons,monsterRarityLimits:limits,revision:'fixture',
  balance:{weapons:entries,levels:[{attackBonus:0}],rules:{baseDamage:4,maxUpgrade:5,upgradePercent:20}}};
 const zones={monsterRarityLimits:limits,monsterRarityOffsets:offsets,species:[{key:'toad',levels:[species]}],
  records:randomOrder.map((i,n)=>({spawnId:'spawn-'+n,balanceId:species.id,placeId:3,rarity:monsters[i],position:{x:1,y:2,z:3},enabled:true}))};
 const appearance={baseMonsterId:'guardian',modelAssetId:7,status:'PUBLISHED',sources:{}};
 let post;
 window.game1RenderCharacterStartup=()=>{};
 window.request=async(url,opt)=>{
   if(url==='/api/balance'){if(opt)post=JSON.parse(opt.body);return fixture;}
   if(url==='/api/monster-spawns/catalog')return zones;
   if(url==='/api/monster-spawns/database-update'){post=JSON.parse(opt.body);return {records:[]};}
   if(url.startsWith('/api/monster-evolution'))return {profiles:monsters,bases:[appearance],items:[]};
   throw Error(url);
 };
 function tab(text){[...$('balance-tabs').children].find(b=>b.textContent===text).click();}
 function eq(a,b){return JSON.stringify(a)===JSON.stringify(b);}
 function tick(){return new Promise(resolve=>setTimeout(resolve,30));}
 function label(id){return id[0].toUpperCase()+id.slice(1);}
 function values(q,property){return [...document.querySelectorAll(q)].map(o=>o[property]);}
 function sorted(selector,ordered){document.querySelector('th[data-column="rarity"] .db-col-sort').click();pass(eq(values(selector,'value'),ordered),'rarity sorting used labels instead of rank');}
 return (async()=>{
  game1BalanceOpen();await tick();
  tab('Weapons');await tick();
  const weapon='select[aria-label="Weapon rarity"]';
  pass(eq(values(weapon+' option','value').slice(0,6),weapons),'weapon order');
  pass(eq(values(weapon+' option','textContent').slice(0,6),weapons.map(label)),'weapon labels');
  sorted(weapon,weapons);
  $('balance-search').value='mystic';$('balance-search').dispatchEvent(new Event('input'));
  pass(document.querySelectorAll('tbody tr:not([hidden])').length===1,'rarity search');
  const first=document.querySelector(weapon);first.value='hero';first.dispatchEvent(new Event('change'));
  $('balance-save').click();await tick();
  pass(post?.balance?.weapons?.some(row=>row.id==='weapon_05'&&row.rarity==='hero'),'canonical weapon save');
  tab('Spawn Zones');await tick();
  const monster='select[aria-label="Monster rarity · effective level"]';
  pass(eq(values(monster+' option','value').slice(0,6),monsters),'spawn order');
  pass(values(monster+' option','textContent').slice(0,6).every((v,i)=>v===label(monsters[i])+' · Lv.'+(5+i*8)),'spawn levels/labels');
  sorted(monster,monsters);
  const spawn=document.querySelector(monster);
  spawn.value='uncommon';spawn.dispatchEvent(new Event('change'));
  $('balance-save').click();await tick();
  pass(post?.updates?.[0]?.changes?.rarity==='uncommon','canonical spawn save');
  game1MonsterTint.setModels([{slug:'guardian',name_en:'Guardian',status:'PUBLISHED'}]);await tick();
  pass(eq(values('.mtp-card h4','textContent'),monsters.map(label)),'Tint Lab profiles/order');
  pass(document.querySelectorAll('.mtp-uncommon').length===1&&!document.querySelector('.mtp-hard'),'Tint Lab styles');
  pass($('monster-tint-count').textContent.includes('0/6'),'Tint Lab baseline count');
  result.textContent='PASS: exact browser rarity labels, ordered choices/sorting, search, saves, spawn offsets and Tint Lab.';
 })().catch(error=>{result.textContent='FAIL: '+error.message;});
};
const scripts=['database-table.js','game-balance.js','monster-tint-profiles.js']
 .map(file=>'<script>'+read('system/control-center/static/'+file).replaceAll('</script','<\\/script')+'</script>').join('');
const bootstrap='window.$=id=>document.getElementById(id)';
const runner='('+test.toString()+')('+JSON.stringify(weapons)+','+JSON.stringify(monsters)+')';
const directory=mkdtempSync(join(tmpdir(),'eyesland-rarity-ui-'));
try {
 const file=join(directory,'rarity.html');
 writeFileSync(file,'<!doctype html><meta charset="utf-8">'+dom+'<script>'+bootstrap+'</script>'+scripts+'<script>'+runner+'</script>');
 const response=spawnSync(browser,['--headless','--disable-gpu','--disable-background-networking','--no-first-run',
  '--disable-extensions','--no-default-browser-check','--no-sandbox','--virtual-time-budget=5000',
  '--user-data-dir='+join(directory,'profile'),'--dump-dom',pathToFileURL(file).href],
  {encoding:'utf8',windowsHide:true,timeout:20000,maxBuffer:4*1024*1024});
 if(response.error)throw response.error;
 const result=response.stdout.match(/<output id="result">(.*?)<\/output>/s)?.[1];
 assert.equal(response.status,0,response.stderr);
 assert.ok(result?.startsWith('PASS:'),result??response.stderr);
 console.log('PASS: exact Luau Studio rarity profile and spawn picker resolve canonical payloads.');
 console.log(result);
} finally {
 const actual=resolve(directory), expected=resolve(tmpdir())+sep+'eyesland-rarity-ui-';
 if(actual.startsWith(expected))rmSync(actual,{recursive:true,force:true,maxRetries:3,retryDelay:100});
}
