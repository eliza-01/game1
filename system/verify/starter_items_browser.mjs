// Real local Chromium through Options -> Starter Items; POST is the actual isolated Python route.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';

const root=new URL('../../',import.meta.url), staticPath=new URL('../control-center/static/',import.meta.url);
const dir=mkdtempSync(join(tmpdir(),'game1-starter-items-chrome-'));
const work=join(dir,'fixture');
const chrome=process.env.CHROMIUM || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const writes=[], apiCalls=[];
const png='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0uQAAAAASUVORK5CYII=';
const rect={offset:[0,0],size:[1,1]};
const art={atlases:[{name:'fixture',preview:png,atlas:{width:1,height:1,sprites:{item:rect}}}],
    defaults:{},assignments:{Coins:{atlas:'fixture',sprite:'item'},rusty_sword:{atlas:'fixture',sprite:'item'}}};
const web=createServer(async(req,res)=>{
    const path=new URL(req.url,'http://127.0.0.1').pathname;
    const json=(status,body)=>res.writeHead(status,{'content-type':'application/json; charset=utf-8'}).end(JSON.stringify(body));
    if (path==='/api/options'||path==='/api/options/starter-items') {
        apiCalls.push(path);
        let body=''; for await(const chunk of req) body+=chunk;
        if(req.method==='POST') writes.push(JSON.parse(body));
        try {
            const [status,data]=JSON.parse(execFileSync(process.env.PYTHON||'python',['system/verify/test_starter_items_options.py',
                '--browser',work,req.method,path],{cwd:root,encoding:'utf8',input:body}));
            return json(status,data);
        } catch(error) {console.error(error);return json(500,{error:'fixture options failure'});}
    }
    if (path==='/api/interface-icons/library') return json(200,art);
    if (path.startsWith('/api/')) return json(200,{items:[],options:{},locations:[],characters:[],records:[],runtime:{}});
    const file=path==='/'?'index.html':basename(path);
    const type={html:'text/html',css:'text/css',js:'application/javascript',png:'image/png',svg:'image/svg+xml'}[file.split('.').at(-1)];
    if(req.method!=='GET'||!type||!/^[-a-zA-Z0-9._]+$/.test(file)){res.writeHead(404).end();return;}
    try {res.writeHead(200,{'content-type':type+'; charset=utf-8'}).end(readFileSync(new URL(file,staticPath)));}
    catch {res.end();}
});
await new Promise(r=>web.listen(0,'127.0.0.1',r));
const exe=spawn(chrome,['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-extensions',
    '--disable-sync','--remote-debugging-port=0','--user-data-dir='+join(dir,'chromium'),'about:blank'],{stdio:'ignore',windowsHide:true});
const nap=ms=>new Promise(r=>setTimeout(r,ms));
async function until(get,description){for(let i=0;i<100;i++){try{const x=await get();if(x)return x}catch{}await nap(70)}throw Error(description);}
let socket;
try {
    const port=await until(()=>Number(readFileSync(join(dir,'chromium','DevToolsActivePort'),'utf8').split(/\r?\n/)[0]),'Chromium did not launch');
    const ws=await until(async()=>(await (await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page')?.webSocketDebuggerUrl,'Chromium page missing');
    socket=new WebSocket(ws);
    await new Promise((ok,no)=>{socket.onopen=ok;socket.onerror=no});
    const pending=new Map();let seq=0;
    socket.onmessage=({data})=>{const x=JSON.parse(data),cb=pending.get(x.id);if(cb){pending.delete(x.id); x.error?cb[1](Error(x.error.message)):cb[0](x.result);}};
    const rpc=(method,params={})=>new Promise((ok,no)=>{const id=++seq;pending.set(id,[ok,no]);socket.send(JSON.stringify({id,method,params}));});
    const run=async expression=>{const r=await rpc('Runtime.evaluate',{expression,returnByValue:true});
        if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description??r.exceptionDetails.text);return r.result.value;};
    const q=s=>'document.querySelector('+JSON.stringify(s)+')';
    const click=s=>run(q(s)+'.click()');
    const input=(s,n)=>run('(()=>{const e='+q(s)+';e.value='+JSON.stringify(String(n))+';e.dispatchEvent(new Event("input",{bubbles:true}));})()');
    const navigate=async()=>{
        await rpc('Page.navigate',{url:'http://127.0.0.1:'+web.address().port+'/'});
        await until(()=>run('document.readyState==="complete" && Boolean(window.game1StarterItemsRender)'),'actual UI scripts not loaded');
        await click('#nav-options');
        await until(()=>run(q('#starter-items-state')+'.textContent.includes("Набор") || Boolean(document.querySelector(".starter-item-row"))'),'Options GET did not render starter default');
    };
    const open=async()=>{await click('#option-starter-items > summary');
        await until(()=>run('!'+q('#starter-items-add')+'.disabled'),'starter item catalog did not load');};
    const choose=async(id)=>{
        await click('#starter-items-add');
        assert.equal(await run(q('#starter-items-picker')+'.open'),true);
        await input('#starter-items-search','#'+id);
        await click('#starter-items-choices [data-item-id="'+id+'"]');
        assert.equal(await run(q('#starter-items-picker')+'.open'),false);
    };
    const save=async(count)=>{
        await click('#starter-items-save');
        await until(()=>writes.length===count,'save did not reach actual API');
        await until(()=>run(q('#starter-items-save')+'.disabled'),'saved revision not rendered');
    };
    await navigate();
    assert.equal(apiCalls.filter(p=>p.endsWith('/starter-items')).length,0);
    await open();
    assert.equal(await run(q('#starter-items-save')+'.disabled'),true);
    await choose(61);
    await input('.starter-item-row input[type=number]',4);
    assert.equal(await run(q('.starter-item-row input[type=checkbox]')+'.disabled'),true);
    await choose(5);
    await click('.starter-item-row:nth-child(2) input[type=checkbox]');
    await choose(8);
    await click('.starter-item-row:nth-child(3) input[type=checkbox]');
    assert.equal(await run(q('.starter-item-row:nth-child(2) input[type=checkbox]')+'.checked'),false);
    await click('.starter-item-row:nth-child(3) button:last-child');
    await click('.starter-item-row:nth-child(2) input[type=checkbox]');
    await choose(40);
    assert.equal(await run(q('.starter-item-row:nth-child(3) input[type=checkbox]')+'.disabled'),true);
    await until(()=>run(q('.starter-item-row:first-child .gameplay-item-icon')+'.style.backgroundImage.includes("gameplay-item-atlas")'),'gold atlas preview missing');
    await input('.starter-item-row:nth-child(2) input[type=number]',30);
    assert.equal(await run(q('#starter-items-save')+'.disabled'),true);
    assert.match(await run(q('#starter-items-state')+'.textContent'),/Не помещается/);
    await input('.starter-item-row:nth-child(2) input[type=number]',1);
    await rpc('Emulation.setDeviceMetricsOverride',{width:390,height:700,deviceScaleFactor:1,mobile:false});
    assert.equal(await run('(()=>{const p='+q('#option-starter-items')+';return p.scrollWidth<=p.clientWidth+1&&[...p.querySelectorAll(".starter-item-row")].every(row=>row.scrollWidth<=row.clientWidth+1);})()'),true);
    await save(1);
    assert.deepEqual(writes[0],{starterItems:[{itemId:61,quantity:4},{itemId:5,quantity:1,equip:true},{itemId:40,quantity:1}],starterItemsExpected:[]});
    await navigate();
    await open();
    const ids=await run('[...document.querySelectorAll(".starter-item-name")].map(node=>Number(node.dataset.itemId))');
    assert.deepEqual(ids,[61,5,40]);
    for(let i=0;i<3;i++)await click('.starter-item-row button:last-child');
    await save(2);
    assert.deepEqual(writes[1],{starterItems:[],starterItemsExpected:writes[0].starterItems});
    const manifest=JSON.parse(readFileSync(join(work,'assets/manifests/options.json'),'utf8'));
    assert.deepEqual(manifest.starterItems,[]);
    console.log('starter items browser: lazy real API, icon, item ID search, quantity, single equip, 390px, save/reload/clear PASS');
} finally {socket?.close();exe.kill(); await new Promise(r=>web.close(r));}
