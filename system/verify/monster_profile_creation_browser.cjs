const {chromium}=require(process.env.USERPROFILE+'/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const assert=require('node:assert/strict');
(async()=>{
 const browser=await chromium.launch({executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true});
 try {
  const page=await browser.newPage({viewport:{width:1280,height:850}});
  let live,post;const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/api/balance',async route=>{
   if(route.request().method()==='POST'){post=route.request().postDataJSON();return route.fulfill({json:{...live,balance:post.balance,revision:'test-only'}})}
   const res=await route.fetch();live=await res.json();return route.fulfill({json:live})
  });
  await page.goto('http://127.0.0.1:43820/',{waitUntil:'domcontentloaded'});
  await page.locator('#nav-database').click();
  await page.waitForFunction(()=>document.querySelector('#balance-status').textContent==='Ready');
  await page.locator('#balance-tabs button').filter({hasText:/^Monsters$/}).click();
  const firstRow=page.locator('tr[data-identity="monster_0001"]'),secondRow=page.locator('tr[data-identity="monster_0002"]');
  await firstRow.getByText('monster_0001',{exact:true}).click();
  assert.ok(await firstRow.evaluate(r=>r.classList.contains('monster-row-selected')));
  await secondRow.locator('input').first().click();
  assert.ok(await firstRow.evaluate(r=>r.classList.contains('monster-row-selected')));
  await secondRow.getByText('monster_0002',{exact:true}).click();
  assert.equal(await page.locator('.monster-row-selected').count(),1);
  assert.ok(await secondRow.evaluate(r=>r.classList.contains('monster-row-selected')));
  await secondRow.getByText('monster_0002',{exact:true}).click();
  assert.equal(await page.locator('.monster-row-selected').count(),0);
  const toolbar=page.locator('.db-monster-stub');const modal=page.locator('.monster-profile-dialog');
  await toolbar.getByRole('button',{name:'Create',exact:true}).click();
  await modal.getByLabel('Profile level').selectOption('7');
  const source=live.balance.monsters.filter(r=>r.level===7).sort((a,b)=>b.damage-a.damage||a.id.localeCompare(b.id))[0];
  assert.equal(await modal.locator('[data-profile-field=damage]').inputValue(),String(source.damage));
  assert.equal(await modal.locator('[data-profile-field=hp]').inputValue(),String(source.hp));
  await modal.getByLabel('Name EN').fill('Browser fixture');
  await modal.getByLabel('Name RU').fill('Fixture');
  await modal.locator('[data-profile-field=damage]').fill('123');
  await modal.getByLabel('Profile rarity').selectOption('hero');
  await modal.getByRole('button',{name:'Add to draft'}).click();
  const first='monster_'+String(live.balance.monsters.length+1).padStart(4,'0');
  await page.locator('tr[data-identity="'+first+'"]').waitFor();assert.equal(post,undefined);
  await toolbar.getByRole('button',{name:'Duplicate',exact:true}).click();
  await modal.getByLabel('Duplicate source ID').selectOption(first);
  assert.equal(await modal.locator('[data-profile-field=damage]').inputValue(),'123');
  assert.equal(await modal.getByLabel('Name EN').inputValue(),'Browser fixture');
  assert.equal(await modal.getByLabel('Profile rarity').inputValue(),'hero');
  await page.setViewportSize({width:390,height:844});
  const rect=await modal.boundingBox();assert.ok(rect.width<=390);
  await modal.getByRole('button',{name:'Add to draft'}).click();
  await page.locator('#balance-save').click();
  await page.waitForFunction(()=>document.querySelector('#balance-status').textContent.includes('Saved'));
  assert.equal(post.balance.monsters.length,live.balance.monsters.length+2);
  assert.deepEqual(post.balance.monsters.slice(0,-2),live.balance.monsters);
  const a=post.balance.monsters.at(-2),b=post.balance.monsters.at(-1);
  assert.deepEqual({...a,id:b.id},b);
  assert.equal(a.level,7);assert.equal(a.damage,123);assert.equal(a.rarity,'hero');
  for(const key of ['monsterLoot','monsterDebuffs','monsterModels'])assert.deepEqual(post.balance[key][a.id],post.balance[key][b.id]);
  assert.deepEqual(errors,[]);
  console.log('PASS Create max ATK, Duplicate by ID including draft, all fields, mobile modal, exact append payload; no live writes');
 }finally{await browser.close()}
})().catch(err=>{console.error(err);process.exit(1)});
