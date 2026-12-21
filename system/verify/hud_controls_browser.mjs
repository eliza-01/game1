// Real Chromium exercising the HUD Controls view against isolated saved profiles.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';

const staticPath = new URL('../control-center/static/', import.meta.url);
const dir = mkdtempSync(join(tmpdir(),'game1-hud-controls-chrome-'));
const chrome = process.env.CHROMIUM || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const options=JSON.parse(execFileSync(process.env.PYTHON || 'python', [
  '-c', "import json,sys;sys.path.insert(0,'system/control-center');from services.hud_control_settings import authoring_view;print(json.dumps(authoring_view({})))"
],{cwd:new URL('../../',import.meta.url),encoding:'utf8'}));
const writes=[], iconWrites=[];
const oldAtlas='interface_actions_01_1024x512_atlas';
const names=['interface_hud_02_768x640_atlas','interface_inventory_02_1024x896_atlas','interface_abilities_02_640x512_atlas'];
const iconRecord=(name,sprites,category,publication=null)=>({name,publication,atlas:{
  image:name+'.png',width:256,height:128,cell:128,category,
  sprites:Object.fromEntries(Object.keys(sprites).map((key,i)=>[key,{offset:[128*i,0],size:[128,128]}])),spriteGroups:sprites,
}});
const icons={revision:'icons-r1',defaults:{Attack:'badge.sword',Coins:null,HotbarPage:null},assignments:{},
  controlGroups:[{id:'hud',label:'HUD',keys:['Attack','HotbarPage']},{id:'inventory',label:'Inventory',keys:['Coins']}],
  atlases:[iconRecord(oldAtlas,{'badge.sword':'controls'},null,{assetId:'11',moderationState:'Approved',current:true}),
    iconRecord(names[0],{'button.hotbar_page':'controls','action.attack':'controls'},'hud'),
    iconRecord(names[1],{'item.gold':'currency'},'inventory'),iconRecord(names[2],{'emote.wave':'emotes'},'abilities')],
  repack:{ready:false,changed:true,planRevision:'plan-r1',assignmentCount:3,families:names.map(atlas=>({atlas,approved:false}))}
};
const state=()=>options;
const web=createServer(async (req,res)=>{
  const path=new URL(req.url,'http://127.0.0.1').pathname;
  if(path==='/api/options/hud-controls') {
    if(req.method==='POST') {
      let raw='';for await(const chunk of req)raw+=chunk;
      const body=JSON.parse(raw);
      writes.push(body);
      options.hudControls[body.device]=body.settings;
    }
    res.writeHead(200,{'content-type':'application/json'}).end(JSON.stringify(state()));return;
  }
  if(path==='/api/interface-icons/library'||path==='/api/interface-icons/gameplay'){
    const result=path.endsWith('/library')?icons:{review:{},publication:icons.atlases.find(x=>x.name===new URL(req.url,'http://127.0.0.1').searchParams.get('atlas'))?.publication};
    res.writeHead(200,{'content-type':'application/json'}).end(JSON.stringify(result));return;
  }
  if(path==='/api/interface-icons/assignments'&&req.method==='POST') {
    let raw='';for await(const chunk of req)raw+=chunk;
    iconWrites.push(JSON.parse(raw));
    icons.assignments={Attack:{atlas:names[0],sprite:'action.attack'},HotbarPage:{atlas:names[0],sprite:'button.hotbar_page'},Coins:{atlas:names[1],sprite:'item.gold'}};
    icons.repack.changed=false;icons.revision='icons-r2';
    res.writeHead(200,{'content-type':'application/json'}).end(JSON.stringify(icons));return;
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
  const role=(name,field)=>'document.querySelector('+JSON.stringify('[role=group][aria-label="'+name+'"] input[aria-label="'+name+': '+field+'"]')+')';
  const entered=(name,field,n)=>run('(()=>{const i='+role(name,field)+';i.value='+JSON.stringify(String(n))+';i.dispatchEvent(new Event("input",{bubbles:true}))})()');
  const paint=(name,field)=>run(role(name,field)+'.click()');
  const checked=(name,field)=>run(role(name,field)+'.checked');
  const save=async count=>{await click('hud-controls-save');await until(()=>writes.length===count);await until(()=>run('document.querySelector("#hud-controls-status").textContent.startsWith("Saved.")'));};
  await rpc('Page.navigate',{url:'http://127.0.0.1:'+web.address().port+'/'});
  await until(()=>run('document.readyState==="complete" && Boolean(window.game1HudControlsOpen)'));
  await click('nav-interface');
  await click('interface-nav-hud-controls');
  await until(()=>run('!document.querySelector("#hud-controls-form").hidden && !document.querySelector("#hud-controls-save").disabled'));
  assert.deepEqual(await run('[...document.querySelectorAll(".hud-controls-group-title")].map(x=>x.textContent)'),['Navigation','Quickbar','Quest journal','World interactions','Resources']);
  assert.ok(await run(role('Skills','Horizontal (px)')+' instanceof HTMLInputElement'));
  assert.ok(await run(role('Emotes','Horizontal (px)')+' instanceof HTMLInputElement'));
  assert.ok(await run(role('Quickbar page','Horizontal (px)')+' instanceof HTMLInputElement'));
  assert.equal(await run(role('Inventory','Horizontal (px)')+'.valueAsNumber'),0);
  assert.equal(await run(role('Inventory','Vertical (px)')+'.valueAsNumber'),0);
  assert.equal(await run(role('Settings','Show frame')+'.closest("label").hidden'),true);
  assert.equal(await checked('Settings','Only bg'),true);
  await entered('Inventory','Horizontal (px)',-301);
  await click('hud-controls-save');
  assert.equal(writes.length,0);
  assert.equal(await run(role('Inventory','Horizontal (px)')+'.getAttribute("aria-invalid")'),'true');
  await entered('Inventory','Horizontal (px)',-37);
  await entered('Inventory','Vertical (px)',54);
  const position='World buttons position';
  assert.equal(await run(role(position,'Horizontal (px)')+'.closest("[role=group]").querySelectorAll("input").length'),2);
  assert.equal(await run(role(position,'Horizontal (px)')+'.valueAsNumber'),0);
  await entered(position,'Horizontal (px)',-60);
  await entered(position,'Vertical (px)',30);
  await paint('Inventory','Only bg');
  assert.equal(await checked('Inventory','Show frame'),false);
  assert.equal(await checked('Inventory','Only bg'),true);
  await entered('Inventory','Icon size (%)',86);
  await save(1);
  assert.deepEqual(writes[0],{device:'desktop',expected:{},settings:{InventoryToggle:{offsetXPx:-37,offsetYPx:54,backgroundOnly:true,iconPct:86},WorldButtonGroup:{offsetXPx:-60,offsetYPx:30}}});
  await paint('Inventory','Show frame');
  assert.equal(await checked('Inventory','Only bg'),false);
  assert.equal(await checked('Inventory','Show frame'),true);
  await paint('Inventory','Show frame');
  assert.equal(await checked('Inventory','Show frame'),false);
  assert.equal(await run(role('Inventory','Icon size (%)')+'.valueAsNumber'),100);
  await save(2);
  assert.deepEqual(writes[1].settings.InventoryToggle,{offsetXPx:-37,offsetYPx:54,iconPct:86});
  assert.deepEqual(writes[1].settings.WorldButtonGroup,{offsetXPx:-60,offsetYPx:30});
  await run('document.querySelector("[data-hud-device=mobile]").click()');
  assert.deepEqual(await run('[...document.querySelectorAll(".hud-controls-group-title")].map(x=>x.textContent)'),['Navigation','Quickbar','Combat','Quest journal','World interactions','Resources']);
  assert.ok(await run(role('Skills (inventory tab)','Horizontal (px)')+' instanceof HTMLInputElement'));
  assert.ok(await run(role('Emotes (inventory tab)','Tab size (px)')+' instanceof HTMLInputElement'));
  assert.ok(await run(role('Action shortcuts above Attack','Slot size (px)')+' instanceof HTMLInputElement'));
  assert.equal(await run(role('Action shortcuts above Attack','Show frame')),null);
  assert.ok(await run(role('Doors','Show frame')+' instanceof HTMLInputElement'));
  assert.ok(await run(role('Locks','Only bg')+' instanceof HTMLInputElement'));
  assert.equal(await run(role('Doors','Horizontal (px)')),null);
  assert.match(await run(role(position,'Vertical (px)')+'.closest("[role=group]").textContent'),/Auto avoids the mobile shortcuts/);
  assert.equal(await run(role(position,'Horizontal (px)')+'.valueAsNumber'),0);
  await entered(position,'Horizontal (px)',-125);
  await entered(position,'Vertical (px)',-55);
  await entered(position,'Vertical (px)',301);
  await click('hud-controls-save');
  assert.equal(writes.length,2);
  assert.equal(await run(role(position,'Vertical (px)')+'.getAttribute("aria-invalid")'),'true');
  await entered(position,'Vertical (px)',-55);
  assert.equal(await run(role('Attack','Horizontal (px)')+'.valueAsNumber'),0);
  assert.equal(await run(role('Jump','Only bg')+'.disabled'),true);
  assert.equal(await run(role('Jump','Show frame')+'.disabled'),true);
  await entered('Jump','Horizontal (px)',150);
  await entered('Jump','Vertical (px)',-12);
  await paint('Auto attack','Only bg');
  await save(3);
  assert.deepEqual(writes[2].settings,{Jump:{offsetXPx:150,offsetYPx:-12},Aim:{backgroundOnly:true},
    WorldButtonGroup:{offsetXPx:-125,offsetYPx:-55}});
  await rpc('Emulation.setDeviceMetricsOverride',{width:390,height:750,deviceScaleFactor:1,mobile:false});
  assert.equal(await run('[...document.querySelectorAll(".hud-controls-shifts")].every(e=>e.scrollWidth<=e.clientWidth+1)'),true);
  await click('hud-controls-reload');
  await until(()=>run('!document.querySelector("#hud-controls-save").disabled'));
  assert.equal(await run(role('Jump','Horizontal (px)')+'.valueAsNumber'),150);
  assert.equal(await run(role(position,'Vertical (px)')+'.valueAsNumber'),-55);
  await entered(position,'Horizontal (px)',0);
  await entered(position,'Vertical (px)',0);
  await save(4);
  assert.deepEqual(writes[3].settings,{Jump:{offsetXPx:150,offsetYPx:-12},Aim:{backgroundOnly:true}});
  await run('document.querySelector("[data-hud-device=desktop]").click()');
  assert.equal(await run(role('Inventory','Horizontal (px)')+'.valueAsNumber'),-37);
  assert.equal(await run(role(position,'Horizontal (px)')+'.valueAsNumber'),-60);
  // Actual Interface / Icons entry: no production saves and no cloud requests.
  await click('interface-nav-gameplay');
  await until(()=>run('document.querySelectorAll("#gameplay-atlas-library option").length===4 && !document.querySelector("#gameplay-atlas-library").disabled'));
  assert.deepEqual(await run('[...document.querySelectorAll("#gameplay-atlas-controls h5")].map(x=>x.textContent)'),['HUD','Inventory']);
  const chooseAtlas=name=>run(`(()=>{const e=document.querySelector('#gameplay-atlas-library');e.value=${JSON.stringify(name)};e.dispatchEvent(new Event('change'));})()`);
  await chooseAtlas(names[0]);
  await until(()=>run('document.querySelector("#gameplay-atlas-state").textContent==="Local preview" && !document.querySelector("#gameplay-atlas-library").disabled'));
  assert.equal(await run('document.querySelector("#gameplay-atlas-tiles h5").textContent'),'Controls');
  assert.equal(await run('[...document.querySelectorAll(".icon-editor-tile")].every(x=>x.disabled)'),true);
  assert.equal(await run('document.querySelector("#gameplay-atlas-repack").disabled'),true);
  assert.equal(iconWrites.length,0);
  for (const [i,family] of icons.repack.families.entries()){
    family.approved=true;icons.atlases[i+1].publication={current:true,moderationState:'Approved',assetId:String(i+20)};
  }
  icons.repack.ready=true;
  await click('gameplay-atlas-refresh');
  await until(()=>run('!document.querySelector("#gameplay-atlas-repack").disabled'));
  assert.equal(await run('[...document.querySelectorAll(".icon-editor-tile")].every(x=>x.disabled)'),true);
  await run('window.confirm=()=>true');
  await click('gameplay-atlas-repack');
  await until(()=>run('document.querySelector("#gameplay-atlas-repack-status").textContent==="New atlas set is active." && !document.querySelector("#gameplay-atlas-library").disabled'));
  assert.deepEqual(iconWrites,[{revision:'icons-r1',repackRevision:'plan-r1'}]);
  assert.equal(await run('[...document.querySelectorAll(".icon-editor-tile")].every(x=>!x.disabled)'),true);
  assert.equal(await run('[...document.querySelectorAll(".icon-editor-group-title")].every(e=>e.scrollWidth<=e.clientWidth+1)'),true);
  console.log('PASS: Chrome grouped HUD and icon chooser, isolated per-device roundtrip, optional frames, pending previews, approved whole-set activation and mobile-width layout.');
} finally { socket?.close();exe.kill();web.close(); }
