(() => {
  'use strict';
  const el=id=>document.getElementById('access-'+id);
  let data=null,busy=false,dirty=false;
  const selected=new Set();
  const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const api=async(path='',body)=>{const response=await fetch('/api/experience-access'+path,body===undefined?{}:{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});const result=await response.json();if(!response.ok)throw Error(result.error||`HTTP ${response.status}`);return result;};
  function visible(){if(!data)return [];const category=el('category').value,state=el('state').value,q=el('search').value.trim().toLowerCase();return data.entries.filter(r=>(!category||r.categories.includes(category))&&(!state||(state==='unconfirmed'?r.state!=='granted':r.state===state))&&(!q||[r.assetId,...r.categories,...r.sources].some(s=>s.toLowerCase().includes(q))));}
  function limits(){el('save').disabled=busy;el('refresh').disabled=busy;el('grant').disabled=busy||dirty||!data?.configured||!data?.universe||!selected.size||selected.size>1000;el('selection').textContent=`${selected.size} selected`;el('select').disabled=busy;el('clear').disabled=busy;}
  function render(){if(!data){limits();return;}const category=el('category').value;const categories=[...new Set(data.entries.flatMap(r=>r.categories))].sort();el('category').innerHTML='<option value="">All categories</option>'+categories.map(c=>`<option value="${esc(c)}">${esc(c)} · ${data.entries.filter(r=>r.categories.includes(c)).length}</option>`).join('');el('category').value=categories.includes(category)?category:'';
    if(!dirty){el('universe').value=data.universe;el('auto').checked=data.automatic;}
    const eligible=new Set(data.entries.filter(r=>r.state!=='granted').map(r=>r.assetId));for(const id of selected)if(!eligible.has(id))selected.delete(id);
    el('summary').textContent=`${data.confirmed}/${data.total} confirmed · ${data.total-data.confirmed} unconfirmed`;
    el('source').textContent=(data.runtimeSnapshot?`Latest Runtime snapshot: ${data.runtimeSnapshot}. `:'')+'Registry and runtime source references are deduplicated. '+data.warning;
    if(data.universe)el('security-link').href=`https://create.roblox.com/dashboard/creations/experiences/${encodeURIComponent(data.universe)}/configure`;
    const rows=visible();el('rows').innerHTML=rows.map(r=>`<tr><td><input type="checkbox" data-id="${esc(r.assetId)}" ${r.state==='granted'?'disabled':''} ${selected.has(r.assetId)?'checked':''} aria-label="Select asset ${esc(r.assetId)}"></td><td><code>${esc(r.assetId)}</code></td><td>${esc(r.categories.join(', '))}</td><td><span class="access-state ${esc(r.state)}">${esc(r.state==='granted'?'Confirmed':r.state==='failed'?'Failed':'Unverified')}</span>${r.detail?`<small>${esc(r.detail)}</small>`:''}</td><td><details><summary>${r.sources.length} references</summary><small>${r.sources.map(esc).join('<br>')}</small></details></td></tr>`).join('')||'<tr><td colspan="5">No matching assets.</td></tr>';limits();}
  async function run(fn){if(busy)return;busy=true;limits();try{await fn();}catch(e){el('status').textContent=e.message;}finally{busy=false;render();}}
  async function load(){await run(async()=>{el('status').textContent='Checking registry and saved Open Cloud confirmations…';data=await api();dirty=false;el('status').textContent='Inventory refreshed. No permissions changed.';});}
  el('refresh').onclick=load;el('category').onchange=el('state').onchange=el('search').oninput=render;el('universe').oninput=el('auto').onchange=()=>{dirty=true;limits();};
  el('rows').onchange=e=>{const box=e.target.closest('input[data-id]');if(!box)return;box.checked?selected.add(box.dataset.id):selected.delete(box.dataset.id);limits();};
  el('clear').onclick=()=>{selected.clear();render();};el('select').onclick=()=>{for(const r of visible())if(r.state!=='granted')selected.add(r.assetId);render();};
  el('save').onclick=()=>run(async()=>{const universe=el('universe').value.trim(),automatic=el('auto').checked;if(automatic&&!confirm(`Automatically grant newly approved audio to Universe ${universe}? Grants are permanent.`))return;data=await api('/settings',{universe,automatic});dirty=false;selected.clear();el('status').textContent='Target saved.';});
  el('grant').onclick=()=>run(async()=>{const ids=[...selected];if(!data||dirty||!ids.length||!confirm(`Grant permanent Use access for ${ids.length} selected assets to Universe ${data.universe}?`))return;el('status').textContent='Requesting Roblox permissions…';data=await api('/grant',{universe:data.universe,assetIds:ids});const results=data.entries.filter(r=>ids.includes(r.assetId));el('status').textContent=`${results.filter(r=>r.state==='granted').length}/${ids.length} selected assets confirmed. Inspect remaining rows for errors.`;});
  window.game1ExperienceAccessLoad=load;
})();
