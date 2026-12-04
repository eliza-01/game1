(() => {
  'use strict';
  const el=id=>document.getElementById('sounds-'+id);
  const escape=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  let data=null,scope='common',busy=false,url=null,previewToken=0,active=false,pollTimer=null,pollCursor=0,pollDelay=5000,latestId=0,pollInFlight=false;
  const api=async(path='',body)=>{
    const r=await fetch('/api/sounds'+path,body===undefined?{}:{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
    let j;try{j=await r.json();}catch{throw Error(`Invalid server response (HTTP ${r.status||'unknown'})`);}if(!r.ok)throw Error(j.error||`HTTP ${r.status}`);return j;
  };
  const status=(t,kind='')=>{el('status').textContent=t;el('status').dataset.kind=kind;};
  const feedback=(t,kind='')=>{const n=el('register-feedback');n.textContent=t;n.dataset.kind=kind;};
  const owner=()=>scope==='common'?'':el('owner').value;
  const prefix=()=>data?.monsters.find(m=>m.slug===owner())?.filePrefix||owner();
  function sourceOwner(value){
    const stem=normalize(value.replace(/\.wav$/i,''));
    const identities=(data?.monsters||[]).flatMap(m=>[m.slug,m.filePrefix||m.slug].map(p=>({slug:m.slug,prefix:p}))).sort((a,b)=>b.prefix.length-a.prefix.length);
    const hit=identities.find(m=>stem===m.prefix||stem.startsWith(m.prefix+'_'));
    if(!hit)return {};
    if(/^\d+(?:_|$)/.test(stem.slice(hit.prefix.length).replace(/^_/,'')))return {error:'Unregistered monster identity in filename'};
    return hit;
  }
  function mismatch(){const f=el('file').files[0];if(!owner()||!f)return '';const hit=sourceOwner(f.name);return hit.error||(hit.slug&&hit.slug!==owner()?`Filename belongs to ${hit.prefix}, not ${prefix()}. Select the correct monster.`:'');}
  const groupName=r=>r.filename.replace(/_\d{2,3}\.wav$/i,'');
  const isPending=r=>r.state==='pending'&&r.operation||r.state==='published'&&r.asset_id&&['','pending','reviewing','inreview','unknown','unspecified','moderationstatepending','moderationstatereviewing','moderationstateunspecified','moderationstateunknown','moderationstateinreview'].includes(String(r.moderation||'').toLowerCase().replace(/[^a-z]/g,''));
  function latest(){return data?.items.find(r=>r.id===latestId);}

  const choices=(events,selected=[])=>events.map(e=>`<label><input type="checkbox" value="${escape(e)}" ${selected.includes(e)?'checked':''}>${escape(e)}</label>`).join('');
  const checked=node=>Array.from(node.querySelectorAll('input:checked'),x=>x.value);
  const eventOptions=()=>data.events.map(e=>`<option value="${escape(e)}">${escape(e)}</option>`).join('');
  function nextVariant(){const used=new Set(data?.items.filter(r=>r.owner===owner()&&r.name===el('name').value&&r.event===el('event').value).map(r=>r.variant));for(let i=1;i<=999;i++)if(!used.has(i))return i;return 0;}
  const normalize=v=>v.toLowerCase().trim().replace(/[^a-z0-9]+/g,'_').replace(/^_+|_+$/g,'');
  // Canonical suffix wins; otherwise infer only an unambiguous whole event token.
  function infer(value,fromFile=false){
    let stem=normalize(value.replace(/\.wav$/i,''));
    if(owner()){const hit=sourceOwner(stem);if(hit.slug===owner())stem=stem.slice(hit.prefix.length).replace(/^_/,'');}
    let parts=stem.split('_').filter(Boolean),variant='';
    if(fromFile&&parts.length>1&&/^[0-9]{1,3}$/.test(parts.at(-1))){variant=parts.pop();}
    const matches=parts.filter(p=>data.events.includes(p)),last=parts.at(-1);
    const event=data.events.includes(last)?last:new Set(matches).size===1?matches[0]:'';
    if(event){const i=parts.lastIndexOf(event);parts.splice(i,1);}
    // Keep an event-only name editable instead of constructing fall_fall automatically.
    return {name:parts.join('_'),event,variant,ambiguous:matches.length>0&&!event};
  }
  function updateTags(reset=false){
    const selected=reset?[]:checked(el('extra'));
    el('extra').innerHTML=choices(data.events.filter(e=>e!==el('event').value),selected);
    el('tag-count').textContent=checked(el('extra')).length?`· ${checked(el('extra')).length} selected`:'';
  }
  function filename(){
    if(!data)return;
    const n=el('variant').value||nextVariant(),name=el('name').value,event=el('event').value;
    el('variant').placeholder=`Auto · ${n?String(nextVariant()).padStart(2,'0'):'—'}`;
    el('filename').textContent=(name||owner())&&event&&n?[prefix(),name,event,String(n).padStart(2,'0')].filter(Boolean).join('_')+'.wav':'—';
    el('local-preview').disabled=!el('file').files[0]||busy;
  }
  function clearDraft(){stopAudio();el('file').value='';el('name').value='';el('variant').value='';el('event').value='';el('source').hidden=true;updateTags(true);el('inference').textContent='Event and variant are detected from the filename when possible.';filename();feedback('Choose a WAV to begin. Registration does not require Open Cloud.');}
  function syncTimeline(prefer=false){window.game1SoundTimelines?.context(data,scope==='common'?'':owner(),prefer?latest():null);}
  function stop(){active=false;clearTimeout(pollTimer);pollTimer=null;window.game1SoundTimelines?.stop();stopAudio();}
  function stopAudio(){previewToken++;const a=el('player');a.pause();a.removeAttribute('src');a.load();a.hidden=true;if(url){URL.revokeObjectURL(url);url=null;}}
  function play(blob,token,onError=status){if(token!==previewToken||el('player').closest('[hidden]')?.id==='sounds-view')return;url=URL.createObjectURL(blob);const a=el('player');a.src=url;a.hidden=false;a.play().catch(e=>onError('Preview unavailable: '+e.message,'error'));}
  function visibleRows(){
    const search=el('search').value.toLowerCase(),filter=el('filter').value,state=el('state-filter').value;
    return data.items.filter(r=>(scope==='common'? !r.owner:r.owner===owner()||!r.owner)&&(!filter||r.events.includes(filter))&&(!state||r.state===state)&&r.filename.includes(search));
  }
  function pending(){return Array.from(new Map(visibleRows().filter(r=>r.state==='registered'&&r.sourceAvailable).map(r=>[r.sha,r])).values());}
  function render(){
    if(!data)return;
    el('owner-row').hidden=scope==='common';el('common').classList.toggle('primary',scope==='common');el('monsters').classList.toggle('primary',scope!=='common');
    const rows=visibleRows();
    el('common').setAttribute('aria-pressed',String(scope==='common'));el('monsters').setAttribute('aria-pressed',String(scope!=='common'));
    el('cloud').textContent=data.publication.configured?'Open Cloud ready':'Open Cloud not configured';
    el('publish-pending').disabled=busy||!data.publication.configured||!pending().length;
    el('publish-pending').title=data.publication.configured?'Publish registered WAVs in this view':'Configure Open Cloud to publish; local registration is available';
    el('publish-pending').textContent='Publish pending · '+pending().length;
    const groups=new Map();for(const r of rows){if(!groups.has(r.group))groups.set(r.group,[]);groups.get(r.group).push(r);}
    el('count').textContent=`${groups.size} ${groups.size===1?'group':'groups'} · ${rows.length} ${rows.length===1?'variant':'variants'}`;
    el('list').innerHTML=Array.from(groups.values(),items=>`<details class="sound-group" open><summary>${escape(groupName(items[0]))} · ${items.length} · ${items[0].owner?'Unique':'Common'} <span class="sound-event">${escape(items[0].event)}</span></summary>${items.map(r=>`<div class="sound-row" data-id="${r.id}"><div><b>${escape(r.filename)}</b> <span class="pill" data-pub-state>${escape(r.state)}${r.moderation?' · '+escape(r.moderation):''}</span> <span class="sound-event">${escape(r.event)}</span></div><small data-pub-meta>${r.duration.toFixed(2)} s · ${r.rate} Hz ${r.asset_id?' · Audio ID '+escape(r.asset_id):''}${r.sourceAvailable?'':' · Source missing'}</small><div data-pub-error ${r.error?'':'hidden'}>${escape(r.error||'')}</div><div class="actions"><button data-action="preview" ${r.sourceAvailable?'':'disabled'}>Play</button>${r.state==='registered'?`<button data-action="publish" ${data.publication.configured&&r.sourceAvailable?'':'disabled'}>Publish</button>`:r.operation||r.asset_id?'<button data-action="refresh">Check Roblox</button>':''}<button data-action="move">Reassign…</button></div><div class="sound-move" hidden><label class="sound-field">Owner<select data-move="owner"><option value="">Common Library</option>${data.monsters.map(m=>`<option value="${escape(m.slug)}" ${r.owner===m.slug?'selected':''}>${escape(m.name)} · ${escape(m.filePrefix||m.slug)}</option>`).join('')}</select></label><label class="sound-field">Sound name<input data-move="name" value="${escape(r.name)}" placeholder="Optional for Unique"></label><label class="sound-field">Variant<input type="number" min="1" max="999" data-move="variant" value="${r.variant}"></label><div class="actions"><button data-action="move-save" class="primary">Save owner</button><button data-action="move-cancel">Cancel</button></div><small data-move-feedback role="status"></small></div><details><summary>Playback / additional tags</summary><div class="character-grid"><label>Volume<input data-profile="volume" type="number" min="0" max="1" step=".05" value="${r.profile.volume}"></label><label>Distance · studs<input data-profile="distance" type="number" min="1" max="300" value="${r.profile.distance}"></label><label>Pitch ± %<input data-profile="pitch" type="number" min="0" max="20" value="${r.profile.pitch}"></label></div><div class="sound-tags">${choices(data.events.filter(e=>e!==r.event),r.events)}</div><button data-action="save">Save settings</button></details></div>`).join('')}</details>`).join('')||'<div class="sound-empty"><strong>'+ (data.items.some(r=>scope==='common'?!r.owner:r.owner===owner()||!r.owner)?'No matching sounds':'Your sound library is empty') +'</strong><p>'+ (data.items.length?'Change the filters or register a sound for this library.':'Choose a WAV, register it locally, then publish when ready.') +'</p></div>';
    el('submit').disabled=busy;filename();
  }
  async function load(prefer=false){const fresh=await api();const first=!data;data=fresh;const old=el('owner').value;el('owner').innerHTML=data.monsters.map(m=>`<option value="${escape(m.slug)}">${escape(m.name)} · ${escape(m.filePrefix||m.slug)} · ${m.clips} clips</option>`).join('');if(data.monsters.some(m=>m.slug===old))el('owner').value=old;if(first){el('event').innerHTML='<option value="">Choose event</option>'+eventOptions();el('filter').innerHTML='<option value="">All events</option>'+eventOptions();updateTags(true);}render();syncTimeline(prefer);schedulePoll();}
  async function run(fn,onError=status){if(busy){onError('Another sound operation is running.','error');return;}busy=true;el('submit').disabled=true;try{await fn();}catch(e){onError(e.message||String(e),'error');}finally{busy=false;el('submit').disabled=false;if(data){filename();el('publish-pending').disabled=!data.publication.configured||!pending().length;}}}
  function readFile(file){return new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(String(reader.result).split(',')[1]);reader.onerror=()=>reject(Error('Could not read WAV'));reader.readAsDataURL(file);});}
  function fillFromFile(){
    const f=el('file').files[0];if(!f||!data)return;
    stopAudio();const parsed=infer(f.name,true);
    el('name').value=parsed.name;el('event').value=parsed.event;el('variant').value=parsed.variant?Number(parsed.variant):'';
    updateTags(true);el('source').hidden=false;el('source-name').textContent=f.name;el('source-meta').textContent=`${(f.size/1024).toFixed(1)} KiB · local source`;
    el('inference').textContent=parsed.event?`Detected event: ${parsed.event}.`+(parsed.variant?' Variant detected.':' Variant will be assigned automatically.'):parsed.ambiguous?'Several events in filename. Choose the intended event.':'No known event in filename. Choose it once.';
    filename();const wrong=mismatch();feedback(wrong||(owner()&&!sourceOwner(f.name).slug?'No registered monster prefix detected. The selected owner will be applied.':'Review the canonical name and register locally.'),wrong?'error':'');
  }
  function normalizeName(){
    if(!data)return;
    const parsed=infer(el('name').value);
    // Never override a deliberate event selection. Strip a redundant matching suffix/token.
    if(parsed.name&&parsed.event&&(!el('event').value||el('event').value===parsed.event)){
      el('name').value=parsed.name;if(!el('event').value){el('event').value=parsed.event;updateTags();}
    }else el('name').value=normalize(el('name').value);
    filename();
  }
  window.game1SoundsLoad=()=>{active=true;return run(async()=>{await load();status('Ready · '+(data.publication.configured?'Open Cloud configured':'Configure Open Cloud to publish'));});};
  window.game1SoundsStop=stop;
  window.game1SoundsPreview=async id=>{stopAudio();const token=previewToken;const r=await api('/preview?id='+id);const bytes=Uint8Array.from(atob(r.wav),c=>c.charCodeAt(0));play(new Blob([bytes],{type:'audio/wav'}),token);};
  el('refresh').onclick=window.game1SoundsLoad;
  el('publish-pending').onclick=()=>run(async()=>{const rows=pending();for(let i=0;i<rows.length;i++){status(`Publishing ${i+1}/${rows.length} · ${rows[i].filename}`);const r=await api('/publish',{id:rows[i].id});if(r.state==='uncertain'||r.state==='failed'){await load();throw Error(r.error||r.state);}}await load();status('Submitted · checking Roblox automatically');});
  el('common').onclick=()=>{if(scope==='common'||(window.game1SoundTimelines&&!window.game1SoundTimelines.canSwitch()))return;scope='common';if(data){render();if(el('file').files[0])fillFromFile();syncTimeline();}};el('monsters').onclick=()=>{if(scope==='monster')return;scope='monster';if(data){render();if(el('file').files[0])fillFromFile();syncTimeline();}};
  el('owner').onchange=()=>{if((window.game1SoundTimelines&&!window.game1SoundTimelines.canSwitch())){el('owner').value=window.game1SoundTimelines.owner();return;}if(data){render();if(el('file').files[0])fillFromFile();syncTimeline();}};el('search').oninput=render;el('filter').onchange=render;el('state-filter').onchange=render;
  el('name').oninput=filename;el('name').onblur=normalizeName;el('event').onchange=()=>{updateTags();filename();};el('variant').oninput=filename;el('extra').onchange=()=>{el('tag-count').textContent=checked(el('extra')).length?`· ${checked(el('extra')).length} selected`:'';};el('clear').onclick=()=>{if(!busy&&data)clearDraft();};
  el('file').onchange=fillFromFile;el('drop').ondragover=e=>e.preventDefault();el('drop').ondrop=e=>{e.preventDefault();if(e.dataTransfer.files.length!==1){feedback('Select one WAV per registration','error');return;}el('file').files=e.dataTransfer.files;fillFromFile();};
  el('local-preview').onclick=()=>{const f=el('file').files[0];if(f){stopAudio();play(f,previewToken,feedback);}else feedback('Choose a WAV first','error');};
  el('register').onsubmit=e=>{
    e.preventDefault();
    run(async()=>{
      if(!data)throw Error('Catalog is not loaded. Click Refresh.');
      normalizeName();
      const f=el('file').files[0],name=el('name').value,event=el('event').value,variant=el('variant').value;
      function invalid(field,message){el(field).focus();throw Error(message);}
      if(!f||!f.size||f.size>20*1024*1024||!f.name.toLowerCase().endsWith('.wav'))invalid('file','Choose a non-empty WAV up to 20 MiB.');
      if((!name&&!owner())||(name&&(!/^[a-z0-9]+(?:_[a-z0-9]+)*$/.test(name)||name.length>64)))invalid('name','Enter a sound name (lowercase letters, digits and underscores).');
      if(!data.events.includes(event))invalid('event','Choose the sound event.');
      if(variant&&(!/^\d{1,3}$/.test(variant)||Number(variant)<1||Number(variant)>999))invalid('variant','Variant must be 1–999 or empty for Auto.');
      if(scope!=='common'&&!owner())invalid('owner','Choose an animated monster.');
      const wrong=mismatch();if(wrong)invalid('owner',wrong);
      const payload={owner:owner(),name,event,variant,sourceFilename:f.name,events:checked(el('extra'))};
      feedback('Registering WAV locally…','busy');el('submit').textContent='Registering…';
      payload.wav=await readFile(f);
      const result=await api('/register',payload);
      // A successful POST is already durable even if the follow-up refresh fails.
      clearDraft();el('search').value='';el('filter').value=event;el('state-filter').value='';
      const message=(result.existing?'Already registered · ':'Registered · ')+result.filename+' · Publish separately.'+(result.conversion?' Converted: '+result.conversion+'.':'');
      feedback(message,'success');
      latestId=result.id;try{await load(true);}catch(error){feedback(message+' Library refresh failed: '+error.message,'error');}
      if(result.exportWarnings?.length)status(result.exportWarnings.join('; '),'error');
    },feedback).finally(()=>{el('submit').textContent='Register';});
  };
  // One request at a time; update only publication fields to preserve open editors and drafts.
  function schedulePoll(){
    if(pollTimer||pollInFlight||!active||!data?.publication.configured||!data.items.some(isPending))return;
    pollTimer=setTimeout(pollPublications,pollDelay);
  }
  async function pollPublications(){
    pollTimer=null;if(!active||!data)return;
    if(busy||document.hidden){schedulePoll();return;}
    const candidates=Array.from(new Map(data.items.filter(isPending).map(r=>[r.sha,r])).values());
    if(!candidates.length)return;
    const item=candidates[pollCursor++%candidates.length], previous=item.state,previousModeration=item.moderation,snapshot=data;pollInFlight=true;
    try{
      const result=await api('/refresh',{id:item.id});pollDelay=5000;if(!active||data!==snapshot)return;
      for(const r of data.items.filter(r=>r.sha===item.sha)){
        Object.assign(r,Object.fromEntries(['state','operation','asset_id','moderation','error'].map(k=>[k,result[k]])));
        const row=el('list').querySelector(`[data-id="${r.id}"]`);if(!row)continue;
        row.querySelector('[data-pub-state]').textContent=r.state+(r.moderation?' · '+r.moderation:'');
        row.querySelector('[data-pub-meta]').textContent=`${r.duration.toFixed(2)} s · ${r.rate} Hz`+(r.asset_id?' · Audio ID '+r.asset_id:'')+(r.sourceAvailable?'':' · Source missing');
        const err=row.querySelector('[data-pub-error]');err.textContent=r.error||'';err.hidden=!r.error;
      }
      window.game1SoundTimelines?.updateCatalog(data);
      if(result.state!==previous||result.moderation!==previousModeration||result.exportWarnings?.length)status(result.exportWarnings?.join('; ')||'Roblox publication updated');
    }catch(error){pollDelay=Math.min(60000,pollDelay*2);status('Roblox status check will retry · '+error.message,'error');}
    finally{pollInFlight=false;schedulePoll();}
  }
  el('list').onclick=e=>{const b=e.target.closest('button[data-action]');if(!b)return;const row=b.closest('[data-id]'),id=Number(row.dataset.id),action=b.dataset.action;run(async()=>{if(action==='move'){const panel=row.querySelector('.sound-move');panel.hidden=false;const item=data.items.find(r=>r.id===id);const hit=sourceOwner(item.name);if(hit.slug&&hit.slug!==item.owner){panel.querySelector('[data-move=owner]').value=hit.slug;panel.querySelector('[data-move=name]').value=item.name.slice(hit.prefix.length).replace(/^_/,'');}return;}
    if(action==='move-cancel'){row.querySelector('.sound-move').hidden=true;return;}
    if(action==='move-save'){
      const field=k=>row.querySelector(`[data-move=${k}]`), output=row.querySelector('[data-move-feedback]');
      if(window.game1SoundTimelines&&!window.game1SoundTimelines.canSwitch())return;
      try{const result=await api('/reassign',{id,owner:field('owner').value,name:normalize(field('name').value),variant:field('variant').value});latestId=id;scope=result.owner?'monster':'common';if(result.owner)el('owner').value=result.owner;el('search').value='';el('filter').value=result.event;el('state-filter').value='';await load(true);status('Reassigned · '+result.filename+' · existing audio preserved','success');}catch(error){output.textContent=error.message;output.dataset.kind='error';}return;
    }
    if(action==='preview'){stopAudio();const token=previewToken;const r=await api('/preview?id='+id);const bytes=Uint8Array.from(atob(r.wav),c=>c.charCodeAt(0));play(new Blob([bytes],{type:'audio/wav'}),token);return;}if(action==='save'){const profile=Object.fromEntries(Array.from(row.querySelectorAll('[data-profile]'),n=>[n.dataset.profile,n.value]));const result=await api('/save',{id,profile,events:checked(row)});await load();status('Saved'+(result.exportWarnings?.length?' · '+result.exportWarnings.join('; '):''));return;}status('Roblox · '+action);const r=await api('/'+action,{id});await load();status(r.state+(r.error?' · '+r.error:'')+(r.moderation?' · '+r.moderation:'')+(r.exportWarnings?.length?' · '+r.exportWarnings.join('; '):''));});};
})();
