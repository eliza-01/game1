// Real Mechanics editor against the production Python API, with a disposable settings copy.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';
const root=new URL('../../',import.meta.url), staticPath=new URL('../control-center/static/',import.meta.url);
const fixture=mkdtempSync(join(tmpdir(),'game1-fishing-ranges-'));
const require=createRequire(import.meta.url);
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||join(process.env.USERPROFILE,'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const posted=[];
const web=createServer(async(req,res)=>{
  const path=new URL(req.url,'http://127.0.0.1').pathname;
  const json=(status,data)=>res.writeHead(status,{'content-type':'application/json; charset=utf-8'}).end(JSON.stringify(data));
  if(path==='/api/mechanics'||path==='/api/mechanics/fishing-settings'){
    let body='';for await(const chunk of req)body+=chunk;
    if(req.method==='POST')posted.push(JSON.parse(body));
    try{
      const [status,data]=JSON.parse(execFileSync(process.env.PYTHON||'python',['system/verify/test_fishing_settings.py','--browser',fixture,req.method,path],{cwd:root,encoding:'utf8',input:body}));
      return json(status,data);
    }catch(error){console.error(error);return json(500,{error:'fixture API failure'});}
  }
  if(path.startsWith('/api/'))return json(200,{items:[],options:{},locations:[],characters:[],records:[],runtime:{}});
  const file=path==='/'?'index.html':basename(path);
  const type={html:'text/html',css:'text/css',js:'application/javascript',png:'image/png',svg:'image/svg+xml'}[file.split('.').at(-1)];
  if(req.method!=='GET'||!type||!/^[-a-zA-Z0-9._]+$/.test(file)){res.writeHead(404).end();return;}
  try{const content=readFileSync(new URL(file,staticPath));res.writeHead(200,{'content-type':type+'; charset=utf-8'}).end(content);}
  catch{res.writeHead(404).end();}
});
await new Promise(r=>web.listen(0,'127.0.0.1',r));
let browser;
try{
  browser=await chromium.launch({executablePath:process.env.CHROMIUM||'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true,args:['--disable-gpu','--disable-background-networking']});
  const page=await browser.newPage({viewport:{width:1250,height:850}});
  const base='http://127.0.0.1:'+web.address().port;
  const open=async()=>{
    await page.goto(base);
    await page.locator('#nav-mechanics').click();
    await page.locator('#mx-tab-fishing').click();
    await page.locator('details[data-id="fishing"] > summary').click();
    await page.locator('.mx-fishing-settings').waitFor();
  };
  await open();
  const field=name=>page.locator('input[name="'+name+'"]');
  const save=page.locator('.mx-fishing-settings button[type=submit]');
  const total=page.locator('.mx-fishing-total');
  const original=await (await page.request.get(base+'/api/mechanics/fishing-settings')).json();
  assert.equal(await page.locator('.mx-fishing-range').count(),2);
  assert.equal(await page.locator('.mx-fishing-matrix tbody tr').count(),11);
  assert.equal(await page.locator('.mx-fishing-species-group').count(),6);
  const cell=(grade,tier)=>page.locator(`tr[data-rod-grade="${grade}"] td[data-rarity-tier="${tier}"]`);
  const starter=tier=>page.locator(`tr[data-rod-id="tool_fishing_rod_newbie"] td[data-rarity-tier="${tier}"]`);
  assert.equal(await starter('common').textContent(),'100%');
  assert.equal(await starter('hero').textContent(),'—');
  assert.equal(await cell('A','hero').textContent(),'—');
  assert.equal(await cell('SSS+','hero').getAttribute('data-eligible'),'true');
  const oldHero=await field('HeroWeight').inputValue();
  await field('HeroWeight').fill('0');assert.equal(await cell('S','hero').textContent(),'0%');
  await field('HeroWeight').fill('1000');assert.notEqual(await cell('S','hero').textContent(),'0%');
  await field('HeroWeight').fill(oldHero);
  assert.equal(await field('FirstBiteDelayMinMs').inputValue(),String(original.settings.FirstBiteDelayMinMs));
  assert.equal(await field('TugCountMax').inputValue(),String(original.settings.TugCountMax));
  // Reverse bounds stop submission, without a network request or unwanted rewrite.
  await field('TugCountMin').fill('20');
  await field('TugCountMax').fill('1');
  assert.equal(await field('TugCountMax').evaluate(n=>n.validity.valid),false);
  await save.click();
  assert.equal(posted.length,0);
  await field('TugCountMin').fill('2');
  await field('TugCountMax').fill('4');
  await field('FirstBiteDelayMinMs').fill('1000');
  await field('FirstBiteDelayMaxMs').fill('4500');
  const timing=original.animationTiming;
  const f=(bound,bite,count)=>(timing.fly[bound]+bite+count*timing.control[bound]+(count-1)*original.settings.TugIntervalMs+timing.pull[bound]+timing.end[bound]+original.settings.NextCastDelayMs)/1000;
  assert.ok((await total.textContent()).includes(f('minMs',1000,2).toFixed(2)+'\u2013'+f('maxMs',4500,4).toFixed(2)));
  await page.setViewportSize({width:390,height:700});
  assert.equal(await page.locator('.mx-fishing-matrix-wrap').evaluate(n=>n.scrollWidth>n.clientWidth&&n.getBoundingClientRect().right<=window.innerWidth),true);
  const fits=await page.locator('.mx-fishing-range').evaluateAll(rows=>rows.every(r=>r.scrollWidth<=r.clientWidth+1&&[...r.querySelectorAll('input')].every(x=>x.getBoundingClientRect().right<=r.getBoundingClientRect().right+1)));
  assert.equal(fits,true);
  const post=page.waitForResponse(r=>r.url().endsWith('/api/mechanics/fishing-settings')&&r.request().method()==='POST');
  await save.click();
  const result=await post;assert.equal(result.status(),200);
  assert.deepEqual(posted[0],{settings:{...original.settings,TugCountMin:2,TugCountMax:4,FirstBiteDelayMinMs:1000,FirstBiteDelayMaxMs:4500},expected:original.settings});
  await open();
  assert.equal(await field('TugCountMin').inputValue(),'2');
  assert.equal(await field('FirstBiteDelayMaxMs').inputValue(),'4500');
  console.log('PASS fishing Mechanics browser: actual editor + isolated API, range bounds, estimate, narrow layout, persisted reload');
}finally{await browser?.close();web.close();}
