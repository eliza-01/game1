/* Central Atlas Registry view. Retirement and dependency checking live on server. */
(() => {
  const state = {families: [], active: null, busy: false, favoriteBusy: false, revision: null, revisionBusy: false};
  const favorites = window.game1AtlasFavorites;
  const node = id => document.getElementById(id);
  const variantLabel = v => `${v.atlas_key} · ${v.resolution} · ${v.published_id ? 'Image '+v.published_id : 'not published'}`;
  const available = () => state.families.flatMap(f => f.variants || []);
  const names = v => [...new Set((v.consumers||[]).map(c => String(c.consumer_id||'').split(':')[0]).filter(Boolean))].sort();
  function draw() {
    const filter = (node('atlas-library-search').value || '').trim().toLowerCase();
    const variants = available().filter(v => !filter || `${v.atlas_key} ${v.filename} ${v.resolution} ${names(v).join(' ')}`.toLowerCase().includes(filter))
      .sort((a,b)=>favorites.compare(a,b)||String(a.atlas_key).localeCompare(String(b.atlas_key))||Number(b.width)*Number(b.height)-Number(a.width)*Number(a.height));
    node('atlas-library-count').textContent = String(available().length);
    node('atlas-library-list').innerHTML = variants.map(v => `<div class="atlas-library-row"><button type="button" class="atlas-library-item" data-atlas-open="${v.id}">
      <span><strong>${esc(v.filename)}</strong><small>${esc(v.resolution)} · ${esc(v.atlas_key)}</small>
        <small class="atlas-library-models">${names(v).length ? `Used by: ${names(v).map(esc).join(' · ')}` : 'No registered models use this variant'}</small></span>
      <span class="atlas-library-id">${v.published_id ? 'Image '+esc(v.published_id) : 'Local only'}</span>
      <span>${v.current ? 'Published' : (v.replacementPending ? 'Changed source' : 'Pending')}</span>
    </button><button type="button" data-atlas-revisions="${Number(v.id)}" ${v.published_id?'':'disabled'}>Versions</button><button type="button" class="atlas-library-star ${favorites.favorite(v)?'is-favorite':''}" data-atlas-favorite="${Number(v.id)}" aria-pressed="${favorites.favorite(v)}" aria-label="${favorites.favorite(v)?'Remove favorite':'Add favorite'} · ${esc(v.filename)}" title="${favorites.favorite(v)?'Remove from favorites':'Add to favorites'}" ${state.favoriteBusy?'disabled':''}>${favorites.favorite(v)?'★':'☆'}</button></div>`).join('') || '<p class="muted">No atlases match the search.</p>';
    node('atlas-library-list').querySelectorAll('[data-atlas-open]').forEach(button => {
      button.onclick = () => openAtlas(Number(button.dataset.atlasOpen));
    });
    node('atlas-library-list').querySelectorAll('[data-atlas-revisions]').forEach(button => {button.onclick=()=>openRevisions(Number(button.dataset.atlasRevisions));});
    node('atlas-library-list').querySelectorAll('[data-atlas-favorite]').forEach(button => {
      button.onclick = () => toggleFavorite(Number(button.dataset.atlasFavorite));
    });
  }
  function modalFavorite(){
    const button=node('atlas-library-favorite');
    const v=state.active?.variant;
    button.hidden=!v;
    if(!v)return;
    const on=favorites.favorite(v);
    button.textContent=on?'★ Избранное':'☆ В избранное';
    button.setAttribute('aria-pressed',String(on));
    button.disabled=state.favoriteBusy;
  }
  async function toggleFavorite(id){
    if(state.favoriteBusy)return;
    const variant=available().find(v=>Number(v.id)===Number(id));
    if(!variant)return;
    state.favoriteBusy=true;
    draw();modalFavorite();
    try{
      const result=await request(`/api/texture-atlases/variants/${id}/favorite`,{
        method:'POST',headers:{'Content-Type':'application/json'},
        body:JSON.stringify({favorite:!favorites.favorite(variant)}),
      });
      favorites.update(id,result.variant.favorite);
      if(Number(state.active?.variant?.id)===id)state.active.variant.favorite=result.variant.favorite;
      await load();
      modalFavorite();
    }catch(error){node('atlas-library-status').textContent=error.message;toast(error.message,true);}
    finally{state.favoriteBusy=false;draw();modalFavorite();}
  }
  async function load() {
    try {
      node('atlas-library-status').textContent = 'Loading atlases…';
      const data = await request('/api/texture-atlases');
      state.families = data.families || [];
      draw();
      node('atlas-library-status').textContent = '';
    } catch (error) {
      node('atlas-library-status').textContent = error.message;
    }
  }
  function updateControls() {
    const plan = state.active;
    if (!plan) return;
    const automatic = node('atlas-library-auto').checked;
    const selector = node('atlas-library-replacement');
    if (automatic && plan.suggestedReplacementId) selector.value = String(plan.suggestedReplacementId);
    selector.disabled = automatic || state.busy;
    const target = Number(selector.value || 0);
    node('atlas-library-retire').disabled = state.busy || !node('atlas-library-confirm').checked ||
      ((plan.consumers.length > 0 || automatic) && !target);
  }
  async function openAtlas(id) {
    state.busy = true;
    node('atlas-library-dialog-status').textContent = '';
    try {
      const plan = await request(`/api/texture-atlases/variants/${id}/retirement`);
      state.active = plan;
      const v = plan.variant;
      node('atlas-library-dialog-title').textContent = `${v.atlas_key} · ${v.resolution}`;
      node('atlas-library-dialog-summary').textContent = `${v.filename} · ${v.published_id ? 'Image ID '+v.published_id : 'Unpublished'} · variant ${v.id}`;
      node('atlas-library-consumers').innerHTML = (plan.consumers || []).map(c =>
        `<li><strong>${esc(c.consumer_type)}</strong> · ${esc(c.consumer_id)} <small>binding revision ${Number(c.revision)}</small></li>`
      ).join('') || '<li>Not used by any registered consumer.</li>';
      node('atlas-library-replacement').innerHTML = '<option value="">Choose published replacement</option>' +
        favorites.ordered(plan.candidates || []).map(v => `<option value="${v.id}">${esc(favorites.star(v)+variantLabel(v))}</option>`).join('');
      node('atlas-library-auto').checked = false;
      node('atlas-library-auto').disabled = !plan.suggestedReplacementId;
      // Select the same-model atlas family first; never silently propose a foreign texture.
      node('atlas-library-replacement').value = plan.suggestedReplacementId ? String(plan.suggestedReplacementId) : '';
      const suggestion = plan.candidates.find(v => v.id === plan.suggestedReplacementId);
      node('atlas-library-recommendation').textContent = suggestion
        ? `Closest quality in same atlas family: ${variantLabel(suggestion)}`
        : 'No alternate published resolution in this atlas family. Select a replacement manually.';
      node('atlas-library-confirm').checked = false;
      state.busy = false;
      updateControls();modalFavorite();
      node('atlas-library-dialog').showModal();
    } catch (error) { state.active = null; state.busy = false; toast(error.message, true); }
  }
  async function retire() {
    if (!state.active || state.busy || node('atlas-library-retire').disabled) return;
    const plan = state.active;
    const automatic = node('atlas-library-auto').checked;
    const selected = Number(node('atlas-library-replacement').value || 0);
    state.busy = true; updateControls();
    node('atlas-library-dialog-status').textContent = 'Updating bindings and retaining history…';
    try {
      const result = await request(`/api/texture-atlases/variants/${plan.variant.id}/retire`, {
        method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({
          token:plan.token,autoClosest:automatic,replacementVariantId:automatic || !selected ? null : selected,
        }),
      });
      node('atlas-library-dialog').close();
      state.active = null;
      await load();
      const warnings = result.exportWarnings || [];
      toast(warnings.length
        ? `Atlas archived; ${result.consumersRebound} bindings moved. Manifest export needs attention: ${warnings.join('; ')}`
        : `Atlas deleted from active library · ${result.consumersRebound} bindings moved · Studio Sync required for affected consumers`, Boolean(warnings.length));
    } catch (error) { node('atlas-library-dialog-status').textContent = error.message; toast(error.message, true); }
    finally { state.busy = false; updateControls(); }
  }
  const rev = key => node('atlas-revision-'+key);
  const revPost = (id, action, data) => request(`/api/texture-atlases/variants/${id}/${action}`, {
    method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify(data),
  });
  function revControls(){
    const r=state.revision;
    rev('apply').disabled=state.revisionBusy||!r?.valid||!rev('confirm').checked;
    rev('apply').textContent=r?.publicationId?'Restore Image ID':'Publish & replace';
    rev('choose').disabled=state.revisionBusy||!r||Boolean(r.baseBlocked);
    rev('close').disabled=state.revisionBusy;
    rev('history').querySelectorAll('button').forEach(b=>b.disabled=state.revisionBusy||b.dataset.available!=='true'||Boolean(r?.baseBlocked));
  }
  function showPreview(img, source){img.hidden=!source;if(source)img.src=source;else img.removeAttribute('src');}
  function renderRevision(r, baseBlocked){
    state.revision={...r,baseBlocked};
    const v=r.variant;
    rev('title').textContent=v.filename;
    rev('summary').textContent=`${v.resolution} · Current Image ID ${v.published_id||'—'}`;
    rev('old-label').textContent=`Current · ${v.resolution}`;
    rev('new-label').textContent=r.newResolution?`Candidate · ${r.newResolution}`:'Candidate';
    showPreview(rev('old'),r.oldPreview);showPreview(rev('new'),r.newPreview);
    rev('warning').textContent=(r.blockers||[]).join(' ') || `${r.consumers.length} active references will change. Same dimensions do not guarantee identical UV layout.`;
    rev('consumer-title').textContent=`Affected references · ${r.consumers.length} active / ${r.attachedConsumers.length} optional`;
    rev('consumers').innerHTML=[...r.consumers,...r.attachedConsumers.map(c=>({...c,optional:true}))].map(c=>
      `<li><strong>${esc(c.consumer_type)}</strong> · ${esc(c.consumer_id)} ${c.optional?'<small>optional variant</small>':''}</li>`).join('')||'<li>No registered consumers.</li>';
    rev('history').innerHTML=r.history.map(h=>`<div class="atlas-revision-row"><span><strong>Image ${esc(h.image_asset_id)}</strong><small>${h.published_at?esc(new Date(h.published_at*1000).toLocaleString()):'Imported'} · ${esc(h.operation_path.startsWith('restore:')?'Restore':h.operation_path.startsWith('indexed:')?'Indexed':'Publication')}</small></span><span>${h.active?'Current':h.available?'Archived':'Source unavailable / rejected'}</span><button type="button" data-publication="${Number(h.id)}" data-available="${!h.active&&h.available&&h.id>0}">Compare / restore</button></div>`).join('')||'<p class="hint">No publication history.</p>';
    rev('history').querySelectorAll('[data-publication]').forEach(b=>b.onclick=()=>previewRevision({publicationId:Number(b.dataset.publication)}));
    rev('confirm').checked=false;revControls();
  }
  async function openRevisions(id){
    if(state.revisionBusy)return;
    state.revisionBusy=true;
    try{
      const r=await request(`/api/texture-atlases/variants/${id}/revisions`);
      renderRevision(r,r.blockers.length>0);rev('status').textContent='';rev('dialog').showModal();
    }catch(error){toast(error.message,true);}
    finally{state.revisionBusy=false;revControls();}
  }
  async function previewRevision(data){
    const r=state.revision;if(!r||state.revisionBusy||r.baseBlocked)return;
    state.revisionBusy=true;state.revision.valid=false;rev('confirm').checked=false;revControls();
    try{renderRevision(await revPost(r.variant.id,'revision-preview',data),false);rev('status').textContent='';}
    catch(error){rev('status').textContent=error.message;showPreview(rev('new'),'');}
    finally{state.revisionBusy=false;revControls();}
  }
  rev('choose').onclick=async()=>{
    if(state.revisionBusy)return;
    const r=state.revision;state.revisionBusy=true;revControls();
    let chosen;
    try{chosen=await window.game1AtlasWorkflow.chooseImage('/api/files/choose-location-asset-texture');}
    catch(error){rev('status').textContent=error.message;}
    finally{state.revisionBusy=false;revControls();}
    if(chosen?.path&&state.revision===r)await previewRevision({sourcePath:chosen.path});
  };
  rev('confirm').onchange=revControls;
  rev('close').onclick=()=>rev('dialog').close();
  rev('dialog').addEventListener('cancel',e=>{if(state.revisionBusy)e.preventDefault();});
  rev('dialog').addEventListener('close',()=>{state.revision=null;});
  rev('apply').onclick=async()=>{
    if(rev('apply').disabled)return;
    const r=state.revision;state.revisionBusy=true;revControls();
    rev('status').textContent=r.publicationId?'Restoring historical Image ID…':'Publishing new Image ID…';
    try{
      const result=await revPost(r.variant.id,'revision-commit',{sourcePath:r.sourcePath,publicationId:r.publicationId,token:r.token,approveReplacement:true});
      state.revision.valid=false;
      const message=`Image ${result.variant.published_id} active. Explicit Studio Sync required. ${(result.exportWarnings||[]).join('; ')}`;
      rev('status').textContent=message;
      toast(message,Boolean(result.exportWarnings?.length));
      await load();
      const fresh=await request(`/api/texture-atlases/variants/${r.variant.id}/revisions`);
      renderRevision(fresh,fresh.blockers.length>0);
    }catch(error){state.revision.valid=false;rev('status').textContent=error.message;}
    finally{state.revisionBusy=false;revControls();}
  };
  node('atlas-library-refresh').onclick = load;
  node('atlas-library-search').oninput = draw;
  node('atlas-library-close').onclick = () => node('atlas-library-dialog').close();
  node('atlas-library-favorite').onclick = () => {if(state.active)toggleFavorite(Number(state.active.variant.id));};
  node('atlas-library-auto').onchange = updateControls;
  node('atlas-library-replacement').onchange = updateControls;
  node('atlas-library-confirm').onchange = updateControls;
  node('atlas-library-retire').onclick = retire;
  node('atlas-library-dialog').addEventListener('close', () => { state.active = null; });
  window.game1AtlasLibraryLoad = load;
  load();
})();
