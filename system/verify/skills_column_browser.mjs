// Real Chromium exercising the Skills view against an isolated in-memory API.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';

const staticPath = new URL('../control-center/static/', import.meta.url);
const dir = mkdtempSync(join(tmpdir(),'game1-column-chrome-'));
const chrome = process.env.CHROMIUM || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const sigil = 'sweet-home-golden-sigil';
let revision=1;
let skill={id:'town_teleport',kind:'spell',rank:1,iconKey:'DoorOpen',name:{'en-us':'Town Teleport'},
  description:{'en-us':'Return home'},castMs:5000,cooldownMs:1000,effect:{type:'teleport',destination:'square'},
  presentation:{vfx:sigil,vfxTuning:{forwardStuds:1.5,glowColor:'#3FE4D0'}}};
const writes=[];
let second={...skill,id:'house_teleport',name:{'en-us':'House Teleport'},effect:{type:'teleport',destination:'plot'},presentation:{}};
const state=()=>({revision,skills:[skill,second],presentationOptions:{
  vfx:[{id:sigil,label:'Golden sigil'},{id:'cast-aura',label:'Cast aura'}],
  animation:[{scope:'social',slot:'clap',variant:1,label:'Clap'}],sound:[],
  castProp:[{id:'newbie_sword_01',label:'Newbie Sword'}]
}});
const web=createServer(async (req,res)=>{
  const path=new URL(req.url,'http://127.0.0.1').pathname;
  if(path==='/api/skills') {
    if(req.method==='POST') {
      let raw='';for await(const chunk of req)raw+=chunk;
      const body=JSON.parse(raw);
      writes.push(body);
      if(body.revision!==revision){res.writeHead(409,{'content-type':'application/json'}).end('{}');return;}
      if(body.skill.id===skill.id)skill=body.skill;else if(body.skill.id===second.id)second=body.skill;else throw Error('unknown skill');revision+=1;
    }
    res.writeHead(200,{'content-type':'application/json'}).end(JSON.stringify(state()));return;
  }
  if(path.startsWith('/api/')) {
    res.writeHead(200,{'content-type':'application/json'}).end(JSON.stringify({items:[],options:{},locations:[],characters:[],records:[],runtime:{}}));return;
  }
  const file=path==='/'?'index.html':basename(path);
  const type={html:'text/html',css:'text/css',js:'application/javascript',png:'image/png',svg:'image/svg+xml'}[file.split('.').at(-1)];
  if(req.method!=='GET'||!type||!/^[-a-zA-Z0-9._]+$/.test(file)){res.writeHead(404).end();return;}
  try {
    const data=readFileSync(new URL(file,staticPath));
    res.writeHead(200,{'content-type':type+'; charset=utf-8'}).end(data);
  } catch {res.writeHead(404).end();}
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
  socket.onmessage=({data})=>{const x=JSON.parse(data),cb=callbacks.get(x.id);if(cb){callbacks.delete(x.id);x.error?cb[1](Error(x.error.message)):cb[0](x.result)}};
  const rpc=(method,params={})=>new Promise((ok,no)=>{const id=++seq;callbacks.set(id,[ok,no]);socket.send(JSON.stringify({id,method,params}))});
  const run=async expression=>{const r=await rpc('Runtime.evaluate',{expression,returnByValue:true});if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description??r.exceptionDetails.text);return r.result.value};
  const click=id=>run('document.getElementById('+JSON.stringify(id)+').click()');
  const field='document.querySelector("[name=sigilColumnTransparency]")';
  const value=()=>run(field+'.valueAsNumber');
  const set=n=>run(field+'.value='+JSON.stringify(String(n)));
  const save=async count=>{await click('skills-save');await until(()=>writes.length===count);await until(()=>run('document.querySelector("#skills-status").textContent.startsWith("Saved.")'));};
  await rpc('Page.navigate',{url:'http://127.0.0.1:'+web.address().port+'/'});
  await until(()=>run('document.readyState==="complete" && Boolean(window.game1SkillsLoad)'));
  await click('nav-skills');
  await until(()=>run('!document.querySelector("#skills-form").hidden && !'+field+'.disabled'));
  assert.equal(await value(),81);
  assert.match(await run('document.querySelector("#skills-sigil-column-help").textContent'),/100 = invisible/);
  await set(101);await click('skills-save');
  assert.equal(await run(field+'.validity.rangeOverflow'),true);
  assert.equal(writes.length,0);
  for(const [index,n] of [0,100,24.5].entries()) {
    await set(n);await save(index+1);
    assert.deepEqual(writes[index].skill.presentation.vfxTuning,
      {forwardStuds:1.5,glowColor:'#3FE4D0',columnTransparencyPct:n});
    assert.equal(await value(),n);
  }
  await click('skills-refresh');
  await until(()=>run('!document.querySelector("#skills-save").disabled'));
  assert.equal(await value(),24.5);
  await click('skills-sigil-reset');
  assert.equal(await value(),81);
  await save(4);
  assert.deepEqual(writes[3].skill.presentation,{vfx:sigil});
  assert.equal(await value(),81);
  await run('(()=>{const v=document.querySelector("[name=castVfx]");v.value="cast-aura";v.dispatchEvent(new Event("change"))})()');
  assert.equal(await run(field+'.disabled && document.querySelector("#skills-sigil-tuning").hidden'),true);
  await save(5);
  assert.deepEqual(writes[4].skill.presentation,{vfx:'cast-aura'});
  const named=name=>'document.querySelector("[name='+name+']")';
  const changed=(name,value)=>run('(()=>{const n='+named(name)+';n.value='+JSON.stringify(value)+';n.dispatchEvent(new Event("change"))})()');
  assert.equal(await run(named('rotationXDeg')+'.disabled && '+named('propLingerMs')+'.disabled && '+named('reverseArrivalAnimation')+'.disabled'),true);
  await changed('castPropModel','newbie_sword_01');
  await changed('castAnimation','social|clap|1');
  await changed('rotationXDeg','180');
  await changed('rotationYDeg','-18.5');
  await changed('rotationZDeg','35');
  await changed('propLingerMs','501.5');
  await run(named('reverseArrivalAnimation')+'.click()');
  assert.equal(await run(named('propLingerMs')+'.validity.stepMismatch'),true);
  await click('skills-save');
  assert.equal(writes.length,5);
  await changed('propLingerMs','500');
  await save(6);
  assert.deepEqual(writes[5].skill.presentation,{
    vfx:'cast-aura',animation:{scope:'social',slot:'clap',variant:1},
    castProp:{weaponSlug:'newbie_sword_01',rotationXDeg:180,rotationYDeg:-18.5,rotationZDeg:35},
    arrival:{propLingerMs:500,reverseAnimation:true},
  });
  await click('skills-refresh');
  await until(()=>run('!document.querySelector("#skills-save").disabled'));
  assert.equal(await run(named('rotationXDeg')+'.valueAsNumber'),180);
  assert.equal(await run(named('propLingerMs')+'.valueAsNumber'),500);
  await changed('castPropModel','');
  assert.equal(await run(named('propLingerMs')+'.disabled && !'+named('reverseArrivalAnimation')+'.disabled'),true);
  await save(7);
  assert.equal(writes[6].skill.presentation.castProp,undefined);
  assert.deepEqual(writes[6].skill.presentation.arrival,{reverseAnimation:true});
  await changed('castAnimation','');
  await save(8);
  assert.deepEqual(writes[7].skill.presentation,{vfx:'cast-aura'});
  await run('(()=>{const s=document.querySelector("#skills-select");s.value="house_teleport";s.dispatchEvent(new Event("change"))})()');
  assert.equal(await run('!document.querySelector("#skills-teleport-cast").hidden && !'+named('castPropModel')+'.disabled'),true);
  assert.equal(await run('document.querySelector("#skills-effect").textContent'),'Teleport to own plot');
  await changed('castMs','1234');await changed('cooldownMs','4321');
  await changed('castPropModel','newbie_sword_01');await changed('rotationYDeg','18');
  await save(9);assert.equal(skill.castMs,5000);assert.equal(second.castMs,1234);assert.equal(second.cooldownMs,4321);
  assert.equal(second.presentation.castProp.rotationYDeg,18);assert.deepEqual(skill.presentation,{vfx:'cast-aura'});
  console.log('PASS: Chrome Skills column limits/reset and Sweet Home prop model, 3 axes, reverse and linger lifecycle, independent Town/House settings.');
} finally { socket?.close();exe.kill();web.close(); }
