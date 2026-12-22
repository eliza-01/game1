const {chromium}=require(process.env.USERPROFILE+'/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
(async()=>{let b=await chromium.launch({executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true,args:['--disable-gpu']});let p=await b.newPage({viewport:{width:1250,height:850}});let errors=[],posts=[];p.on('pageerror',e=>errors.push(e.message));let baseline;
await p.route('**/api/balance',async route=>{
 if(route.request().method()==='GET'){let r=await route.fetch();baseline=await r.json();return route.fulfill({response:r})}
 let body=route.request().postDataJSON();posts.push(body);return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({...baseline,balance:body.balance,revision:'fixture-revision'})})
});
await p.goto('http://127.0.0.1:43820/',{waitUntil:'domcontentloaded'});await p.locator('#nav-skills').click();
await p.locator('#skills-select option').first().waitFor({state:'attached'});console.log('CHAR',await p.locator('#skills-select option').allTextContents());
await p.locator('[data-skill-kind=buff]').click();await p.locator('#skills-effects-host #balance-content tbody tr').first().waitFor();console.log('BUFF',await p.locator('#skills-effects-host #balance-content tbody tr').count());
const name=p.locator('#skills-effects-host #balance-content tbody tr').first().locator('input').first();const val=await name.inputValue();await name.fill(val+' X');
await p.locator('[data-skill-kind=debuff]').click();console.log('DEBUFF',await p.locator('#skills-effects-host #balance-content tbody tr').count());await p.locator('[data-skill-kind=buff]').click();if(await p.locator('#skills-effects-host #balance-content tbody tr').first().locator('input').first().inputValue()!==val+' X')throw Error('draft lost across tabs');
await p.locator('#nav-database').click();await p.locator('#balance-panel').waitFor();await p.locator('#balance-tabs button').filter({hasText:'Skilled Monsters'}).click();await p.locator('#skilled-monsters-editor').waitFor();
await p.locator('#nav-skills').click();await p.locator('[data-skill-kind=buff]').click();if(await p.locator('#skills-effects-host #balance-content tbody tr').first().locator('input').first().inputValue()!==val+' X')throw Error('draft lost across route');
await p.locator('#balance-save').click();await p.waitForFunction(()=>document.querySelector('#balance-status').textContent.includes('Saved'));if(posts.length!==1||posts[0].revision!==baseline.revision||!posts[0].balance.skills.some(s=>s.name===val+' X'))throw Error('bad CAS save');
console.log('PASS shared draft tabs and route; mock CAS save; errors',JSON.stringify(errors));await b.close()})().catch(e=>{console.error(e);process.exit(1)});
