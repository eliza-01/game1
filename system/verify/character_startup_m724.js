// Minimal DOM/HTTP double: actual Database renderer, independent profile saves.
const assert=require('node:assert/strict');
const fs=require('node:fs');
class Node {
  constructor(tag){this.tagName=tag;this.children=[];this.value='';this.textContent='';this.isConnected=true;this.disabled=false;this.dataset={};}
  append(...nodes){this.children.push(...nodes)}
  replaceChildren(...nodes){this.children=nodes}
  insertBefore(child,before){this.children.splice(this.children.indexOf(before),0,child)}
  setAttribute(k,v){this[k]=v}
  querySelectorAll(selector){const sels=selector.split(',');return this.children.flatMap(n=>[...(sels.some(s=>s===n.tagName||(s.startsWith('.')&&(n.className||'').split(' ').includes(s.slice(1))))?[n]:[]),...n.querySelectorAll(selector)])}
  querySelector(selector){return this.querySelectorAll(selector)[0]||null}
}
global.document={createElement:t=>new Node(t)};
global.window={dispatchEvent:()=>{}};
global.Event=class{};
const ready=id=>({id,display_name:id,visual_mode:'assembly',assembly_resolved:{ready:true},assembly:{schema_version:2}});
const snapshot={defaultArchetypeId:'male',studioAdminArchetypeId:'female',items:[ready('male'),ready('female'),{...ready('draft'),assembly_resolved:{ready:false}}]};
let posts=0;
global.request=async(url,options)=>{
  if(options){assert.equal(url,'/api/characters/assemblies/profile');const p=JSON.parse(options.body);assert.deepEqual(p,{id:'female',purpose:'default'});snapshot.defaultArchetypeId=p.id;posts++;return {}}
  assert.equal(url,'/api/characters');return snapshot;
};
require('../control-center/static/character-startup.js');
(async()=>{
 const d=JSON.parse(fs.readFileSync('config/balance/gameplay.json','utf8'));let edits=0;const root=new Node('div');
 window.game1RenderCharacterStartup(root,d,()=>edits++);
 await Promise.resolve();
 const inputs=root.querySelectorAll('input');assert.equal(inputs.length,Object.keys(d.rules).length+1);
 const hp=inputs.find(n=>n['aria-label']==='Max HP');hp.value='222';hp.oninput();assert.equal(d.levels[0].hp,222);assert.equal(edits,1);
 const profile=root.querySelector('.db-startup-profiles');const [picker,admin]=profile.querySelectorAll('select');
 assert.equal(picker.value,'male');assert.equal(admin.value,'female');assert.equal(picker.children.length,3);
 picker.value='female';picker.onchange();const save=profile.querySelector('button');assert.equal(save.disabled,false);await save.onclick();
 assert.equal(posts,1);assert.equal(d.levels[0].hp,222);assert.equal(edits,1);assert.equal(profile.querySelector('select').value,'female');
 console.log('Database draft and separate startup selection PASS');
})().catch(e=>{console.error(e);process.exitCode=1});
