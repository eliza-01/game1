const {chromium}=require(process.env.USERPROFILE+'/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
(async()=>{let b=await chromium.launch({executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true,args:['--disable-gpu']});let p=await b.newPage({viewport:{width:1250,height:850}});let skillPosts=[],balancePosts=[];
await p.route('**/api/balance',async route=>{
 if(route.request().method()==='GET')return route.continue();
 balancePosts.push(route.request().postDataJSON());return route.fulfill({status:409,contentType:'application/json',body:JSON.stringify({error:'revision conflict'})})
});
await p.route('**/api/skills',async route=>{
 if(route.request().method()==='GET')return route.continue();
 skillPosts.push(route.request().postDataJSON());return route.fulfill({status:409,contentType:'application/json',body:JSON.stringify({error:'fixture skill conflict'})})
});
await p.goto('http://127.0.0.1:43820/',{waitUntil:'domcontentloaded'});await p.locator('#nav-skills').click();await p.locator('#skills-select option').first().waitFor({state:'attached'});
let title=p.locator('#skills-form [name=nameEn]');let value=await title.inputValue();await title.fill(value+' unsaved');
await p.locator('[data-skill-kind=buff]').click();await p.locator('#balance-content tbody tr').first().waitFor();let inp=p.locator('#balance-content tbody tr').first().locator('input').first();let bv=await inp.inputValue();await inp.fill(bv+' unsaved');
await p.locator('#balance-save').click();await p.waitForFunction(()=>document.querySelector('#balance-status').textContent.includes('revision conflict'));
if(await p.locator('#balance-content tbody tr').first().locator('input').first().inputValue()!==bv+' unsaved')throw Error('balance conflict lost draft');
await p.locator('[data-skill-kind=character]').click();if(await title.inputValue()!==value+' unsaved')throw Error('character draft lost on category switch');await p.locator('#nav-monsters').click();await p.locator('#nav-skills').click();if(await title.inputValue()!==value+' unsaved')throw Error('character draft lost on route switch');
await p.locator('#skills-save').click();await p.waitForFunction(()=>document.querySelector('#skills-status').textContent.includes('fixture skill conflict'));if(await title.inputValue()!==value+' unsaved'||skillPosts.length!==1)throw Error('character save/conflict');
await p.locator('[data-skill-kind=buff]').click();if(await p.locator('#balance-content tbody tr').first().locator('input').first().inputValue()!==bv+' unsaved')throw Error('balance draft lost after failed save');
console.log('PASS Character draft/route, Character POST CAS error and balance 409 preservation',skillPosts.length,balancePosts.length);await b.close()})().catch(e=>{console.error(e);process.exit(1)});
