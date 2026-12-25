// Real Visual presets editor rendered against an isolated, 110-preset fixture.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {existsSync,mkdtempSync,readFileSync,rmSync,writeFileSync} from "node:fs";
import {tmpdir} from "node:os";
import {join,resolve,sep} from "node:path";
import {pathToFileURL} from "node:url";
const root=new URL('../../',import.meta.url),read=p=>readFileSync(new URL(p,root),'utf8');
const schema=JSON.parse(read('config/mechanics/enchant-fx-schema.json'));
const browser=[process.env.GAME1_CHROMIUM,process.env.ProgramFiles&&join(process.env.ProgramFiles,"Google","Chrome","Application","chrome.exe"),process.env['ProgramFiles(x86)']&&join(process.env['ProgramFiles(x86)'],"Microsoft","Edge","Application","msedge.exe"),"/usr/bin/chromium","/usr/bin/google-chrome"].find(p=>p&&existsSync(p));
if(!browser){console.log("NOT RUN: no Chromium");process.exit(0)}
const setup=contract=>{
 const catalog={revision:1,categories:[{id:'fxcat_0001',name:'Blue'}],presets:Array.from({length:110},(_,i)=>({id:'enchant_'+i,name:'Preset '+i,categoryId:i<10?'fxcat_0001':null,settings:{...contract.defaults}})),upgrade:{successByRank:contract.defaultSuccessByRank,failureRank:2,bindings:{}},presentation:Object.fromEntries(contract.presentationFields.map(f=>[f.key,f.default]))};
 window.fixture={catalog,posts:[]};window.confirm=()=>true;
 window.fetch=async(url,opt)=>{
  const reply=(data)=>({ok:true,json:async()=>structuredClone(data)});
  if(url==='/api/items')return reply({items:[]});if(url==='/api/balance')return reply({balance:{rules:{maxUpgrade:20}}});
  if(url!=='/api/mechanics/enchant-presets')throw Error('wrong route '+url);
  if(!opt?.body)return reply({schema:contract,catalog});
  const p=JSON.parse(opt.body);fixture.posts.push(p);if(p.expectedRevision!==catalog.revision)throw Error('stale fixture');
  let savedCategoryId=null,savedId=null;
  if(p.action==='category_create'){savedCategoryId='fxcat_0002';catalog.categories.push({id:savedCategoryId,name:p.name})}
  if(p.action==='category_rename'){savedCategoryId=p.categoryId;catalog.categories.find(c=>c.id===p.categoryId).name=p.name}
  if(p.action==='category_delete'){catalog.categories=catalog.categories.filter(c=>c.id!==p.categoryId);catalog.presets.forEach(x=>{if(x.categoryId===p.categoryId)x.categoryId=null})}
  if(p.action==='reorder_category'){const map=new Map(catalog.presets.map(x=>[x.id,x]));let i=0;catalog.presets=catalog.presets.map(x=>(x.categoryId||'')===p.categoryId?map.get(p.presetIds[i++]):x)}
  if(p.action==='save'){let row=catalog.presets.find(x=>x.id===p.id);if(!row){row={id:'enchant_created'};catalog.presets.push(row)}Object.assign(row,{name:p.name,settings:p.settings,categoryId:p.categoryId||null});savedId=row.id}
  catalog.revision++;return reply({catalog,savedCategoryId,savedId});
 };
};
const exercise=async()=>{
 const check=(test,msg)=>{if(!test)throw Error(msg)};const byLabel=s=>document.querySelector('[aria-label="'+s+'"]');const button=text=>[...document.querySelectorAll('button')].find(x=>x.textContent===text);
 const tick=()=>new Promise(r=>setTimeout(r,25));const set=(el,v,type='input')=>{el.value=v;el.dispatchEvent(new Event(type,{bubbles:true}))};
 await Game1EnchantPresetEditor.render(document.querySelector('#host'));button('Visual effects').click();
 const filter=byLabel('Filter visual presets by category'),search=byLabel('Find visual preset'),presets=byLabel('Upgrade presets');
 check(document.querySelector('input[name="length"]').max==='300'&&document.querySelector('input[name="glowLength"]').max==='300','extended length UI');
 const spiralCount=document.querySelector('input[name="spiralCount"]');
 check(spiralCount.min==='1'&&spiralCount.max==='8'&&spiralCount.step==='1','spiral cube count limits');
 check(!byLabel('Spiral Enabled').checked&&byLabel('Spiral Match flame color').checked,'spiral disabled by default');

 check(filter.options[0].textContent==='All (110)'&&filter.options[1].textContent==='Uncategorized (100)','counts');
 const order=byLabel('Change Order');check(filter.nextElementSibling===order&&button('Refresh').parentElement.classList.contains('mx-fx-preset-headline'),'compact controls');
 order.click();let dialog=document.querySelector('dialog[open]'),orderCategory=byLabel('Order category');check(orderCategory.value==='*'&&button('Save order').disabled,'All must choose category');
 set(orderCategory,'fxcat_0001','change');const rows=()=>[...dialog.querySelectorAll('.mx-fx-order-row')];const dragFirstAfterThird=()=>{const items=rows(),dt=new DataTransfer();items[0].dispatchEvent(new DragEvent('dragstart',{dataTransfer:dt,bubbles:true}));const box=items[2].getBoundingClientRect();items[2].dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true,clientY:box.bottom-1}));};
 dragFirstAfterThird();check(rows().slice(0,3).map(x=>x.dataset.id).join(',')==='enchant_1,enchant_2,enchant_0','drag reorder draft');
 const posts=fixture.posts.length;[...dialog.querySelectorAll('button')].find(x=>x.textContent==='Cancel').click();await tick();check(fixture.posts.length===posts&&!document.querySelector('dialog[open]'),'cancel no save');
 set(filter,'fxcat_0001','change');order.click();dialog=document.querySelector('dialog[open]');orderCategory=byLabel('Order category');check(orderCategory.value==='fxcat_0001'&&orderCategory.disabled,'current category scoped');dragFirstAfterThird();button('Save order').click();await tick();
 check(fixture.posts.at(-1).action==='reorder_category'&&fixture.posts.at(-1).presetIds[0]==='enchant_1'&&fixture.catalog.presets[10].id==='enchant_10','save exact order scope');
 check([...presets.options].slice(1,4).map(x=>x.value).join(',')==='enchant_1,enchant_2,enchant_0','picker uses saved order');
 set(filter,'fxcat_0001','change');check(presets.options.length===11,'category scope');set(search,'Preset 3');check(presets.options.length===2,'search scoped');
 button('+ Category').click();set(byLabel('Category name'),'Green');button('Save category').click();await tick();
 check(filter.value==='fxcat_0002'&&byLabel('Preset category').value==='fxcat_0002','new category defaults');
 byLabel('Spiral Enabled').click();set(byLabel('Spiral Cube count'),'7');
 set(byLabel('Spiral Color'),'#aa4488');
 check(!byLabel('Spiral Match flame color').checked,'spiral manual color disables sync');
 set(byLabel('Preset name'),'Green spark');button('+ Color').click();set(byLabel('Flame palette color 2'),'#44dd88');set(byLabel('Flame color mode'),'queue','change');await tick();
 check(document.querySelector('input[name="flameBlink"]').checked&&document.querySelector('input[name="flameBlink"]').disabled,'queue auto blink');
 button('Save preset').click();await tick();
 check(fixture.posts.at(-1).settings.flameColorMode==='queue'&&fixture.posts.at(-1).settings.flamePalette[1]==='#44dd88'&&!fixture.posts.at(-1).settings.flameBlink,'palette persists without changing manual blink');
 check(fixture.posts.at(-1).settings.spiral===true&&fixture.posts.at(-1).settings.spiralCount===7&&fixture.posts.at(-1).settings.spiralColor==='#aa4488'&&!fixture.posts.at(-1).settings.spiralColorAuto,'spiral preset persisted');

 set(byLabel('Flame color mode'),'replace','change');check(!document.querySelector('input[name="flameBlink"]').checked&&!document.querySelector('input[name="flameBlink"]').disabled,'mode switch preserves manual blink');
 button('Save preset').click();await tick();
 check(fixture.posts.at(-1).categoryId==='fxcat_0002'&&fixture.catalog.presets.length===111,'save category');
 button('Rename').click();set(byLabel('Category name'),'Forest');button('Save category').click();await tick();check(filter.selectedOptions[0].textContent==='Forest (1)','rename count');
 button('Delete category').click();await tick();check(fixture.catalog.presets.length===111&&fixture.catalog.presets.at(-1).categoryId===null&&filter.value==='','delete preserves preset');
 set(filter,'fxcat_0001','change');set(presets,'enchant_3','change');set(byLabel('Preset category'),'','change');button('Save preset').click();await tick();
 check(fixture.posts.at(-1).id==='enchant_3'&&fixture.posts.at(-1).categoryId===''&&filter.value==='','move preserves identity');
 document.querySelector('#result').textContent='PASS: 110 presets, category search/CRUD/move, scoped drag reorder + cancel, palette/Queue preserved';
};
const directory=mkdtempSync(join(tmpdir(),'eyesland-fx-categories-ui-'));
try{const file=join(directory,'test.html');writeFileSync(file,'<!doctype html><meta charset="utf-8"><style>'+read('system/control-center/static/mechanics.css')+'</style><div id="host"></div><output id="result">PENDING</output><script>('+setup.toString()+')('+JSON.stringify(schema)+')</script><script>'+read('system/control-center/static/mechanics-enchant-order.js').replaceAll('</script','<\\/script')+'</script><script>'+read('system/control-center/static/mechanics-enchant.js').replaceAll('</script','<\\/script')+'</script><script>('+exercise.toString()+')().catch(e=>{document.querySelector("#result").textContent="FAIL: "+e.message})</script>');
const result=spawnSync(browser,['--headless','--disable-gpu','--disable-background-networking','--no-first-run','--disable-extensions','--no-default-browser-check','--no-sandbox','--virtual-time-budget=7000','--user-data-dir='+join(directory,'profile'),'--dump-dom',pathToFileURL(file).href],{encoding:'utf8',windowsHide:true,timeout:20000,maxBuffer:4*1024*1024});if(result.error)throw result.error;const text=result.stdout.match(/<output id="result">(.*?)<\/output>/s)?.[1];assert.equal(result.status,0,result.stderr);assert.ok(text?.startsWith('PASS:'),text??result.stderr);console.log(text)}finally{const actual=resolve(directory),expected=resolve(tmpdir())+sep+'eyesland-fx-categories-ui-';if(actual.startsWith(expected))rmSync(actual,{recursive:true,force:true,maxRetries:3,retryDelay:100})}
