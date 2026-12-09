(()=>{
  'use strict';
  const $=id=>document.getElementById(id);
  const esc=value=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  // Use the shared Asset Manager notification surface (dismiss / replace, never timed).
  const view=$('locations-view');
  if(!view)return;

  view.innerHTML=`
    <div class="panel hero location-hero">
      <div><span class="eyebrow">volume zone registry · studio authoring</span><h2>zones</h2><p>Author map regions in Studio and keep them registered as project data.</p></div>
      <div class="metrics"><div><b id="location-count">0</b><span>registered</span></div><div><b id="location-synced">0</b><span>studio synced</span></div><div><b id="location-stale">0</b><span>stale / error</span></div></div>
    </div>
    <div class="location-workflow">
      <aside class="panel location-card location-sidebar">
        <div class="section-title"><div><span>volume zones</span><h3>registry</h3></div><span id="location-list-count">0</span></div>
        <p class="location-sidebar-intro">Saved gameplay regions. Select one to edit or capture selected Parts in Studio.</p>
        <div class="location-search-block">
          <label class="location-field location-search-field"><span>Search</span><input id="location-search" type="search" placeholder="Name or Zone ID"></label>
          <div class="location-toolbar"><button id="location-restore" type="button">restore markers</button><button id="location-validate" type="button">validate</button><button id="location-refresh" type="button">refresh</button></div>
        </div>
        <div class="location-list-header"><strong>Zones</strong><span>project registry</span></div>
        <div id="location-records" class="location-list"><div class="location-empty">No registered zones yet.</div></div>
        <details class="naming-guide location-manifest"><summary>registry paths</summary><div id="location-manifest-info" class="details"></div></details>
      </aside>
      <section class="panel location-card location-editor">
        <div class="section-title"><div><span>zone editor</span><h3>zone volumes</h3></div><span id="location-state" class="location-state draft">DRAFT</span></div>
        <p class="location-editor-intro">Select primitive Parts in Studio, capture their volumes, then save the zone. Remove temporary source Parts after successful Save.</p>

        <div class="location-editor-section">
          <div class="location-section-heading"><div><span>identity</span><strong>Zone details</strong></div><small>Name is editable. IDs are assigned by the authoring flow.</small></div>
          <div class="location-editor-grid">
            <label class="location-field location-field-name"><span>Zone name</span><input id="location-name" maxlength="80" placeholder="Starting Village"></label>
            <label class="location-field"><span>Zone ID</span><input id="location-id" readonly placeholder="Created on capture"></label>
            <label class="location-field"><span>Roblox Place ID</span><input id="location-place-id" type="number" readonly value="0"></label>
          </div>
        </div>

        <div class="location-editor-section">
          <div class="location-section-heading"><div><span>geometry</span><strong>Studio volumes</strong></div><small>Select 1–256 Parts in Studio Edit, then capture selection. Shapes, size and rotation are preserved.</small></div>
          <div id="location-geometry" class="location-geometry">
            <div class="location-geometry-summary"><div><strong id="location-geometry-title">volumes not set</strong><small id="location-geometry-hint">At least one Part is required.</small></div><span id="location-part-badge" class="location-part-badge">0 PARTS</span></div>
            <details><summary>volume geometry</summary><div id="location-parts" class="location-parts">—</div></details>
          </div>
        </div>

        <div class="location-action-zone">
          <div class="location-primary-actions"><button id="location-capture" class="primary" type="button">capture selection</button><button id="location-save" type="button">save zone</button></div>
          <div class="location-secondary-actions"><button id="location-select" type="button" disabled>select in Studio</button><button id="location-new" type="button">new zone</button><button id="location-delete" class="danger" type="button" disabled>delete</button></div>
        </div>
        <div id="location-operation" class="status-box location-operation"><strong>ready</strong><span>Select Parts in Studio and capture.</span></div>
      </section>
    </div>`;

  let state={records:[],recordCount:0,manifestPath:'',registryPath:''};
  let selectedId='';
  let parts=[];
  let busy=false;

  async function request(path,body){
    const options=body===undefined?{}:{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)};
    const response=await fetch(path,options);let data={};try{data=await response.json()}catch{}
    if(!response.ok)throw Error(data.error||`http ${response.status}`);return data;
  }
  function current(){return state.records.find(row=>row.locationId===selectedId)||null}
  function payload(){return {locationId:$('location-id').value.trim(),name:$('location-name').value.trim(),placeId:Number($('location-place-id').value||0),parts:parts.map(p=>({...p}))}}
  function setOperation(title,text,bad=false){const node=$('location-operation');node.className='status-box'+(bad?' error':'');node.innerHTML=`<strong>${esc(title)}</strong><span>${esc(text)}</span>`}
  function setEditorState(value){const stateName=String(value||'draft').toLowerCase();const node=$('location-state');node.textContent=stateName.toUpperCase();node.className='location-state '+stateName}
  function markDirty(){setEditorState(selectedId?'edited':'draft')}
  function resetDraft(){selectedId='';parts=[];$('location-id').value='';$('location-name').value='';$('location-place-id').value='0';setEditorState('draft');setOperation('new zone','select Parts in Studio and capture.');render()}
  function applyRecord(row,draft=false){selectedId=state.records.some(r=>r.locationId===row.locationId)?String(row.locationId):'';$('location-id').value=String(row.locationId||'');$('location-name').value=String(row.name||'');$('location-place-id').value=Number(row.placeId||0);parts=(row.parts||[]).map(p=>({...p}));setEditorState(draft?'draft':(row.syncState||'stale'));render()}
  function renderGeometry(){const count=parts.length;const ready=count>0;$('location-geometry').classList.toggle('ready',ready);$('location-part-badge').textContent=`${count} ${count===1?'PART':'PARTS'}`;$('location-geometry-title').textContent=ready?'volume geometry ready':(current()?.needsCapture?'recapture required':'volumes not set');$('location-geometry-hint').textContent=ready?'3D union of selected Parts. Save to synchronize Studio.':'Select at least one primitive Part in Studio Edit.';$('location-parts').innerHTML=count?parts.map((p,i)=>`${i+1} · ${esc(p.shape)} · size ${p.size.map(v=>Number(v).toFixed(2)).join(' × ')} · XYZ ${p.worldCFrame.slice(0,3).map(v=>Number(v).toFixed(2)).join(', ')}`).join('<br>'):'—'}
  function renderRecords(){const query=$('location-search').value.trim().toLowerCase();const rows=(state.records||[]).filter(row=>!query||String(row.name||'').toLowerCase().includes(query)||String(row.locationId||'').toLowerCase().includes(query));$('location-list-count').textContent=String(rows.length);$('location-records').innerHTML=rows.length?rows.map(row=>`<button type="button" class="location-record ${row.locationId===selectedId?'active':''}" data-location-id="${esc(row.locationId)}"><span><strong>${esc(row.name)}</strong><small>${esc(row.locationId)} · ${Number(row.partCount||row.parts?.length||0)} parts · Place ${Number(row.placeId||0)}</small></span><i class="${esc(row.syncState||'stale')}">${esc(String(row.syncState||'stale').toUpperCase())}</i></button>`).join(''):'<div class="location-empty">No zones match this search.</div>';$('location-records').querySelectorAll('[data-location-id]').forEach(node=>{node.disabled=busy;node.onclick=()=>{const row=state.records.find(item=>item.locationId===node.dataset.locationId);if(row){applyRecord(row);const error=row.studioSync?.error||'';setOperation(error?'studio sync error':'zone loaded',error||'zone loaded from the project registry.',!!error)}}})}
  function renderMetrics(){const rows=state.records||[];$('location-count').textContent=String(rows.length);$('location-synced').textContent=String(rows.filter(row=>row.syncState==='synced').length);$('location-stale').textContent=String(rows.filter(row=>row.syncState!=='synced').length);$('location-manifest-info').innerHTML=`<dl><div><dt>manifest</dt><dd>${esc(state.manifestPath||'—')}</dd></div><div><dt>runtime registry</dt><dd>${esc(state.registryPath||'—')}</dd></div><div><dt>records</dt><dd>${rows.length}</dd></div></dl>`}
  function render(){$('location-name').disabled=busy;renderGeometry();renderRecords();renderMetrics();const row=current();$('location-select').disabled=busy||!row;$('location-delete').disabled=busy||!row;$('location-capture').disabled=busy;$('location-save').disabled=busy||parts.length<1||!$('location-name').value.trim()||!$('location-id').value.trim();$('location-new').disabled=busy;$('location-restore').disabled=busy;$('location-validate').disabled=busy;$('location-refresh').disabled=busy}
  async function refresh(preserve=true){const draft=preserve?payload():null;const selected=preserve?selectedId:'';state=await request('/api/locations');if(preserve&&draft&&draft.locationId&&!state.records.some(row=>row.locationId===selected)){selectedId=selected;$('location-id').value=draft.locationId;$('location-name').value=draft.name;$('location-place-id').value=draft.placeId;parts=draft.parts}else if(selected){const row=state.records.find(item=>item.locationId===selected);if(row)applyRecord(row)}render()}
  async function run(title,text,fn){if(busy)return;busy=true;render();setOperation(title,text||'working…');try{return await fn()}catch(error){setOperation('error',error.message,true);toast(error.message,true);return null}finally{busy=false;render()}}

  $('location-name').addEventListener('input',()=>{markDirty();render()});
  $('location-search').addEventListener('input',renderRecords);
  $('location-capture').onclick=()=>run('Studio capture','Reading selected primitive Parts in Studio Edit…',async()=>{const result=await request('/api/locations/capture',payload());applyRecord(result.draft,true);setOperation('volumes ready',`${parts.length} Parts captured. Save the zone.`);toast('Zone volumes received from Studio.')});
  $('location-save').onclick=()=>run('saving zone','writing manifest, runtime registry and Studio marker…',async()=>{const result=await request('/api/locations/register',payload());selectedId=result.record.locationId;await refresh(false);applyRecord(state.records.find(row=>row.locationId===selectedId)||result.record);const ok=result.record.syncState==='synced';const detail=(result.studio?.error||'Studio marker synchronized.')+(result.soundWarnings?.length?' · Audio: '+result.soundWarnings.join('; '):'');setOperation(ok?'zone saved':'zone saved · studio stale',detail,!ok);toast(ok?'Zone saved.':'Zone saved, but Studio sync failed.',!ok)});
  $('location-select').onclick=()=>run('selecting zone','focusing marker in Studio…',async()=>{await request('/api/locations/select',{locationId:selectedId});setOperation('selected','Zone volume Parts selected and camera focused. Edit, capture selection, save.')});
  $('location-new').onclick=resetDraft;
  $('location-delete').onclick=()=>{const row=current();if(!row||!confirm(`Delete zone “${row.name}”?`))return;run('deleting zone','removing registry record and Studio marker…',async()=>{const result=await request('/api/locations/delete',{locationId:row.locationId});resetDraft();await refresh(false);setOperation('deleted','Zone removed.'+(result.soundWarnings?.length?' · Audio: '+result.soundWarnings.join('; '):''));toast('Zone deleted.')})};
  $('location-restore').onclick=()=>run('restoring markers','rebuilding all project-owned Zone markers in Studio…',async()=>{const result=await request('/api/locations/restore',{});await refresh(false);setOperation('markers restored',`${result.recordCount} zone marker(s) synchronized.`);toast('Zone markers restored.')});
  $('location-validate').onclick=()=>run('validating registry','checking volumes and generated runtime data…',async()=>{const result=await request('/api/locations/validate',{});setOperation('registry valid',`${result.recordCount} zone record(s); runtime registry current.`);toast('Zone registry valid.')});
  $('location-refresh').onclick=()=>refresh(false).catch(error=>toast(error.message,true));

  window.game1LocationsLoad=()=>refresh(false).catch(error=>{setOperation('error',error.message,true);toast(error.message,true)});
})();
