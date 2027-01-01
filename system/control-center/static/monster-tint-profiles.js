/* M791: authoring profiles and generated runtime recipe status.
   No browser-side pixel processor or cloud publication. */
(() => {
  const $id = id => document.getElementById(id);
  const rarityName = key => key[0].toUpperCase()+key.slice(1);
  const params = [['hue','Hue'],['sat','Saturation'],['val','Value'],['bright','Brightness'],['exposure','Exposure'],['contrast','Contrast'],['gamma','Gamma'],['red','Red'],['green','Green'],['blue','Blue'],['black','Black point'],['white','White point'],['opacity','Opacity'],['gray','Grayscale'],['sepia','Sepia'],['invert','Invert'],['poster','Posterize'],['threshold','Threshold']];
  let models=[], slug='', catalog=null, busy=false, error='', serial=0;
  const openDetails=new Set();
  let meshTier='common', meshOptions={};
  const meshDrafts=new Map();
  const html = value => String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const image = value => typeof value==='string' && /^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(value) ? value : '';
  const pairs = value => Object.entries(value||{});
  const api='/api/monster-evolution';
  const base=()=>catalog?.bases?.find(row=>row.baseMonsterId===slug);
  const profile=tier=>catalog?.items?.find(row=>row.baseMonsterId===slug&&row.tier===tier);
  const renderSample = (sample,slot,stale) => {
    const before=image(sample?.before), after=image(sample?.after);
    if(!before||!after)return '';
    return `<div class="mtp-preview" aria-label="Saved atlas preview"><figure><img src="${before}" alt="Source atlas ${html(slot)}"><figcaption>Source</figcaption></figure><figure><img src="${after}" alt="Processed atlas ${html(slot)}"><figcaption>Recipe${stale?' · old':''}</figcaption></figure></div>`;
  };
  function details(row, sources, shownId){
    const atlases=row.appearance?.atlases||{};
    const slots=[...new Set([...Object.keys(sources),...Object.keys(atlases)])].sort();
    const seen=new Set(shownId?[shownId]:[]);
    return slots.map(slot=>{
      const recipe=atlases[slot], source=sources[slot], stored=recipe?.source;
      const match=!!source&&!!stored&&String(source.assetId)===String(stored.assetId)&&source.sha256===stored.sha256&&source.revision===stored.revision;
      const id=String(stored?.assetId||'');
      const sample=row.previews?.[id];
      const sampleHtml=seen.has(id)?'':renderSample(sample,slot,!match||row.status==='REVIEW');
      seen.add(id);
      return `<div class="mtp-slot"><div class="mtp-slot-head"><strong>${html(slot)}</strong><span class="${match?'':'mtp-warn'}">${match?'Source matches':recipe?'Review source':'No recipe'}</span></div><small>Current Image ID: ${html(source?.assetId||'—')} · rev ${html(source?.revision??'—')}</small>${stored?`<small>Recipe source: ${html(stored.assetId)} · rev ${html(stored.revision)}</small>`:''}${sampleHtml}${recipe?`<dl class="mtp-params">${params.filter(([k])=>k in (recipe.parameters||{})).map(([k,label])=>`<div><dt>${label}</dt><dd>${html(typeof recipe.parameters[k]==='boolean'?(recipe.parameters[k]?'On':'Off'):recipe.parameters[k])}</dd></div>`).join('')}</dl>`:'<small>No processing recipe for this slot.</small>'}</div>`;
    }).join('');
  }
  function card(tier,sourceRow){
    const row=profile(tier), sources=sourceRow?.sources||{}, n=Object.keys(sources).length;
    const profiles=(sourceRow?.databaseProfiles||[]).filter(p=>p.rarity===tier);
    const assigned=profiles.length?'Database: '+profiles.map(p=>'Lv.'+p.level+' '+(p.nameEn||p.id)).join(', '):'Not assigned in Database';
    const count=Object.keys(row?.appearance?.atlases||{}).length;
    const review=!!row&&(!row.canEnable||row.status==='REVIEW');
    const disabled=busy||!row||(!row.enabled&&!row.canEnable);
    const state=!row?'Not configured':review?'Review required':`Saved · r${row.revision}`;
    const summary=!row?'No recipe saved':row.adjustedSlots==null?'Legacy recipe · inspect in Studio':row.adjustedSlots===0?'Neutral recipe · no pixel change':`${row.adjustedSlots}/${count} atlas slots adjusted`;
    const atlasEntries=pairs(row?.appearance?.atlases).sort(([a],[b])=>a.localeCompare(b));
    const first=atlasEntries.find(([,recipe])=>row?.previews?.[String(recipe.source?.assetId)]);
    const shownId=first?String(first[1].source.assetId):'';
    const sample=first?renderSample(row.previews[shownId],first[0],review):'';
    const key=slug+'|'+tier;
    const runtimeLabels={EXPORTED:'Exported · next Play / native not verified',SOURCE:'Source · neutral recipe',OFF:'Source · processing OFF',REVIEW:'Review required',PENDING_EXPORT:'Saved · export pending'};
    const runtimeLabel=row?runtimeLabels[row.runtimeState]||'Recipe saved · refresh agent':'No runtime recipe';
    return `<article class="mtp-card mtp-${tier}" data-rarity-tier="${tier}">
      <div class="mtp-card-head"><div><h4><span class="mtp-dot" aria-hidden="true"></span>${rarityName(tier)}</h4><small>${html(assigned)}</small></div><span class="mtp-state ${review?'mtp-warn':''}">${html(state)}</span></div>
      <label class="mtp-switch"><input type="checkbox" data-mtp-toggle="${tier}" ${row?.enabled?'checked':''} ${disabled?'disabled':''}><span>Atlas processing</span><strong>${row?.enabled?'ON':'OFF'}</strong></label>
      <div class="mtp-recipe"><b>${html(summary)}</b><small>${html(runtimeLabel)}</small><small>${row?`${count} saved / ${n} current source slots · ${row.previewCount||0} preview(s)`:'Select this profile in Studio and save a recipe.'}</small>${review?'<small class="mtp-warn">Saved recipe requires review; it is not runtime-ready.</small>':''}</div>
      ${sample?`<div class="mtp-preview-slot"><small>Atlas · ${html(first[0])}</small>${sample}</div>`:`<div class="mtp-preview-empty">${row?'No saved preview · re-save in Tint Lab':'No atlas processing saved'}</div>`}
      ${row?`<details data-mtp-details="${tier}" ${openDetails.has(key)?'open':''}><summary>Atlas slots &amp; parameters</summary>${details(row,sources,shownId)}</details>`:''}
    </article>`;
  }
  function atlasCard(tier,current){
    const entries=current?.rarityAtlases?.filter(x=>x.tier===tier)||[];
    const slots=pairs(current?.atlasNames||{});
    const ready=entries.filter(x=>x.ready).length;
    return `<article class="mtp-card" data-rarity-tier="${tier}"><div class="mtp-card-head"><h4><span class="mtp-dot"></span>${rarityName(tier)}</h4><span class="mtp-state">${ready?`${ready}/${slots.length} assigned`:'Base atlas'}</span></div>${slots.length?slots.map(([slot,name])=>{
      const a=entries.find(x=>x.slot===slot);
      return `<div class="mtp-slot"><b>${html(slot)}</b><small>${html(name)}_&lt;WxH&gt;_atlas_${html(tier)}.png</small>${a?`<small>${html(a.filename)}</small><small class="${a.ready?'':'mtp-warn'}">${a.ready?'Image #'+html(a.assetId):'Base atlas · '+(a.fresh?'publish required':'source changed')}</small><div class="mtp-atlas-actions">${!a.published&&a.fresh?`<button data-atlas-publish="${a.variantId}" ${busy?'disabled':''}>Publish</button>`:''}${a.replacementPending?'<small>Review replacement in Atlas Registry</small>':''}<button data-atlas-remove="${html(slot)}" data-atlas-tier="${tier}" ${busy?'disabled':''}>Unbind</button></div>`:'<small>Base atlas · no variant</small>'}</div>`;
    }).join(''):'<small>No active color atlas.</small>'}</article>`;
  }
  async function atlasAction(action,extra={}){
    const current=base(); if(!current||busy)return;
    const target=slug, token=++serial;busy=true;error='';render();
    try{
      await request(api+'/atlas/'+action,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({baseMonsterId:target,baseRevision:current.baseRevision,...extra})});
      if(token===serial&&target===slug)await refresh(target);
    }catch(e){if(token===serial)error=e.message;}
    finally{if(token===serial){busy=false;render();}}
  }
  async function chooseAtlas(){
    if(busy||!base())return;const target=slug;
    try{const selection=await request('/api/files/choose-monster-textures',{method:'POST'});if(slug===target&&selection.paths?.length)await atlasAction('import',{sourcePaths:selection.paths});}
    catch(e){error=e.message;render();}
  }
  function renderMesh(current,tiers){
    const panel=$id('monster-rarity-mesh');
    if(!panel)return;
    const row=models.find(x=>x.slug===slug);
    if(!row||!current||!tiers.length){panel.innerHTML='';return;}
    if(!tiers.includes(meshTier))meshTier=tiers[0];
    const key=slug+'|'+meshTier;
    const saved=current.meshProfiles?.[meshTier];
    if(!meshDrafts.has(key))meshDrafts.set(key,JSON.parse(JSON.stringify(saved?.meshAppearance||{})));
    const draft=meshDrafts.get(key);
    const count=Object.keys(draft).length;
    const old=saved?.meshAppearance||{};
    const dirty=()=>JSON.stringify(draft)!==JSON.stringify(old);
    panel.innerHTML=`<div class="mtp-mesh-head"><div><h4>Mesh appearance · per rarity</h4><small>Independent appearance · original rig preserved. Explicit settings take priority over Atlas / Tint; unconfigured meshes inherit the base appearance.</small></div><span class="mtp-state" data-rarity-tier="${meshTier}">${saved?.status==='REVIEW'?'Review / Sync required':Object.keys(old).length?'Saved · r'+saved.revision:'Base appearance'}</span></div>
      <div class="mtp-mesh-tabs" role="group" aria-label="Rarity">${tiers.map(t=>`<button type="button" data-mesh-tier="${t}" data-rarity-tier="${t}" aria-pressed="${t===meshTier}" ${busy?'disabled':''}>${rarityName(t)}${Object.keys(current.meshProfiles?.[t]?.meshAppearance||{}).length?' · ✓':''}</button>`).join('')}</div>
      <div id="mtp-mesh-editor" class="deco-fbx-report"></div>
      <div class="mtp-mesh-actions"><small id="mtp-mesh-dirty"></small><button type="button" id="mtp-mesh-reset" ${busy?'disabled':''}>Inherit base</button><button type="button" id="mtp-mesh-sync" ${busy||current.status!=="PUBLISHED"?"disabled":""}>Sync Studio</button><button type="button" class="primary" id="mtp-mesh-save" ${busy?'disabled':''}>Save ${rarityName(meshTier)} appearance</button></div>
      <small class="hint">No model or atlas publication. Alpha maps require Sync Studio after saving; Rojo Sync / restart Play. A merged distant LOD may keep its base appearance.</small>`;
    panel.querySelectorAll('[data-mesh-tier]').forEach(n=>n.onclick=()=>{meshTier=n.dataset.meshTier;renderMesh(current,tiers)});
    const changed=()=>{
      $id('mtp-mesh-dirty').textContent=dirty()?'Unsaved changes':Object.keys(draft).length+' mesh override(s)';
      $id('mtp-mesh-save').disabled=busy||(!dirty()&&saved?.status!=='REVIEW');
      $id('mtp-mesh-sync').disabled=busy||dirty()||current.status!=='PUBLISHED';
    };
    const filtered={...row,textures:(row.textures||[]).filter(t=>t.asset_id&&t.sha256&&t.sha256===t.published_sha256)};
    window.game1MonsterMeshAppearance?.render($id('mtp-mesh-editor'),filtered,meshOptions.materials||[],draft,[],false,changed,meshOptions.atlasCatalog||[],models,meshOptions.atlasCatalogError||'',{inheritLabel:'Base appearance',inheritedSettings:row.meshAppearance||{}});
    changed();
    $id('mtp-mesh-reset').onclick=()=>{meshDrafts.set(key,{});renderMesh(current,tiers)};
    $id('mtp-mesh-sync').onclick=()=>meshOptions.sync?.(slug);
    $id('mtp-mesh-save').onclick=async()=>{
      if(busy)return;const target=slug,tier=meshTier,token=++serial;
      busy=true;error='';render();
      try{
        await request(api+'/mesh',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({baseMonsterId:target,baseRevision:current.baseRevision,tier,expectedRevision:saved?.revision||0,meshAppearance:draft})});
        if(token===serial&&slug===target){meshDrafts.delete(key);await refresh(target)}
      }catch(e){if(token===serial)error=e.message;}
      finally{if(token===serial){busy=false;render();}}
    };
  }
  function render(){
    const select=$id('monster-tint-target'), host=$id('monster-tint-profiles'), info=$id('monster-tint-status'), sourceHost=$id('monster-tint-sources');
    if(!select||!host)return;
    select.innerHTML=models.length?models.map(row=>`<option value="${html(row.slug)}">${html(row.name_en)} · ${html(row.modelSlug||row.slug)}</option>`).join(''):'<option value="">No registered monsters</option>';
    select.value=slug; select.disabled=busy||!models.length;
    $id('monster-tint-refresh').disabled=busy||!slug;
    const current=base();
    const atlasMode=current?.appearanceMode==='atlas';
    const toggleMode=$id('monster-atlas-mode'),importButton=$id('monster-rarity-atlas-import');
    toggleMode.setAttribute('aria-checked',String(!atlasMode));toggleMode.disabled=busy||!current;
    importButton.hidden=!atlasMode;importButton.disabled=busy||!current||!Object.keys(current?.atlasNames||{}).length;
    const sources=pairs(current?.sources).sort(([a],[b])=>a.localeCompare(b));
    const items=catalog?.items||[];
    const tiers=Array.isArray(catalog?.profiles)?catalog.profiles.filter(key=>typeof key==="string"&&/^[a-z]+$/.test(key)):[];
    const active=items.filter(row=>row.enabled&&row.canEnable).length;
    $id('monster-tint-count').textContent=current&&tiers.length?`${active}/${tiers.length} processing ON · ${items.length}/${tiers.length} configured`:'—';
    info.classList.toggle('mtp-warn',!!error||!!(current&&current.status!=='PUBLISHED'));
    info.textContent=error||(busy?'Loading / saving profiles…':!slug?'Choose a registered monster.':!current?'No profile catalog loaded.':!tiers.length?'Refresh after updating the Control Center rarity catalog.':current.status!=='PUBLISHED'?'Base model or atlas is not currently published. Finish existing publication first.':!sources.length?'No active color atlas. Mesh appearance can use Material + Color or a registered atlas.':`Model #${current.modelAssetId} · ${sources.length} published color atlas slot(s) · Saved recipes export on change; Rojo Sync → restart Play. Native render acceptance pending.`);
    sourceHost.innerHTML=current&&sources.length?`<details><summary>Published source atlases · ${sources.length}</summary><div class="mtp-source-list">${sources.map(([slot,source])=>`<div><b>${html(slot)}</b><small>Image #${html(source.assetId)} · r${html(source.revision)}</small></div>`).join('')}</div></details>`:'';
    renderMesh(current,tiers);
    if(atlasMode){
      $id('monster-tint-count').textContent=`${(current.rarityAtlases||[]).filter(x=>x.ready).length} published atlas bindings`;
      if(!error&&!busy)info.textContent='Atlas mode · published rarity atlases only. Missing variants use the original atlas. Rojo Sync → restart Play.';
      host.innerHTML=tiers.map(tier=>atlasCard(tier,current)).join('');
      host.querySelectorAll('[data-atlas-publish]').forEach(n=>n.onclick=()=>{if(window.confirm('Publish this rarity atlas to Roblox?'))atlasAction('publish',{variantIds:[Number(n.dataset.atlasPublish)]});});
      host.querySelectorAll('[data-atlas-remove]').forEach(n=>n.onclick=()=>atlasAction('remove',{slot:n.dataset.atlasRemove,tier:n.dataset.atlasTier}));
      return;
    }
    host.innerHTML=tiers.map(tier=>card(tier,current)).join('');
    host.querySelectorAll('[data-mtp-toggle]').forEach(node=>node.onchange=()=>toggle(node.dataset.mtpToggle,node.checked));
    host.querySelectorAll('[data-mtp-details]').forEach(node=>{const key=slug+'|'+node.dataset.mtpDetails;node.addEventListener('toggle',()=>{if(node.open)openDetails.add(key);else openDetails.delete(key)});});
  }
  async function refresh(next=slug){
    slug=next||''; const token=++serial;
    catalog=null; error=''; busy=!!slug; render();
    if(!slug)return;
    try{
      const data=await request(api+'?base='+encodeURIComponent(slug)+'&previews=1');
      if(token!==serial)return;
      catalog=data;
    }catch(e){if(token===serial)error=e.message;}
    finally{if(token===serial){busy=false;render();}}
  }
  async function toggle(tier,enabled){
    const row=profile(tier);
    if(busy||!row||(!row.canEnable&&enabled)){render();return;}
    const token=++serial, target=slug;
    busy=true;error='';render();
    try{
      const saved=await request(api+'/enabled',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({variantId:row.variantId,expectedRevision:row.revision,enabled})});
      if(token!==serial||target!==slug)return;
      catalog.items=catalog.items.map(item=>item.variantId===saved.variantId?{...saved,previews:item.previews}:item);
    }catch(e){if(token===serial)error=e.message+' · Refresh profiles and retry.';}
    finally{if(token===serial){busy=false;render();}}
  }
  const setModels=(rows,selected,options={})=>{
    meshOptions=options;meshDrafts.clear();
    models=[...(rows||[])].sort((a,b)=>String(a.name_en).localeCompare(String(b.name_en))||String(a.slug).localeCompare(String(b.slug)));
    const exists=value=>models.some(row=>row.slug===value);
    const next=exists(selected)?selected:exists(slug)?slug:(models.find(row=>row.status==='PUBLISHED')?.slug||models[0]?.slug||'');
    refresh(next);
  };
  const select=next=>{if(next&&models.some(row=>row.slug===next))refresh(next);};
  $id('monster-atlas-mode').onclick=()=>atlasAction('mode',{mode:base()?.appearanceMode==='atlas'?'tint':'atlas'});
  $id('monster-rarity-atlas-import').onclick=chooseAtlas;
  $id('monster-tint-target').onchange=event=>refresh(event.target.value);
  $id('monster-tint-refresh').onclick=()=>{for(const key of meshDrafts.keys())if(key.startsWith(slug+'|'))meshDrafts.delete(key);refresh()};
  $id('monster-tint-jump').onclick=()=>{$id('monster-tint-panel').scrollIntoView({block:'start',behavior:'smooth'});$id('monster-tint-target').focus({preventScroll:true});};
  window.game1MonsterTint={setModels,select,refresh};
  render();
})();
