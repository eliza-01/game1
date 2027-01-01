// Run by test_sound_interactions.py against its real disposable Control Center backend.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {mkdtempSync,readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

const [port,chrome]=process.argv.slice(2);
const dir=mkdtempSync(join(tmpdir(),'eyesland-world-sounds-chrome-'));
const processHandle=spawn(chrome,['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking',
  '--disable-extensions','--disable-sync','--autoplay-policy=no-user-gesture-required',
  '--remote-debugging-port=0','--user-data-dir='+dir,'about:blank'],{stdio:'ignore',windowsHide:true});
const nap=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function wait(read) {
  for(let i=0;i<110;i++){
    try {const value=await read();if(value)return value;}catch {}
    await nap(70);
  }
  throw Error('Chromium timed out');
}
let socket;
try{
  const cdp=await wait(()=>Number(readFileSync(join(dir,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]));
  const ws=await wait(async()=>(await(await fetch('http://127.0.0.1:'+cdp+'/json/list')).json()).find(x=>x.type==='page')?.webSocketDebuggerUrl);
  socket=new WebSocket(ws);
  await new Promise((ok,no)=>{socket.onopen=ok;socket.onerror=no;});
  let seq=0;
  const callbacks=new Map();
  socket.onmessage=({data})=>{const message=JSON.parse(data),cb=callbacks.get(message.id);if(cb){callbacks.delete(message.id);message.error?cb[1](Error(message.error.message)):cb[0](message.result);}};
  const rpc=(method,params={})=>new Promise((yes,no)=>{const id=++seq;callbacks.set(id,[yes,no]);socket.send(JSON.stringify({id,method,params}));});
  const run=async expression=>{const result=await rpc('Runtime.evaluate',{expression,returnByValue:true});
    if(result.exceptionDetails)throw Error(result.exceptionDetails.exception?.description??result.exceptionDetails.text);return result.result.value;};
  const query=selector=>'document.querySelector('+JSON.stringify(selector)+')';
  const click=selector=>run(query(selector)+'.click()');
  const row=key=>'[data-sound-interaction='+key+']';
  const group=(key)=>row(key)+' select';
  const change=(selector,value,event='change')=>run('(()=>{const n='+query(selector)+';n.value='+JSON.stringify(value)+';n.dispatchEvent(new Event('+JSON.stringify(event)+',{bubbles:true}));})()');
  const saved=()=>wait(()=>run(query('#sounds-environment-status')+'.dataset.kind==="success"'));
  await rpc('Page.navigate',{url:'http://127.0.0.1:'+port+'/'});
  await wait(()=>run('document.readyState==="complete" && Boolean(window.game1SoundsLoad)'));
  await click('#nav-sounds');
  await wait(()=>run(query('#sounds-status')+'.textContent.startsWith("Ready")'));
  await click('[data-sound-page=gameplay-interactions]');
  await wait(()=>run('document.querySelectorAll("[data-sound-interaction]").length===17'));
  assert.equal(await run(query(group('door_open'))+'.value'),'');
  assert.equal(await run(query(group('door_open'))+'.options[0].textContent'),'\u0411\u0435\u0437 \u0437\u0432\u0443\u043a\u0430');
  assert.equal(await run(query('#sounds-environment-save')+'.disabled'),true);
  assert.equal(await run(query(group('door_open')+' option[value=":ripple:waterenter"]')+'.value'),':ripple:waterenter');
  await change(group('door_open'),':ripple:waterenter');
  const variant=row('door_open')+' label:nth-of-type(2) select';
  assert.equal(await run(query(variant)+'.options.length'),3);
  const pinned=await run(query(variant)+'.options[2].value');
  await change(variant,pinned);
  await change(row('door_open')+' input','40','input');
  await click(row('door_open')+' button');
  await wait(()=>run('!document.querySelector("#sounds-player").hidden'));
  await change(group('fire_ignite'),':unpublished:step');
  assert.equal(await run(query(row('fire_ignite')+' .sound-interaction-status')+'.textContent.includes("Audio")'),true);
  await click('[data-sound-page=gameplay-events]');
  await wait(()=>run(query('#sounds-environment-heading')+'.textContent==="Gameplay events"'));
  await click('[data-sound-page=gameplay-interactions]');
  await wait(()=>run('document.querySelectorAll("[data-sound-interaction]").length===17'));
  assert.equal(await run(query(variant)+'.value'),pinned);
  await click('#sounds-environment-save');await saved();
  const response=await (await fetch('http://127.0.0.1:'+port+'/api/sounds/environment')).json();
  assert.deepEqual(response.interactions,{door_open:{group:':ripple:waterenter',variant:Number(pinned),volume:.4},fire_ignite:{group:':unpublished:step'}});
  assert.deepEqual(response.events,{waterenter:':ripple:waterenter'});
  await rpc('Emulation.setDeviceMetricsOverride',{width:390,height:750,deviceScaleFactor:1,mobile:false});
  assert.equal(await run('[...document.querySelectorAll(".sound-interaction-row")].every(e=>e.scrollWidth<=e.clientWidth+1)'),true);
  await click('#sounds-environment-refresh');
  await wait(()=>run(query('#sounds-environment-status')+'.textContent==="Ready" && '+query(variant)+'.value==='+JSON.stringify(pinned)));
  await change(group('door_open'),'');
  await change(group('fire_ignite'),'');
  await click('#sounds-environment-save');await saved();
  await click('[data-sound-page=gameplay-events]');
  const level=row('level_up');
  await wait(()=>run('Boolean('+query(level)+')'));
  assert.equal(await run(query(group('level_up'))+'.value'),'');
  assert.equal(await run(query(level+' button')+'.disabled'),true);
  assert.equal(await run(query(level+' b')+'.textContent'),'Level up');
  assert.equal(await run(query(level)+'.scrollWidth<='+query(level)+'.clientWidth+1'),true);
  await change(group('level_up'),':oak:hit'); // use an existing differently tagged Library bank
  const levelVariant=level+' label:nth-of-type(2) select';
  const chosen=await run(query(levelVariant)+'.options[2].value');
  await change(levelVariant,chosen);
  await change(level+' input','70','input');
  const success=row('upgrade_success'), failure=row('upgrade_fail');
  for(const [key,label] of [['upgrade_success','Upgrade Success'],['upgrade_fail','Upgrade Fail']]){
    assert.equal(await run(query(row(key)+' b')+'.textContent'),label);
    assert.equal(await run(query(group(key))+'.value'),'');
    assert.equal(await run(query(row(key)+' button')+'.disabled'),true);
    assert.equal(await run(query(row(key))+'.scrollWidth<='+query(row(key))+'.clientWidth+1'),true);
    await change(group(key),':oak:hit');
  }
  const successVariant=success+' label:nth-of-type(2) select';
  const failureVariant=failure+' label:nth-of-type(2) select';
  const successChosen=await run(query(successVariant)+'.options[1].value');
  const failureChosen=await run(query(failureVariant)+'.options[2].value');
  await change(successVariant,successChosen);
  await change(failureVariant,failureChosen);
  await change(success+' input','50','input');
  await change(failure+' input','80','input');
  const portal=row('portal');
  assert.equal(await run(query(portal+' b')+'.textContent'),'Portal');
  assert.equal(await run(query(group('portal'))+'.value'),'');
  assert.equal(await run(query(portal+' button')+'.disabled'),true);
  await change(group('portal'),':oak:hit');
  const portalVariant=portal+' label:nth-of-type(2) select';
  const portalChosen=await run(query(portalVariant)+'.options[2].value');
  await change(portalVariant,portalChosen);
  await change(portal+' input','60','input');
  assert.equal(await run(query(success+' button')+'.disabled'),false);
  assert.equal(await run(query(failure+' button')+'.disabled'),false);
  await click('[data-sound-page=environment-events]');
  await wait(()=>run(query('#sounds-environment-heading')+'.textContent==="Environment events"'));
  assert.equal(await run('Boolean('+query(level)+')'),false);
  await click('[data-sound-page=gameplay-events]');
  await wait(()=>run('Boolean('+query(level)+')'));
  assert.equal(await run(query(levelVariant)+'.value'),chosen);
  await click('#sounds-environment-save');await saved();
  let progression=(await (await fetch('http://127.0.0.1:'+port+'/api/sounds/environment')).json()).progression;
  assert.deepEqual(progression,{
    level_up:{group:':oak:hit',variant:Number(chosen),volume:.7},
    upgrade_success:{group:':oak:hit',variant:Number(successChosen),volume:.5},
    upgrade_fail:{group:':oak:hit',variant:Number(failureChosen),volume:.8},
    portal:{group:':oak:hit',variant:Number(portalChosen),volume:.6}
  });
  await click('#sounds-environment-refresh');
  await wait(()=>run(query('#sounds-environment-status')+'.textContent==="Ready"'));
  assert.equal(await run(query(levelVariant)+'.value'),chosen);
  assert.equal(await run(query(successVariant)+'.value'),successChosen);
  assert.equal(await run(query(failureVariant)+'.value'),failureChosen);
  await change(group('level_up'),'');
  await change(group('upgrade_success'),'');
  await change(group('upgrade_fail'),'');
  await change(group('portal'),'');
  await click('#sounds-environment-save');await saved();
  progression=(await (await fetch('http://127.0.0.1:'+port+'/api/sounds/environment')).json()).progression;
  assert.deepEqual(progression,{});
  await click('[data-sound-page=gameplay-fishing]');
  await wait(()=>run('document.querySelectorAll("[data-sound-interaction]").length===9'));
  const cast=row('fishing_cast');
  assert.equal(await run(query('#sounds-environment-heading')+'.textContent'),'Fishing');
  assert.equal(await run(query('#sounds-environment-save')+'.disabled'),true);
  assert.equal(await run('[...document.querySelectorAll(".sound-interaction-row")].every(e=>e.scrollWidth<=e.clientWidth+1)'),true);
  await change(group('fishing_cast'),':oak:hit');
  const castVariant=cast+' label:nth-of-type(2) select';
  const pinnedCast=await run(query(castVariant)+'.options[2].value');
  await change(castVariant,pinnedCast);
  await change(cast+' input','60','input');
  await click('[data-sound-page=gameplay-interactions]');
  await wait(()=>run('document.querySelectorAll("[data-sound-interaction]").length===17'));
  await click('[data-sound-page=gameplay-fishing]');
  await wait(()=>run('Boolean('+query(castVariant)+')'));
  assert.equal(await run(query(castVariant)+'.value'),pinnedCast);
  await click('#sounds-environment-save');await saved();
  let fishing=(await (await fetch('http://127.0.0.1:'+port+'/api/sounds/environment')).json()).fishing;
  assert.deepEqual(fishing,{fishing_cast:{group:':oak:hit',variant:Number(pinnedCast),volume:.6}});
  await click('#sounds-environment-refresh');
  await wait(()=>run(query('#sounds-environment-status')+'.textContent==="Ready"'));
  assert.equal(await run(query(castVariant)+'.value'),pinnedCast);
  await change(group('fishing_cast'),'');
  await click('#sounds-environment-save');await saved();
  fishing=(await (await fetch('http://127.0.0.1:'+port+'/api/sounds/environment')).json()).fishing;
  assert.deepEqual(fishing,{});
  await click('[data-sound-page=environment-assets]');
  await wait(()=>run('Boolean('+query(row('torch_burn_loop'))+')'));
  const torch=row('torch_burn_loop');
  assert.equal(await run(query('#sounds-environment-heading')+'.textContent'),'Environment assets');
  assert.equal(await run(query('#sounds-environment-hint')+'.textContent.includes("ground_torch_XX and wall_torch_XX")'),true);
  await change(group('torch_burn_loop'),':oak:hit');
  const torchVariant=torch+' label:nth-of-type(2) select';
  const pinnedTorch=await run(query(torchVariant)+'.options[2].value');
  await change(torchVariant,pinnedTorch);
  await change(torch+' input[aria-label="Torch flame: distance, studs"]','18','input');
  await change(torch+' input[min="0"]','30','input');
  await click('#sounds-environment-save');await saved();
  let assets=(await (await fetch('http://127.0.0.1:'+port+'/api/sounds/environment')).json()).assetLoops;
  assert.deepEqual(assets,{torch_burn_loop:{group:':oak:hit',variant:Number(pinnedTorch),volume:.3,distance:18}});
  await click('#sounds-environment-refresh');
  await wait(()=>run(query('#sounds-environment-status')+'.textContent==="Ready"'));
  assert.equal(await run(query(torch+' input[aria-label="Torch flame: distance, studs"]')+'.value'),'18');
  assert.equal(await run(query(torch)+'.scrollWidth<='+query(torch)+'.clientWidth+1'),true);
  await change(group('torch_burn_loop'),'');
  await click('#sounds-environment-save');await saved();
  assets=(await (await fetch('http://127.0.0.1:'+port+'/api/sounds/environment')).json()).assetLoops;
  assert.deepEqual(assets,{});
  console.log('PASS: Chromium Library bindings/preview, Interactions, Events/Level up, Fishing, Environment Assets save/reload/clear, cross-tab drafts and 390px layout.');
}finally{socket?.close();processHandle.kill();}
