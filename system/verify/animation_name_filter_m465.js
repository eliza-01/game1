'use strict';
// UI integration with the real animation renderer; no browser dependencies.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const root = path.resolve(__dirname, '..', 'control-center', 'static');
const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
assert.match(html, /id="animation-name-search"[^>]*type="search"|id="animation-name-search" type="search"/);
const controls = new Map();
function get(id) {
  if (!controls.has(id)) controls.set(id, {
    value:'', checked:true, textContent:'', children:[], dataset:{},
    replaceChildren(){this.children=[];}, append(el){this.children.push(el);},
    addEventListener(name, fn){this[name]=fn;},
    querySelectorAll(){return []}, querySelector(){return null;}, showModal(){this.open=true;},
  });
  return controls.get(id);
}
const window = {};
const document = {
  getElementById:get,
  querySelectorAll:()=>[],
  createElement:()=>({dataset:{},innerHTML:'',className:'', controls:new Map(),
    querySelector(selector){
      if (!selector.startsWith('[data-')||!this.innerHTML.includes(selector.slice(1,-1))) return null;
      if (!this.controls.has(selector)) this.controls.set(selector,{addEventListener(key,fn){this[key]=fn;}});
      return this.controls.get(selector);
    }}),
};
const context = {window,document,localStorage:{getItem:()=> '1',setItem(){}}, console};
vm.runInNewContext(fs.readFileSync(path.join(root,'character-animation-ui.js'),'utf8'),context);
const state = {animationFilter:'all',animations:{items:[],filenameRules:[
  {scope:'social',context:'social',state:'clap',canonicalFilename:'human_male_social_clap.rbxm'},
  {scope:'social',context:'social',state:'sad',canonicalFilename:'human_male_social_sad.rbxm'},
  {scope:'base',context:'base',state:'idle',canonicalFilename:'human_male_base_idle.rbxm'},
  {scope:'skill',context:'skill',state:'cast',label:'Shared spell cast',canonicalFilename:'human_common_skill_cast_01.rbxm',hintOnly:true},
  {scope:'skill',context:'skill',state:'sweet_home_cast',label:'Skill ID + cast',canonicalFilename:'human_male_skill_sweet_home_cast_01.rbxm',hintOnly:true},
]}};
const requests=[];
window.game1AnimationUI.init({state:()=>state,render:()=>window.game1AnimationUI.renderRows(),
  load:async()=>window.game1AnimationUI.renderRows(),
  toast:(why)=>assert.fail(why),
  request:async(url,settings)=>{
    requests.push([url,settings]);
    if(url.includes('choose-character-animation-file')) return {path:'fixture.rbxm'};
    if(url.endsWith('/stage-replacement')){
      state.animations.commonSources[0]={...state.animations.commonSources[0],status:'CHANGED',sha256:'new-digest'};
      return {assetId:'777010',status:'CHANGED'};
    }
    return {};
  }});
const rows=()=>get('animation-rows').children;
window.game1AnimationUI.renderRows();
assert.equal(rows().length,3);
get('animation-name-search').value='CLAP';
get('animation-name-search').input();
assert.equal(rows().length,1);
assert.equal(rows()[0].dataset.slot,'clap');
state.animationFilter='base';
window.game1AnimationUI.renderRows();
assert.equal(rows().length,0,'search must respect section filter');
state.animationFilter='social';
window.game1AnimationUI.renderRows();
assert.equal(rows().length,1);
get('animation-name-search').value='sad';
get('animation-name-search').input();
assert.equal(rows()[0].dataset.slot,'sad');
get('animation-name-search').keydown({key:'Escape'});
assert.equal(get('animation-name-search').value,'');
assert.equal(rows().length,2);
assert.match(html, /data-animation-section="skill"/);
state.animationFilter='skill';
window.game1AnimationUI.renderRules();
assert.match(get('animation-filename-rules').innerHTML, /human_male_skill_sweet_home_cast_01/);
assert.match(get('animation-filename-rules').innerHTML, /human_common_skill_cast_01/);
window.game1AnimationUI.renderRows();
assert.equal(rows().length,0,'guide must not manufacture a missing Skill row');
state.animationCommon=true;
state.animations.shared=[
  {scope:'skill',slot:'sweet_home_cast',variant:1,source_character:'human_common',status:'PUBLISHED',name:'skill_sweet_home_cast_01'},
  {scope:'social',slot:'clap',variant:1,source_character:'human_common',status:'PUBLISHED',name:'social_clap_01'},
];
window.game1AnimationUI.renderRows();
assert.equal(rows().length,1);
assert.equal(rows()[0].dataset.slot,'sweet_home_cast');
get('animation-name-search').value='missing search';
get('animation-name-search').input();
assert.equal(rows().length,0);
(async()=>{
  state.animations.shared=[];
  state.animations.commonSources=[{binding_id:'common-binding',clip_id:'common-clip',scope:'skill',slot:'cast',
    variant:1,character_id:'human_common',name:'skill_cast_01',status:'PUBLISHED',asset_id:'777010'}];
  state.animations.sharedCandidates=[{bindingId:'common-binding',ready:true}];
  get('animation-name-search').keydown({key:'Escape'});
  assert.equal(rows().length,1);
  assert.match(rows()[0].innerHTML,/Не назначена/);
  assert.match(rows()[0].innerHTML,/777010/);
  assert.doesNotMatch(rows()[0].innerHTML,/data-shared-remove/);
  await rows()[0].querySelector('[data-share]').click();
  assert.deepEqual(JSON.parse(requests[0][1].body),{bindingId:'common-binding',enabled:true});
  rows()[0].querySelector('[data-common-replace]').click();
  assert.equal(get('animation-replace-dialog').open,true);
  assert.match(get('animation-replace-review').innerHTML,/777010/);
  await get('animation-replace-choose').onclick();
  await get('animation-replace-confirm').onclick();
  assert.equal(requests[2][0],'/api/animations/common-clip/stage-replacement');
  assert.equal(get('animation-replace-check').disabled,false,'changed status is read back from commonSources');
  assert.match(rows()[0].innerHTML,/Проверить \/ Replace/);
  state.animations.shared=[{scope:'skill',slot:'cast',variant:1,source_character:'human_common',
    source_binding_id:'common-binding',status:'UNAVAILABLE',name:'skill_cast_01',asset_id:'777010'}];
  window.game1AnimationUI.renderRows();
  assert.equal(rows().length,1,'active Common source appears once');
  assert.match(rows()[0].innerHTML,/data-common-replace/);
  assert.match(rows()[0].innerHTML,/data-shared-remove/);
  state.animations.shared=[{scope:'skill',slot:'cast',variant:1,source_character:'human_female',
    source_binding_id:'female-binding',status:'PUBLISHED',name:'original'}];
  state.animations.commonSources=[];
  window.game1AnimationUI.renderRows();
  assert.doesNotMatch(rows()[0].innerHTML,/data-common-replace/);
  await rows()[0].querySelector('[data-common-source]').click();
  assert.equal(state.animationCharacter,'human_female');
  assert.equal(state.animationSelected,'female-binding');
  assert.equal(state.animationCommon,false);
  console.log('m465 animation search/filter and Common retention, Replace and source routes: ok');
})().catch(error=>{console.error(error);process.exitCode=1;});
