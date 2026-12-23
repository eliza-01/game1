// Real Asset Manager source and DOM; requests are isolated, with no live I/O.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {existsSync,mkdtempSync,readFileSync,rmSync,writeFileSync} from "node:fs";
import {tmpdir} from "node:os";
import {join,resolve,sep} from "node:path";
import {pathToFileURL} from "node:url";
const base=new URL("../../system/control-center/static/",import.meta.url);
const read=name=>readFileSync(new URL(name,base),"utf8");
const browser=[process.env.GAME1_CHROMIUM,
 process.env.ProgramFiles&&join(process.env.ProgramFiles,"Google","Chrome","Application","chrome.exe"),
 process.env["ProgramFiles(x86)"]&&join(process.env["ProgramFiles(x86)"],"Microsoft","Edge","Application","msedge.exe"),
 "/usr/bin/chromium","/usr/bin/google-chrome"].find(path=>path&&existsSync(path));
if(!browser){console.log("NOT RUN: set GAME1_CHROMIUM to a Chromium executable.");process.exit(0);}
const html=read("index.html");
const section=(first,next)=>html.slice(html.indexOf('<div id="'+first+'"'),html.indexOf('<div id="'+next+'"'));
const views=section("weapon-rail","npc-rail")+section("weapons-view","location-assets-view");
assert.ok(views.includes("weapon-item-choice")&&!views.includes("weapon-rows"));
const setup=()=>{
 window.$=id=>document.getElementById(id);
 window.esc=value=>String(value??"").replaceAll("&","&amp;").replaceAll("<","&lt;").replaceAll('"',"&quot;");
 window.toast=(message,err)=>{if(err)window.lastToast=message;};
 window.confirm=()=>true;
 window.game1WeaponAtlasPicker={refresh:async()=>{},render:id=>{$(id).append("Shared Atlas Registry");}};
 const current=(slug,name,type,id)=>({slug,name_en:name,weapon_type:type,model_asset_id:String(id),
  model_sha256:slug,model_published_sha256:slug,moderation_state:"Approved",status:"PUBLISHED"});
 window.fixture={
  models:[current("old_blade","Old Blade","sword",101),current("shared_blade","Shared Blade","sword",202),
   {slug:"pending_model",name_en:"Pending",weapon_type:"axe",model_asset_id:"303",model_sha256:"v2",model_published_sha256:"v1",moderation_state:"Approved",status:"CHANGED"}],
  items:[
   {id:39,sku:"TOOL-000039",slug:"axe",name:"Axe",kind:"tool",modelSlug:"shared_blade",balanceId:"weapon_035",balance:{type:"axe"},iconKey:"axe"},
   {id:41,sku:"TOOL-000041",slug:"pickaxe",name:"Kirill Pickaxe",kind:"tool",modelSlug:"",publishedModelSlug:"old_blade",publishedRevision:1,draftRevision:2,balanceId:"weapon_035",balance:{type:"axe"},iconKey:"pick"},
   {id:40,sku:"TOOL-000040",slug:"shovel",name:"Shovel",kind:"tool",modelSlug:"",balanceId:"",iconKey:"shovel"},
   {id:11,sku:"WPN-000011",slug:"blade",name:"Sword",kind:"weapon",modelSlug:"old_blade",balanceId:"weapon_001",balance:{type:"sword"}},
   {id:1,sku:"MAT-01",slug:"wood",name:"Wood",kind:"material"},{id:12,sku:"WPN-000012",slug:"retired",name:"Retired",kind:"weapon",retired:true}],
  revision:17,post:[],fail:false,exportFails:false,warning:"",file:"E:/fixture/new_pick.fbx",picker:null,
 };
 const f=fixture;
 const ids=()=>f.models.filter(row=>row.model_asset_id&&row.model_sha256===row.model_published_sha256&&row.moderation_state==="Approved").map(row=>row.slug);
 const items=(extra={})=>structuredClone({revision:f.revision,items:f.items,options:{assignableModels:ids(),runtimeCatalogVersion:2,runtimeProjectionReady:!f.warning},...extra});
 window.request=async(url,opt)=>{
   const method=opt?.method||"GET", payload=opt?.body?JSON.parse(opt.body):undefined;
   if(method!=="GET")f.post.push({url,payload});
   if(url==="/api/items"&&method==="GET")return items();
   if(url==="/api/items/model"&&method==="POST"){
      if(payload.revision!==f.revision||f.fail)throw Error("Stale Items revision");
      if(JSON.stringify(Object.keys(payload).sort())!==JSON.stringify(["id","modelSlug","revision"]))throw Error("Non-model fields sent");
      if(!ids().includes(payload.modelSlug))throw Error("Unapproved model sent");
      const item=f.items.find(row=>row.id===payload.id);
      if(item.modelSlug!==payload.modelSlug){item.modelSlug=payload.modelSlug;f.revision++;}
      f.warning=f.exportFails?"Projection is waiting":"";
      return items({savedId:item.id,exportWarning:f.warning});
   }
   if(url==="/api/weapons"&&method==="GET")return structuredClone({items:f.models,options:{weaponTypes:["sword","axe"],modelTypes:["sword","axe","fishing_rod"]},
     activeWeaponSlug:"old_blade",summary:{registered:f.models.length,published:2},publication:{configured:true}});
   if(url==="/api/files/choose-weapon-model")return f.picker?new Promise(resolve=>{f.finishPicker=resolve;}):{path:f.file};
   if(url==="/api/files/choose-weapon-textures")return {paths:["E:/fixture/old.png"]};
   if(url==="/api/weapons"&&method==="POST"){
     if(f.models.some(row=>row.slug===payload.slug))throw Error("Unexpected replacement");
     f.models.push({slug:payload.slug,name_en:payload.nameEn,weapon_type:payload.weaponType,model_sha256:payload.slug,status:"DRAFT"});
     return {slug:payload.slug};
   }
   if(url.endsWith("/publish")){
     Object.assign(f.models.find(row=>row.slug==="new_pick"),current("new_pick","New Pick","axe",444));
     return {model_asset_id:"444"};
   }
   if(url.endsWith("/sync"))return {studio:{destination:"fixture"}};
   if(url==="/api/arrows"&&method==="GET")return {items:[]};
   throw Error("Unexpected route "+method+" "+url);
 };
};
const exercise=async()=>{
 const assert=(cond,message)=>{if(!cond)throw Error(message);};
 const tick=()=>new Promise(resolve=>setTimeout(resolve,25));
 const choose=(id,value)=>{const el=$(id);el.value=value;el.dispatchEvent(new Event("change"));};
 const filter=value=>{const s=$("weapon-item-search");s.value=value;s.dispatchEvent(new Event("input"));};
 const bind=$("bind-weapon-model"), pick=$("weapon-item-choice"), model=$("weapon-model-choice");
 const status=$("weapon-binding-status"), current=$("weapon-current-model");
 const writes=()=>fixture.post.filter(row=>row.url==="/api/items/model");
 $("weapons-view").hidden=false;
 await window.game1WeaponsLoad();
 assert($("weapon-binding-details").hidden&&!$("weapon-advanced").open&&!$("weapon-model-library").open,"item-first initial layout");
 assert(!document.getElementById("weapon-rows")&&pick.options.length===5&&fixture.post.length===0,"single equipment picker, read-only load");
 $("weapon-advanced").open=true;
 assert($("weapon-publication-state").textContent.includes("Open Cloud")&&Number($("weapon-metric-published").textContent)===2,"independent publication status and counts retained");
 assert(!$("weapon-startup-model")&&!$("activate-weapon")&&!$("clear-active-weapon")&&!$("weapon-runtime-state")&&
   !/startup|unarmed fallback/i.test($("weapon-advanced").innerText),"no legacy startup controls even with saved active slug");
 $("weapon-advanced").open=false;
 filter("000041");assert(pick.options.length===2&&pick.options[1].value==="41","SKU lookup");
 choose("weapon-item-choice","41");
 assert(current.textContent==="No model bound"&&$("weapon-current-balance").textContent.includes("weapon_035")&&!model.value,"actual registered draft before older approval");
 assert($("weapon-binding-projection").textContent.includes("old_blade"),"historical mirror disclosed");
 choose("weapon-model-choice","pending_model");
 assert(bind.disabled&&$("weapon-model-choice-status").textContent.includes("FBX revision"),"unpublished revision disabled with reason");
 $("manage-weapon-model").click();let dlg=$("weapon-asset-edit-dialog");
 assert(dlg.open&&dlg.querySelector('[data-ww-action="publish"]')&&!dlg.querySelector('[data-ww-action="startup"]'),"native model dialog preserved without duplicate startup");
 dlg.close();await tick();
 choose("weapon-model-choice","shared_blade");
 assert(!bind.disabled&&$("weapon-model-choice-status").textContent.includes("1 other catalog item")&&writes().length===0,"different model type and shared use allowed without automatic binding");
 $("manage-weapon-model").click();assert(dlg.textContent.includes("affects its consumers"),"global model edit impact explained");
 dlg.querySelector('[data-ww-tab="identity"]').click();
 assert(dlg.querySelector('[data-ww-action="delete"]').disabled,"shared registered model cannot be deleted here");
 dlg.close();await tick();
 fixture.fail=true;bind.click();await tick();
 assert(bind.disabled&&status.textContent.includes("Stale Items revision")&&current.textContent==="No model bound"&&writes().length===1,"stale revision asks for refresh; no overwrite");
 fixture.fail=false;$("refresh-weapons").click();await tick();
 assert(model.value==="shared_blade"&&!bind.disabled&&writes().length===1,"refresh preserves explicit candidate but no retry");
 fixture.exportFails=true;bind.click();await tick();
 assert(current.textContent.includes("Shared Blade")&&status.textContent.includes("Projection is waiting")&&bind.textContent==="Retry Runtime export","confirm registered binding but not broken runtime projection");
 assert(fixture.items.find(row=>row.id===41).balanceId==="weapon_035"&&fixture.items.find(row=>row.id===41).iconKey==="pick"&&fixture.items.find(row=>row.id===39).modelSlug==="shared_blade","all non-model fields and sibling unchanged");
 fixture.exportFails=false;bind.click();await tick();
 assert(bind.disabled&&status.textContent.includes("Model bound")&&fixture.revision===18,"same approved model retry re-exports without revision");
 filter("");
 $("new-weapon").click();assert($("weapon-register-disclosure").open&&$("weapon-registration-target").textContent.includes("TOOL-000041"),"registration belongs to the selected item");
 fixture.picker=true;$("choose-weapon-model").click();
 choose("weapon-item-choice","40");fixture.finishPicker({path:"E:/fixture/stale_pick.fbx"});
 await tick();fixture.picker=null;
 assert($("weapon-register-disclosure").hidden&&!model.value&&$("weapon-current-balance").textContent.includes("No balance"),"late native picker cannot alter another item");
 $("new-weapon").click();$("choose-weapon-model").click();$("choose-weapon-textures").click();await tick();
 $("choose-weapon-textures").click();await tick();
 assert($("weapon-slug").value==="new_pick"&&!$("register-weapon").disabled,"existing FBX chooser and create-only name defaults");
 const before=writes().length;$("register-weapon").click();await tick();
 assert(model.value==="new_pick"&&bind.disabled&&writes().length===before&&current.textContent==="No model bound","registration offers model but does not bind or publish");
 assert(fixture.post.some(row=>row.url==="/api/weapons"&&row.payload.modelSourcePath==="E:/fixture/new_pick.fbx"&&row.payload.texturePaths[0].endsWith("old.png")),"existing texture/FBX registration contract");
 $("manage-weapon-model").click();dlg=$("weapon-asset-edit-dialog");
 dlg.querySelector('[data-ww-tab="atlas"]').click();await tick();
 assert(dlg.textContent.includes("Shared Atlas Registry"),"existing atlas owner opens");
 dlg.querySelector('[data-ww-tab="model"]').click();dlg.querySelector('[data-ww-action="publish"]').click();await tick();
 assert(model.value==="new_pick"&&!bind.disabled&&writes().length===before,"explicit publication enables choice; no auto binding");
 dlg.querySelector('[data-ww-action="sync"]').click();await tick();dlg.close();await tick();
 bind.click();await tick();
 assert(fixture.items.find(row=>row.id===40).modelSlug==="new_pick"&&fixture.items.find(row=>row.id===40).balanceId===""&&fixture.revision===19,"model alone binds to a material-free draft weapon/tool item");
 fixture.items.push({id:63,sku:"TOOL-000004",slug:"rod",name:"Fishing Rod",kind:"tool",modelSlug:"",balanceId:"tool_fishing_rod_newbie",balance:{type:"fishing_rod"}});
 fixture.file="E:/fixture/rod.fbx";
 await window.game1WeaponsLoad();choose("weapon-item-choice","63");$("new-weapon").click();
 assert($("weapon-type").value==="fishing_rod","rod model type selected from the noncombat item profile");
 $("choose-weapon-model").click();await tick();$("register-weapon").click();await tick();
 assert(fixture.post.some(row=>row.url==="/api/weapons"&&row.payload.slug==="rod"&&row.payload.weaponType==="fishing_rod"),"rod registration submits model type");
 assert(fixture.items.find(row=>row.id===63).modelSlug===""&&bind.disabled,"rod registration does not bind or publish");
 $("manage-weapon-model").click();dlg.querySelector('[data-ww-tab="identity"]').click();
 assert(dlg.querySelector('[data-ww-type]').value==="fishing_rod","rod type retained in Manage model");dlg.close();await tick();
 const panel=$("weapon-binding-details").getBoundingClientRect();
 const box=$("weapon-model-choice").getBoundingClientRect();
 assert(box.width>0&&box.right<=panel.right+1&&bind.getBoundingClientRect().right<=panel.right+1,"compact narrow layout");
 assert(!fixture.post.some(row=>row.url.includes("/activate")||row.url.includes("/active/clear")||row.url==="/api/items"),"no startup/global or arbitrary item save");
 $("result").textContent="PASS: item-first picker; draft vs approval; shared/mismatched model; conflict refresh; export retry; FBX, atlas, publish and Sync; no automatic bind.";
};
const scripts=["asset-name-defaults.js","asset-workflow-dialog.js","weapon-item-model-binding.js","weapon-assets.js","weapon-workflow.js","arrow-assets.js"]
 .map(name=>"<script>"+read(name).replaceAll("</script","<\\/script")+"</script>").join("");
const directory=mkdtempSync(join(tmpdir(),"eyesland-item-model-ui-"));
try {
 const file=join(directory,"binding.html");
 writeFileSync(file,'<!doctype html><meta charset="utf-8"><style>[hidden]{display:none!important} body{width:374px;max-width:100%;margin:8px} *{box-sizing:border-box}'+
  read("asset-manager.css")+'</style>'+views+'<output id="result">PENDING</output><script>('+setup.toString()+')()</script>'+scripts+
  '<script>('+exercise.toString()+')().catch(error=>{$("result").textContent="FAIL: "+error.message+" | "+(window.lastToast||"");});</script>');
 const response=spawnSync(browser,["--headless","--disable-gpu","--disable-background-networking","--no-first-run",
  "--disable-extensions","--no-default-browser-check","--no-sandbox","--virtual-time-budget=7000","--window-size=390,850",
  "--user-data-dir="+join(directory,"profile"),"--dump-dom",pathToFileURL(file).href],
  {encoding:"utf8",windowsHide:true,timeout:20000,maxBuffer:4*1024*1024});
 if(response.error)throw response.error;
 const result=response.stdout.match(/<output id="result">(.*?)<\/output>/s)?.[1];
 assert.equal(response.status,0,response.stderr);
 assert.ok(result?.startsWith("PASS:"),result??response.stderr);
 console.log(result);
} finally {
 const actual=resolve(directory), expected=resolve(tmpdir())+sep+"eyesland-item-model-ui-";
 if(actual.startsWith(expected))rmSync(actual,{recursive:true,force:true,maxRetries:3,retryDelay:100});
}
