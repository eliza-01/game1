const {chromium}=require(process.env.USERPROFILE+'/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const assert=require('node:assert/strict');const fs=require('node:fs');
(async()=>{const browser=await chromium.launch({executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true,args:['--disable-gpu']});try{
 const page=await browser.newPage(); const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.setContent('<div id="skills"></div>');
 await page.addScriptTag({path:'system/control-center/static/database-table.js'});await page.addScriptTag({path:'system/control-center/static/skill-editor.js'});
 const balance=JSON.parse(fs.readFileSync('config/balance/gameplay.json','utf8'));
 await page.evaluate(balance=>{window.data={balance};window.changed=0;window.mark=()=>window.changed++;window.render=kind=>game1RenderSkills(document.querySelector('#skills'),window.data,window.mark,()=>{},kind);render('buff')},balance);
 const home=page.locator('#home-run-buff');assert.equal(await home.count(),1);assert.match(await home.innerText(),/Home Run/);assert.equal(await home.locator('input').inputValue(),'2');
 const filter=page.locator('#buff-grade-filter'),rows=page.locator('#skills tbody tr');assert.equal(await filter.locator('option').count(),11);assert.equal(await rows.count(),5);assert.equal(await rows.filter({hasText:'skill_haste_d'}).count(),1);
 await filter.selectOption('C');assert.equal(await rows.count(),5);const haste=rows.filter({hasText:'skill_haste_c'});await haste.locator('td').filter({has:page.locator('input[type=number]')}).first().locator('input').fill('27');
 await filter.selectOption('D');assert.equal(await rows.filter({hasText:'skill_haste_d'}).locator('input[type=number]').first().inputValue(),'20');await filter.selectOption('all');assert.equal(await rows.count(),50);
 await page.evaluate(()=>render('debuff'));assert.equal(await filter.count(),0);assert.equal(await rows.count(),6);assert.equal(await home.count(),0);
 await page.evaluate(()=>render('buff'));await filter.selectOption('C');assert.equal(await rows.filter({hasText:'skill_haste_c'}).locator('input[type=number]').first().inputValue(),'27');
 assert.equal(await page.evaluate(()=>window.changed),1);assert.deepEqual(errors,[]);console.log('PASS Skills: 10 grade filters, 50 independent profiles, Home Run passive, Haste edit isolation, shared draft and Debuffs');
 }finally{await browser.close()}})().catch(e=>{console.error(e);process.exit(1)});
