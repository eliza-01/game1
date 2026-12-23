/* Model registry and registration. The item binding UI is separate. */
const weaponState={data:null,registration:null,listType:localStorage.getItem("game1.weapon.listType")||"all",loading:0};
function weaponSlugify(value){return String(value||"").toLowerCase().replace(/[^a-z0-9]+/g,"_").replace(/^_+|_+$/g,"").replace(/_+/g,"_").slice(0,64)}
function weaponModelTypes(){return weaponState.data?.options?.modelTypes||[];}
function weaponModels(){return weaponState.data?.items||[];}
function weaponRenderLibrary(){
  const all=weaponModels(), types=[...new Set([...weaponModelTypes(),...all.map(row=>row.weapon_type).filter(Boolean)])].sort();
  if(weaponState.listType!=="all"&&!types.includes(weaponState.listType))weaponState.listType="all";
  const filter=$("weapon-list-type");
  filter.replaceChildren(new Option("All model types","all"),...types.map(type=>new Option(type,type)));
  filter.value=weaponState.listType;
  const models=all.filter(row=>weaponState.listType==="all"||row.weapon_type===weaponState.listType)
    .sort((a,b)=>String(a.weapon_type).localeCompare(String(b.weapon_type))||String(a.name_en||a.slug).localeCompare(String(b.name_en||b.slug)));
  const tree=$("weapon-tree");tree.replaceChildren();
  for(const row of models){
    const button=document.createElement("button");
    button.type="button";
    button.innerHTML="<span>"+esc(row.name_en||row.slug)+"<small>"+esc(row.weapon_type)+"</small></span><small>"+esc(row.status)+"</small>";
    button.onclick=()=>window.game1WeaponWorkflow.open(row.slug,"model");tree.append(button);
  }
  if(!models.length)tree.innerHTML='<small class="muted">No models for this type.</small>';
  $("weapon-rail-count").textContent=models.length;
}
function weaponRenderRegistration(){
  const draft=weaponState.registration, busy=!!draft?.busy;
  const form=$("weapon-register-disclosure");
  form.hidden=!draft;
  $("picked-weapon-model").textContent=draft?.modelPath||"FBX not selected.";
  $("picked-weapon-textures").textContent=draft?.texturePaths.join(" · ")||"No legacy textures selected.";
  $("register-weapon").disabled=!draft||busy||!draft.modelPath||!$("weapon-slug").value||!weaponModelTypes().includes($("weapon-type").value);
  for(const id of ["weapon-name-en","weapon-name-ru","weapon-type","choose-weapon-model","choose-weapon-textures"])$(id).disabled=busy;
}
function weaponRegistrationStatus(text,error=false){
  const node=$("weapon-registration-status");node.textContent=text;node.classList.toggle("danger",error);
}
function weaponSyncSlug(){
  $("weapon-slug").value=weaponSlugify($("weapon-name-en").value);
  weaponRenderRegistration();
}
function weaponCancelRegistration(){
  weaponState.registration=null;
  $("weapon-register-disclosure").open=false;
  $("weapon-name-en").value="";$("weapon-name-ru").value="";$("weapon-slug").value="";
  weaponRegistrationStatus("");
  weaponRenderRegistration();
}
function weaponOpenRegistration(item){
  if(weaponState.registration?.itemId===item.id){$("weapon-register-disclosure").open=true;return;}
  weaponCancelRegistration();
  weaponState.registration={itemId:item.id,modelPath:"",texturePaths:[],busy:false};
  $("weapon-registration-target").textContent="For "+(item.sku||"#"+item.id)+" · "+(item.name||item.slug)+". Registration does not change this item.";
  const types=weaponModelTypes();
  $("weapon-type").value=types.includes(item.balance?.type)?item.balance.type:types[0]||"";
  $("weapon-register-disclosure").open=true;
  weaponRenderRegistration();
  $("choose-weapon-model").focus();
}
async function weaponPickFile(textures){
  const draft=weaponState.registration;
  if(!draft||draft.busy)return;
  draft.busy=true;weaponRenderRegistration();
  try{
    const path=textures?"/api/files/choose-weapon-textures":"/api/files/choose-weapon-model";
    const result=await request(path,{method:"POST"});
    if(weaponState.registration!==draft)return;
    if(textures){if(result.paths?.length)draft.texturePaths=result.paths;}
    else if(result.path){
      draft.modelPath=result.path;
      window.game1AssetNameDefaults.fillFromPath($("weapon-name-en"),result.path,weaponSyncSlug,true);
    }
  }catch(error){if(weaponState.registration===draft)weaponRegistrationStatus(error.message,true);}
  finally{draft.busy=false;if(weaponState.registration===draft)weaponRenderRegistration();}
}
async function weaponRegister(){
  const draft=weaponState.registration;
  const nameEn=$("weapon-name-en").value.trim(), slug=weaponSlugify(nameEn), weaponType=$("weapon-type").value;
  if(!draft||draft.busy||!slug||!draft.modelPath||!weaponModelTypes().includes(weaponType))return;
  if(weaponModels().some(row=>row.slug===slug)){weaponRegistrationStatus("This model slug already exists. Choose the existing model or give the new model another name.",true);return;}
  draft.busy=true;weaponRegistrationStatus("Registering model…");weaponRenderRegistration();
  try{
    const result=await request("/api/weapons",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({
      slug,nameEn,nameRu:$("weapon-name-ru").value.trim(),weaponType,modelSourcePath:draft.modelPath,texturePaths:draft.texturePaths})});
    if(result.slug!==slug)throw Error("Registration was not confirmed for the requested model.");
    await weaponLoad();
    if(weaponState.registration===draft){
      weaponCancelRegistration();
      if(!window.game1WeaponItemBinding.offerModel(draft.itemId,slug))toast("Model registered. Refresh to choose it; no item was changed.");
    } else toast("Model registered in the library; no item was changed.");
  }catch(error){if(weaponState.registration===draft)weaponRegistrationStatus(error.message,true);else toast(error.message,true);}
  finally{draft.busy=false;if(weaponState.registration===draft)weaponRenderRegistration();}
}
function weaponRenderAttackMovement(){const host=$('weapon-attack-movement-rules');if(!host)return;host.innerHTML='';const modes=weaponState.data?.options?.attackLocomotionModes||['Run','Walk'];for(const rule of weaponState.data?.attackMovement||[]){const row=document.createElement('div');row.className='weapon-attack-movement-row';row.innerHTML=`<strong>${esc(rule.weaponType)}</strong><label>animation set<input data-animation-set value="${esc(rule.animationSet||'')}"></label><label>legs<select data-mode>${modes.map(mode=>`<option value="${esc(mode)}"${mode===rule.locomotionMode?' selected':''}>${esc(mode)}</option>`).join('')}</select></label><label>movement · % RunSpeed<input data-percent type="number" min="0" max="200" step="1" value="${esc(Number(rule.runSpeedPercent??100).toFixed(2).replace(/\.00$/,''))}"></label><button data-save type="button">save</button>`;row.querySelector('[data-save]').onclick=()=>weaponSaveAttackMovement(rule.weaponType,row);host.appendChild(row)}if(!(weaponState.data?.attackMovement||[]).length)host.innerHTML='<span class="muted">no attack movement rules.</span>'}
async function weaponSaveAttackMovement(weaponType,row){try{const percent=Number(row.querySelector('[data-percent]').value);if(!Number.isFinite(percent)||percent<0||percent>200)throw Error('movement % must be between 0 and 200');weaponState.data=await request('/api/weapons/attack-movement',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({weaponType,animationSet:row.querySelector('[data-animation-set]').value.trim(),locomotionMode:row.querySelector('[data-mode]').value,runSpeedMultiplier:percent/100})});weaponState.data.publication=(await request('/api/weapons')).publication;weaponRenderAttackMovement();toast(`attack movement saved: ${weaponType}`)}catch(error){toast(error.message,true)}}

function weaponRenderPublication(){
  const pub=weaponState.data.publication||{}, node=$("weapon-publication-state");
  node.className=pub.configured?"publication-ready":"publication-missing";
  node.textContent=pub.configured?"Open Cloud: "+pub.creatorType+" "+pub.creatorId:"Open Cloud: not configured";
}
function weaponRender(){
  if(!weaponState.data)return;
  const type=$("weapon-type"), prior=type.value, types=weaponModelTypes();
  type.replaceChildren(...types.map(value=>new Option(value,value)));
  type.value=types.includes(prior)?prior:types[0]||"";
  $("weapon-metric-total").textContent=weaponState.data.summary?.registered||0;
  $("weapon-metric-published").textContent=weaponState.data.summary?.published||0;
  weaponRenderLibrary();weaponRenderPublication();weaponRenderRegistration();weaponRenderAttackMovement();
  window.game1WeaponItemBinding.setModels(weaponModels());
}
async function weaponLoad(){
  const token=++weaponState.loading;
  const items=window.game1WeaponItemBinding.loadCatalog();
  try{
    const data=await request("/api/weapons");
    if(token===weaponState.loading){weaponState.data=data;weaponRender();}
  }catch(error){if(token===weaponState.loading)toast(error.message,true);}
  await items;
}
window.game1WeaponRegistration=Object.freeze({open:weaponOpenRegistration,cancel:weaponCancelRegistration});
window.game1WeaponsLoad=weaponLoad;
window.game1WeaponMovementLoad=async()=>{try{weaponState.data=await request("/api/weapons");weaponRenderAttackMovement()}catch(e){toast(e.message,true)}};
$("weapon-name-en").oninput=weaponSyncSlug;
$("weapon-type").onchange=weaponRenderRegistration;
$("refresh-weapons").onclick=weaponLoad;
$("choose-weapon-model").onclick=()=>weaponPickFile(false);
$("choose-weapon-textures").onclick=()=>weaponPickFile(true);
$("register-weapon").onclick=weaponRegister;
$("clear-weapon-form").onclick=weaponCancelRegistration;
$("weapon-list-type").onchange=()=>{
  weaponState.listType=$("weapon-list-type").value;
  localStorage.setItem("game1.weapon.listType",weaponState.listType);weaponRenderLibrary();
};

// Explicit legacy weapon Image ID index: only shared metadata, never Cloud/Studio.
$('weapon-index-published').onclick=async()=>{
  if(!confirm('Index previously published weapon and arrow textures into the shared Atlas Registry? No images are uploaded and nothing is synchronized to Studio.'))return;
  const status=$('weapon-index-status');status.textContent='Checking historical Image IDs and source hashes · no Cloud / Studio…';
  try{const report=await request('/api/texture-atlases/index-existing-weapons',{method:'POST',
    headers:{'Content-Type':'application/json'},body:JSON.stringify({confirm:true})});
    await game1WeaponAtlasPicker.refresh();await weaponLoad();
    status.textContent=`Indexed ${report.indexed.length}, connected ${report.attached?.length||0}, selected ${report.selected?.length||0}, skipped ${report.skipped.length}. `+
      report.skipped.map(row=>`${row.key}: ${row.reason}`).join(' · ')+(report.exportWarnings?.length?` · Export warnings: ${report.exportWarnings.join(' / ')}`:'');
    toast('Existing published atlas identities indexed. Select via dots; Studio Sync is manual.');
  }catch(error){status.textContent=error.message;toast(error.message,true)}
};
