// Read-only live Control Center UI verification; drafts never saved.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {mkdtempSync,readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
const dir=mkdtempSync(join(tmpdir(),'eyesland-armor-ui-'));
const chrome=spawn(process.env.CHROMIUM||'C:/Program Files/Google/Chrome/Application/chrome.exe',['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-extensions','--remote-debugging-port=0','--user-data-dir='+dir,'about:blank'],{stdio:'ignore',windowsHide:true});
const nap=ms=>new Promise(r=>setTimeout(r,ms));
async function until(get,description){for(let i=0;i<120;i++){try{const x=await get();if(x)return x}catch{}await nap(90)}throw Error(description)}
let socket;
try {
 const port=await until(()=>Number(readFileSync(join(dir,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]),'Chrome not ready');
 const url=await until(async()=>(await (await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page')?.webSocketDebuggerUrl,'page not ready');
 socket=new WebSocket(url);await new Promise((ok,no)=>{socket.onopen=ok;socket.onerror=no});
 let seq=0;const pending=new Map();socket.onmessage=({data})=>{const x=JSON.parse(data),cb=pending.get(x.id);if(cb){pending.delete(x.id);x.error?cb[1](Error(x.error.message)):cb[0](x.result)}};
 const rpc=(method,params={})=>new Promise((ok,no)=>{const id=++seq;pending.set(id,[ok,no]);socket.send(JSON.stringify({id,method,params}))});
 const run=async expression=>{const r=await rpc('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description??r.exceptionDetails.text);return r.result.value};
 await rpc('Page.navigate',{url:'http://127.0.0.1:43820/'});await until(()=>run('document.readyState==="complete" && Boolean(window.game1ItemsOpen)'),'Items UI unavailable');
 await run('document.getElementById("nav-items").click()');await until(()=>run('document.getElementById("items-rows").innerText.includes("Solar Aegis")'),'Solar not in item list');
 await run('Array.from(document.querySelectorAll("#items-rows tr")).find(x=>x.innerText.includes("ARM-000001")).querySelector("button").click()');
 const fields=await run('(()=>{const f=document.querySelector("#items-form");return [f.elements.kind.value,f.elements.modelSlug.value,f.elements.balanceId.value,f.elements.maxStack.value,f.elements.maxStack.readOnly,Array.from(f.elements.modelSlug.options).map(x=>x.value)]})()');
 assert.deepEqual(fields.slice(0,5),['armor','solar_aegis','armor_009','1',true]);assert.ok(fields[5].includes('peasant_clothes')&&!fields[5].includes('newbie_sword_01'));
 await run('document.getElementById("nav-database").click()');await until(()=>run('Array.from(document.querySelectorAll("#balance-tabs button")).some(x=>x.textContent==="Armor")'),'Database unavailable');
 await run('Array.from(document.querySelectorAll("#balance-tabs button")).find(x=>x.textContent==="Armor").click()');await until(()=>run('Boolean(document.querySelector("#balance-content tr[data-identity=armor_009]"))'),'Armor row unavailable');
 assert.ok(await run('Array.from(document.querySelectorAll("#balance-content tr[data-identity=armor_009] input")).some(x=>x.value==="Solar Aegis")'));
 assert.ok(await run('document.querySelector("#balance-content").textContent.includes("Grade / required level")'));
 await run('Array.from(document.querySelectorAll("#balance-content button")).find(x=>x.textContent==="New armor profile").click()');assert.ok(await run('Boolean(document.querySelector("#balance-content tr[data-identity=armor_010]"))'));
 console.log('PASS: real Items armor selector and Database profile editor; no POST or user data changes');
} finally {socket?.close();chrome.kill()}
