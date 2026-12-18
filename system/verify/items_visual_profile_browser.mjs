// Chromium CDP, local isolated item fixture. No live endpoint or browser session.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync,readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
const resource = filename => readFileSync(new URL('../control-center/static/'+filename,import.meta.url),'utf8');
const dir = mkdtempSync(join(tmpdir(),'game1-visual-profile-chrome-'));
const chrome = process.env.CHROMIUM || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const html = resource('index.html');
const page = '<!doctype html><meta charset="utf-8"><div id="items-view">' +
  html.split('<div id="items-view" hidden>',2)[1].split('<div id="kanban-view"',1)[0] +
  '<script>window.request=async path=>(await fetch(path)).json()</script><script src="/items.js"></script>' +
  '<script>window.game1ItemsLoad()</script>';
const fixture={revision:49,items:[{id:41,slug:'fixture_pickaxe',sku:'TOOL-000003',name:'Pickaxe',description:'',kind:'tool',
  subtype:'equipment',modelSlug:'hammer',balanceId:'weapon_035',balance:null,draftRevision:3,weightGrams:0,referencePrice:0,
  maxStack:1,iconKey:'',permissions:{}}],options:{kinds:['material','tool','weapon'],subtypes:['raw'],models:['hammer'],
  profiles:['weapon_001','weapon_035'],modelTypes:{hammer:'sword'},profileTypes:{weapon_001:'sword',weapon_035:'axe'},permissions:[]}};
let writes=0;
const web=createServer((req,res)=>{
 if(req.method!=='GET'){writes+=1;res.writeHead(405).end();return}
 if(req.url==='/'){res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'}).end(page);return}
 if(req.url==='/items.js'){res.writeHead(200,{'Content-Type':'text/javascript; charset=utf-8'}).end(resource('items.js'));return}
 if(req.url==='/api/items'){res.writeHead(200,{'Content-Type':'application/json'}).end(JSON.stringify(fixture));return}
 res.writeHead(404).end();
});
await new Promise(r=>web.listen(0,'127.0.0.1',r));
const exe=spawn(chrome,['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-extensions',
 '--disable-sync','--remote-debugging-port=0','--user-data-dir='+dir,'about:blank'],{stdio:'ignore',windowsHide:true});
const nap=ms=>new Promise(r=>setTimeout(r,ms));
async function until(get){for(let i=0;i<100;i++){try{const x=await get();if(x)return x}catch{}await nap(90)}throw Error('Chromium/fixture timed out')}
let socket;
try {
 const port=await until(()=>Number(readFileSync(join(dir,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]));
 const wsUrl=await until(async()=>(await (await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page')?.webSocketDebuggerUrl);
 socket=new WebSocket(wsUrl);
 await new Promise((ok,no)=>{socket.onopen=ok;socket.onerror=no});
 const callbacks=new Map();let seq=0;
 socket.onmessage=({data})=>{const x=JSON.parse(data), cb=callbacks.get(x.id); if(cb){callbacks.delete(x.id);x.error?cb[1](Error(x.error.message)):cb[0](x.result)}};
 const rpc=(method,params={})=>new Promise((ok,no)=>{const id=++seq;callbacks.set(id,[ok,no]);socket.send(JSON.stringify({id,method,params}))});
 const run=async expression=>{const r=await rpc('Runtime.evaluate',{expression,returnByValue:true});if(r.exceptionDetails)throw Error(r.exceptionDetails.text);return r.result.value};
 await rpc('Page.navigate',{url:'http://127.0.0.1:'+web.address().port+'/'});
 await until(()=>run('document.querySelector("#items-combat-type input")?.value === "axe"'));
 assert.equal(await run('document.querySelector("#items-model option:checked").textContent'),'hammer / sword');
 assert.equal(await run('document.querySelector("#items-balance select").value'),'weapon_035');
 assert.equal(await run('document.querySelector("#items-combat-type").textContent'),'Profile type');
 await run(`(()=>{const f=document.querySelector('#items-balance select');f.value='weapon_001';f.dispatchEvent(new Event('input',{bubbles:true}));})()`);
 assert.equal(await run('document.querySelector("#items-combat-type input").value'),'sword');
 assert.equal(await run('document.querySelector("#items-model option:checked").textContent'),'hammer / sword');
 assert.equal(writes,0);
 console.log('PASS: Chrome Items displays model and saved profile separately, updates profile type independently, no writes.');
} finally { socket?.close(); exe.kill(); web.close(); }
