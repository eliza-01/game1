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
const tiers=['uncommon','rare','mystic','immortal','hero'], monsters=['common',...tiers], weapons=['common',...tiers];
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
 assert.ok(read(paths.spawn).includes('draft.rarity = nil'));
} finally {vm.destroy();}

// Real local Control Center UI with mutation interception, so user data stays unchanged.
const {chromium}=await import(pathToFileURL(process.env.USERPROFILE+'/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright/index.mjs').href).catch(async()=>await import('playwright'));
const browser=await chromium.launch({executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true});
try {
 const page=await browser.newPage({viewport:{width:1280,height:850}});
 let snap,posted;
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.route('**/api/balance',async route=>{
  if(route.request().method()==='POST'){
   posted=route.request().postDataJSON();return route.fulfill({json:{...snap,balance:posted.balance,revision:'test-only'}});
  }
  const response=await route.fetch();snap=await response.json();return route.fulfill({json:snap});
 });
 // Native live API read, only local rendering of authored values.
 await page.goto('http://127.0.0.1:43820/',{waitUntil:'domcontentloaded'});
 await page.locator('#nav-database').click();
 await page.waitForFunction(()=>document.querySelector('#balance-status').textContent==='Ready');
 await page.locator('#balance-tabs button').filter({hasText:/^Monsters$/}).click();
 const row=page.locator('tr[data-identity="monster_0001"]');
 const idCell=await row.evaluate(r=>{const i=[...r.closest('table').tHead.rows[0].cells].findIndex(h=>h.dataset.column==='id');return r.cells[i].textContent;});
 assert.equal(idCell,'monster_0001');
 for(const [tab,id] of [['Weapons','weapon_001'],['Armor',snap.balance.armor[0].id]]){
  await page.locator('#balance-tabs button').filter({hasText:new RegExp('^'+tab+'$')}).click();
  const actual=await page.locator('tr[data-identity="'+id+'"]').evaluate(r=>{const i=[...r.closest('table').tHead.rows[0].cells].findIndex(h=>h.dataset.column==='id');return r.cells[i].textContent;});
  assert.equal(actual,id);
 }
 await page.locator('#balance-tabs button').filter({hasText:/^Monsters$/}).click();
 const picker=row.locator('select[aria-label="Monster rarity"]');
 assert.deepEqual(await picker.locator('option').evaluateAll(nodes=>nodes.map(n=>n.value)),monsters);
 const palettes={};
 for(const light of [false,true]){
  await page.evaluate(light=>document.body.classList.toggle('light',light),light);
  palettes[light]=await picker.locator('option').evaluateAll(nodes=>Object.fromEntries(nodes.map(n=>[n.value,getComputedStyle(n).color])));
  assert.equal(new Set(Object.values(palettes[light])).size,6);
  for(const tier of monsters){
   await picker.selectOption(tier);
   assert.equal(await picker.evaluate(n=>getComputedStyle(n).color),palettes[light][tier]);
  }
 }
 const before=structuredClone(snap.balance);
 await picker.selectOption('hero');
 await page.locator('#balance-tabs button').filter({hasText:/^Spawn Zones$/}).click();
 await page.locator('#balance-content tbody tr').first().waitFor();
 const zone=page.locator('#balance-content tbody tr').filter({has:page.locator('select option[value="monster_0001"]:checked')});
 assert.equal(await zone.count(),1);
 assert.equal(await zone.locator('td').nth(1).innerText(),'Hero');
 assert.equal(await zone.locator('.db-rarity').evaluate(n=>getComputedStyle(n).color),palettes.true.hero);
 assert.equal(await zone.locator('select').count(),2); // profile and pursuit only
 await page.locator('#balance-save').click();
 await page.waitForFunction(()=>document.querySelector('#balance-status').textContent.includes('Saved'));
 before.monsters.find(r=>r.id==='monster_0001').rarity='hero';
 assert.deepEqual(posted.balance,before);
 const data=await page.evaluate(async()=>await (await fetch('/api/monster-evolution?base=toad_01')).json());
 assert.ok(data.bases[0].databaseProfiles.some(r=>r.id==='monster_0001'));
 assert.deepEqual(data.profiles,monsters);
 await page.evaluate(()=>window.game1MonsterTint.setModels([{slug:'toad_01',name_en:'Toad',status:'PUBLISHED'}],'toad_01'));
 await page.waitForFunction(()=>document.querySelectorAll('.mtp-card').length===6);
 assert.ok((await page.locator('.mtp-common').innerText()).includes('Database: Lv.1 Toad'));
 for(const light of [false,true]){
  await page.evaluate(light=>document.body.classList.toggle('light',light),light);
  for(const tier of monsters)assert.equal(await page.locator('.mtp-'+tier+' h4').evaluate(n=>getComputedStyle(n).color),palettes[light][tier]);
 }
 assert.deepEqual(errors,[]);
 console.log('PASS: live Database dropdown, draft spawn inheritance, exact save payload, Tint Lab usage; no live writes');
} finally {await browser.close()}
