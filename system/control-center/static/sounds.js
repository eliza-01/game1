(() => {
  'use strict';
  const el=id=>document.getElementById('sounds-'+id);
  const escape=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  let data=null,page='library',busy=false,url=null,previewToken=0,active=false,pollTimer=null,pollCursor=0,pollDelay=5000,latestId=0,suggestedId=0,pollInFlight=false;
  const api=async(path='',body)=>{
    const r=await fetch('/api/sounds'+path,body===undefined?{}:{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
    let j;try{j=await r.json();}catch{throw Error(`Invalid server response (HTTP ${r.status||'unknown'})`);}if(!r.ok)throw Error(j.error||`HTTP ${r.status}`);return j;
  };
  const status=(t,kind='')=>{el('status').textContent=t;el('status').dataset.kind=kind;};
  const feedback=(t,kind='')=>{const n=el('register-feedback');n.textContent=t;n.dataset.kind=kind;};
  const owner=()=>el('owner').value;
  const bindingOwner=()=>el('binding-owner').value;
  const allOwners=()=>data?.owners||data?.monsters||[];
  const animationPage=()=>page.startsWith('animations');
  const profilePage=section=>section.startsWith('environment-')||section==='gameplay-events'||section==='gameplay-interactions'||section==='gameplay-fishing';
  const bindingType=()=>page==='animations-characters'?'characters':page==='animations-npcs'?'npcs':'monsters';
  const ownerOptions=rows=>rows.map(m=>`<option value="${escape(m.slug)}">${escape(m.name)} · ${escape(m.filePrefix||m.slug)} · ${m.clips} clips</option>`).join('');
  const lastBinding={};
  function updateBindingOwners(){
    const kind=bindingType(),rows=allOwners().filter(m=>(m.subjectType||'monsters')===kind);
    const select=el('binding-owner'),previous=select.value;
    select.innerHTML=ownerOptions(rows);
    const preferred=previous&&rows.some(m=>m.slug===previous)?previous:lastBinding[kind];
    if(rows.some(m=>m.slug===preferred))select.value=preferred;
  }
  const prefix=()=>allOwners().find(m=>m.slug===owner())?.filePrefix||owner();
  function sourceOwner(value){
    const stem=normalize(value.replace(/\.wav$/i,''));
    const identities=allOwners().flatMap(m=>[m.slug,m.filePrefix||m.slug].map(p=>({slug:m.slug,prefix:p}))).sort((a,b)=>b.prefix.length-a.prefix.length);
    const hit=identities.find(m=>stem===m.prefix||stem.startsWith(m.prefix+'_'));
    if(!hit)return {};
    if(/^\d+(?:_|$)/.test(stem.slice(hit.prefix.length).replace(/^_/,'')))return {error:'Unregistered actor identity in filename'};
    return hit;
  }
  function mismatch(){const f=el('file').files[0];if(!owner()||!f)return '';const hit=sourceOwner(f.name);return hit.error||(hit.slug&&hit.slug!==owner()?`Filename belongs to ${hit.prefix}, not ${prefix()}. Select the correct actor.`:'');}
  const groupName=r=>r.filename.replace(/_\d{2,3}\.wav$/i,'');
  const approved=r=>r.state==='published'&&r.asset_id&&['approved','moderationstateapproved'].includes(String(r.moderation||'').toLowerCase().replace(/[^a-z]/g,''));
  const previousLabel=r=>!approved(r)&&r.previousApproved?' · Active Audio ID '+r.previousApproved.asset_id+' (until replacement approved)':'';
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
  function selectedCollision(){
    const variant=el('variant').value;
    if(!data||!el('file').files[0]||!variant)return null;
    return data.items.find(r=>r.owner===owner()&&r.name===el('name').value&&r.event===el('event').value&&r.variant===Number(variant))||null;
  }
  const batchFiles=()=>Array.from(el('file').files);
  function batchNames(files){
    const seen=new Set();let stem='',size=0;
    if(files.length<2||files.length>999)throw Error('Select 2–999 WAV variants from one group.');
    const rows=files.map(file=>{
      const m=/^([a-z0-9]+(?:_[a-z0-9]+)*)_([0-9]{2,3})\.wav$/.exec(file.name);
      if(!m||Number(m[2])<1||Number(m[2])>999)throw Error(`Invalid numbered WAV: ${file.name}. Use _01 to _999.`);
      if(stem&&stem!==m[1])throw Error('Select one sound group: filenames may differ only by variant number.');
      stem=m[1];const variant=Number(m[2]);
      if(seen.has(variant))throw Error(`Duplicate variant: ${file.name}`);
      seen.add(variant);size+=file.size;
      if(!file.size||file.size>20*1024*1024)throw Error(`Invalid WAV size: ${file.name}`);
      return {file,variant};
    });
    if(size>20*1024*1024)throw Error('Combined WAV size must be at most 20 MiB per registration.');
    return {stem,size,rows:rows.sort((a,b)=>a.variant-b.variant)};
  }
  function batchPlan(){
    const plan=batchNames(batchFiles()),event=el('event').value,name=el('name').value;
    if(!data.events.includes(event)||(!name&&!owner())||name.length>64)throw Error('Use one canonical sound name and event.');
    if(owner()&&!allOwners().some(m=>m.slug===owner()))throw Error('Choose an available owner.');
    const stems=[[prefix(),name,event],[name,event]].map(parts=>parts.filter(Boolean).join('_'));
    if(!stems.includes(plan.stem))throw Error('Selected group does not match the WAV filenames.');
    const wrong=mismatch();if(wrong)throw Error(wrong);
    for(const row of plan.rows){
      row.filename=[prefix(),name,event,String(row.variant).padStart(2,'0')].filter(Boolean).join('_')+'.wav';
      row.collision=data.items.find(r=>r.owner===owner()&&r.name===name&&r.event===event&&r.variant===row.variant);
    }
    return plan;
  }
  function renderBatch(){
    const hint=el('replacement-hint');el('local-preview').textContent='Preview first';el('local-preview').disabled=busy;
    el('variant').placeholder='From filenames';el('filename').textContent='—';hint.hidden=true;
    try{
      const plan=batchPlan(),collisions=plan.rows.filter(r=>r.collision),blocked=collisions.filter(r=>!r.collision.replaceable);
      el('filename').textContent=plan.rows.map(r=>r.filename).join(', ');
      hint.hidden=!collisions.length;hint.textContent=blocked.length?`Publication in progress: ${blocked.map(r=>r.filename).join(', ')}. Finish publication before replacing.`:collisions.length?`${collisions.length} existing variant(s) · confirmation required. Approved audio remains active until replacement approval.`:'';
      el('submit').disabled=busy||blocked.length>0;
      if(!busy)el('submit').textContent=collisions.length?`Register / Replace ${plan.rows.length} WAVs…`:`Register ${plan.rows.length} WAVs`;
    }catch(error){hint.hidden=false;hint.textContent=error.message;el('submit').disabled=true;if(!busy)el('submit').textContent='Register WAVs';}
  }
  function fillBatch(matchRegistered){
    const files=batchFiles();stopAudio();el('source').hidden=false;el('source-name').textContent=`${files.length} WAV variants`;
    el('source-meta').textContent=`${(files.reduce((sum,f)=>sum+f.size,0)/1024).toFixed(1)} KiB · ${files.map(f=>f.name).join(', ')}`;
    el('name').value='';el('event').value='';el('variant').value='';
    el('inference').textContent='Batch: one group, variant numbers taken from filenames.';
    try{
      const plan=batchNames(files),exact=matchRegistered&&data.items.find(r=>files.some(f=>f.name===r.filename)&&(!r.owner||allOwners().some(m=>m.slug===r.owner)));
      if(exact)el('owner').value=exact.owner;
      const parts=plan.stem.split('_'),event=parts.pop();
      if(!data.events.includes(event))throw Error('The primary event must be immediately before the variant number.');
      let name=parts.join('_');const hit=sourceOwner(plan.stem);
      if(owner()&&hit.slug===owner())name=name===hit.prefix?'':name.slice(hit.prefix.length+1);
      el('name').value=name;el('event').value=event;updateTags(true);
      const resolved=batchPlan();feedback(`${resolved.rows.length} WAV variants ready. Register locally; publish separately.`);
    }catch(error){updateTags(true);feedback(error.message,'error');}
    filename();
  }
  async function submitBatch(){
    const plan=batchPlan(),collisions=plan.rows.filter(r=>r.collision);
    if(collisions.some(r=>!r.collision.replaceable))throw Error('Finish the existing publication before replacing.');
    if(collisions.length&&!confirm(`Replace ${collisions.length} existing WAV variant(s)?\n${collisions.map(r=>r.filename).join('\n')}\nBindings and settings are preserved. Approved audio stays active until replacement approval.`)){feedback('Replacement cancelled.');return;}
    const event=el('event').value,payload={owner:owner(),name:el('name').value,event,events:checked(el('extra')),files:[]};
    el('file').disabled=true;el('owner').disabled=true;
    try{
      for(const row of plan.rows){
        feedback(`Reading ${payload.files.length+1}/${plan.rows.length} · ${row.file.name}`,'busy');
        const item={sourceFilename:row.file.name,wav:await readFile(row.file)};
        if(row.collision)item.replace={id:row.collision.id,sha:row.collision.sha};
        payload.files.push(item);
      }
      feedback(`Registering ${plan.rows.length} WAVs locally…`,'busy');
      const result=await api('/register',payload),items=result.items;
      const message=`Registered batch · ${items.filter(r=>!r.existing&&!r.replaced).length} new · ${items.filter(r=>r.replaced).length} replaced · ${items.filter(r=>r.existing).length} unchanged. Publish separately.`;
      clearDraft();el('library-owner').value='all';el('search').value='';el('filter').value=event;el('state-filter').value='';latestId=items.at(-1).id;
      feedback(message,'success');try{await load(true);}catch(error){feedback(message+' Library refresh failed: '+error.message,'error');}
      if(result.exportWarnings?.length)status(result.exportWarnings.join('; '),'error');
    }finally{el('file').disabled=false;el('owner').disabled=false;}
  }
  function filename(){
    if(!data)return;
    const batch=batchFiles().length>1;el('name').readOnly=batch;el('event').disabled=batch;el('variant').disabled=batch;
    if(batch){renderBatch();return;}
    el('local-preview').textContent='Preview';if(!busy)el('submit').disabled=false;
    const n=el('variant').value||nextVariant(),name=el('name').value,event=el('event').value;
    el('variant').placeholder=`Auto · ${n?String(nextVariant()).padStart(2,'0'):'—'}`;
    el('filename').textContent=(name||owner())&&event&&n?[prefix(),name,event,String(n).padStart(2,'0')].filter(Boolean).join('_')+'.wav':'—';
    el('local-preview').disabled=!el('file').files[0]||busy;
    const collision=selectedCollision(),hint=el('replacement-hint');
    hint.hidden=!collision;
    hint.textContent=collision?(collision.replaceable?(approved(collision)||collision.previousApproved?'Already published · Replace WAV. Current audio stays active until the new version is approved.':'Already registered · Replace WAV to keep the existing sound and its bindings.'):'Publication already started · finish the existing publication before replacing.') : '';
    if(!busy)el('submit').textContent=collision?.replaceable?'Replace WAV…':'Register';
  }
  function clearDraft(){stopAudio();el('file').value='';el('name').value='';el('variant').value='';el('event').value='';el('source').hidden=true;updateTags(true);el('inference').textContent='Event and variant are detected from the filename when possible.';filename();feedback('Choose a WAV to begin. Registration does not require Open Cloud.');}
  function syncTimeline(prefer=false){
    const timelines=window.game1SoundTimelines;
    if((!animationPage()&&page!=='gameplay')||!active){timelines?.updateCatalog(data);return;}
    const preferred=prefer&&suggestedId!==latestId?latest():null;
    if(preferred)suggestedId=latestId;
    timelines?.context(data,bindingOwner(),preferred);
  }
  function renderNavigation(){
    const library=page==='library', binding=animationPage()||page==='gameplay';
    document.querySelectorAll('#sounds-view [data-sound-page]').forEach(button=>{
      const selected=button.dataset.soundPage===page;
      button.classList.toggle('primary',selected);button.setAttribute('aria-pressed',String(selected));
    });
    el('workspace').hidden=!library;
    el('binding-owner-row').hidden=!binding;
    el('mixer-panel').hidden=page!=='mixer';
    el('environment-panel').hidden=!profilePage(page);
    document.getElementById('sound-timeline-panel').hidden=!binding;
    document.getElementById('sound-timeline-editor').hidden=!animationPage();
    document.getElementById('sound-timeline-gameplay').hidden=page!=='gameplay';
    document.getElementById('sound-timeline-heading').textContent=page==='gameplay'?'Monster gameplay events':'Sound Timeline';
  }
  function switchPage(next){
    if(page===next||busy)return;
    const previous=page,oldType=bindingType();
    const nextType=next==='animations-characters'?'characters':next==='animations-npcs'?'npcs':'monsters';
    const timeline=window.game1SoundTimelines, current=timeline?.owner();
    const nextOwners=allOwners().filter(m=>(m.subjectType||'monsters')===nextType);
    if((next.startsWith('animations')||next==='gameplay')&&current&&!nextOwners.some(m=>m.slug===current)&&!timeline.canSwitch())return;
    if(animationPage()||page==='gameplay')lastBinding[oldType]=bindingOwner();
    stopAudio();window.game1SoundTimelines?.stop();page=next;renderNavigation();
    if(data&&(animationPage()||page==='gameplay'))updateBindingOwners();
    if(next==='mixer'){if(!mix)run(loadMixer,mixStatus);return;}
    if(profilePage(next)){run(async()=>{await refreshEnvironment();},envStatus);return;}
    if(data&&(animationPage()||page==='gameplay'))syncTimeline(previous==='library'||previous==='mixer'||profilePage(previous));
  }
  let mix=null;
  const mixStatus=(message,kind='')=>{el('mixer-status').textContent=message;el('mixer-status').dataset.kind=kind;};
  function showMixer(){
    el('mixer-channels').innerHTML=mix.sections.map(section=>`<fieldset class="sound-mixer-section"><legend>${escape(section.label)}</legend>${section.channels.map(({key,label})=>{
      const value=Math.round(mix.gains[key]*1000)/10;
      return `<label class="sound-mixer-row"><b>${escape(label)}</b><input type="range" min="0" max="100" step="0.1" data-channel="${escape(key)}" value="${value}"><output>${value}%</output></label>`;
    }).join('')}</fieldset>`).join('');
    el('mixer-save').disabled=false;el('mixer-reset').disabled=false;
  }
  async function loadMixer(){mix=await api('/mixer');showMixer();mixStatus('Ready');}
  el('mixer-channels').oninput=e=>{if(e.target.matches('[data-channel]'))e.target.nextElementSibling.textContent=e.target.value+'%';};
  el('mixer-refresh').onclick=()=>run(async()=>{if(mix&&!confirm('Reload saved mix and discard any edits?'))return;await loadMixer();},mixStatus);
  el('mixer-reset').onclick=()=>{for(const n of el('mixer-channels').querySelectorAll('[data-channel]')){n.value=100;n.nextElementSibling.textContent='100%';}};
  el('mixer-form').onsubmit=e=>{e.preventDefault();run(async()=>{
    const gains=Object.fromEntries(Array.from(el('mixer-channels').querySelectorAll('[data-channel]'),n=>[n.dataset.channel,Number(n.value)/100]));
    mix=await api('/mixer',{gains,revision:mix.revision});showMixer();mixStatus('Saved · next Play / Runtime build','success');
  },mixStatus);};
  let env=null,envZone='',envDrafts=new Map(),eventDrafts={},materialDrafts={},categoryDrafts={},combatDrafts={};
  const envStatus=(message,kind='')=>{el('environment-status').textContent=message;el('environment-status').dataset.kind=kind;};
  const defaults={priority:0,fade:2,volume:1,intervalMin:15,intervalMax:45,music:'',day:'',night:'',random:''};
  const slotTypes={music:'music',day:'ambient',night:'ambient',random:'ambient'};
  const slotLabels={music:'Music · loop',day:'Ambient day · loop',night:'Ambient night · loop',random:'Random ambience · local one-shot'};
  let categoryOpen=false,categorySearch='',categorySource='terrain';
  const categorySources=['terrain','parts'];
  const eventLabels={wind:'Wind · landscape gust',dawn:'Dawn · 06:00',nightfall:'Nightfall · 18:00',waterenter:'Water · enter',waterexit:'Water · exit'};
  const eventSections={
    'environment-events':[['Weather',['wind']],['Time of day',['dawn','nightfall']]],
    'gameplay-events':[['Water contact',['waterenter','waterexit']]],
  };
  const pageEvents=()=>eventSections[page].flatMap(([,keys])=>keys);
  const equipmentKey=(event,kind)=>`equipment:${event}:${kind}`;
  const equipmentLabels={dagger:'Dagger',sword:'Sword',bigsword:'Bigsword',bow:'Bow',dualswords:'Dualswords',axe:'Axe'};
  function eventList(){
    const weapon=page==='gameplay-events'?`<section class="sound-wide sound-event-section"><h4>Equipment</h4><div class="sound-equipment-grid"><span>Weapon</span><span>Equip</span><span>Unequip</span>${env.equipmentTypes.map(k=>`<span>${escape(equipmentLabels[k]||k)}</span>${env.equipmentEvents.map(e=>groupSelect(equipmentKey(e,k),`${equipmentLabels[k]||k} ${e}`,e,eventDrafts[equipmentKey(e,k)]??env.equipment?.[e]?.[k]??'', 'None',true)).join('')}`).join('')}</div></section>`:'';
    return eventSections[page].map(([label,keys])=>`<section class="sound-wide sound-event-section"><h4>${escape(label)}</h4>${keys.map(k=>groupSelect(k,eventLabels[k],k,eventDrafts[k]??env.events[k]??'')).join('')}</section>`).join('')+weapon+
      `<p class="sound-hint sound-wide">${page==='gameplay-events'?'Water contacts and committed equipment transitions. Empty hands have no equipment cue. Swim strokes remain in Timelines.':'Rain / thunder / storm: no authoritative game event yet.'}</p>`;
  }
  const groupSelect=(key,label,event,value,empty='None',compact=false)=>{
    const groups=env.groups.filter(g=>g.events.includes(event));
    const options=groups.map(g=>`<option value="${escape(g.id)}" ${g.id===value?'selected':''}>${escape(g.label)} · ${g.approvedByEvent[event]||0} approved</option>`).join('');
    const missing=value&&!groups.some(g=>g.id===value)?`<option value="${escape(value)}" selected>Unavailable · ${escape(value)}</option>`:'';
    return `<label class="sound-field">${compact?'':escape(label)}<select aria-label="${escape(label)}" data-env-field="${escape(key)}"><option value="">${escape(empty)}</option>${options}${missing}</select></label>`;
  };
  const materialSources=['surface'];
  const materialValue=(source,family)=>materialDrafts[`${source}:${family}`]??env.materials?.[source]?.[family]??'';
  const categoryValue=(source,name)=>categoryDrafts[`${source}:${name}`]??env.materialCategories[source][name];
  const familyLabel=family=>family?family.charAt(0).toUpperCase()+family.slice(1):'Fallback';
  function categoryEditor(){
    const names=Object.keys(env.materialCategories[categorySource]).sort();
    const choices=['',...env.materialFamilies];
    return `<details class="sound-wide sound-material-categories" ${categoryOpen?'open':''}><summary>Roblox material categories · ${names.length}</summary><p class="sound-hint">Independent Terrain and Roblox Parts mappings · shared sound groups for run and combat. Registered asset Surface Material is independent. Air / Water remain dedicated.</p><div class="sound-category-tools"><label class="sound-field">Contact source<select data-category-source><option value="terrain" ${categorySource==='terrain'?'selected':''}>Terrain</option><option value="parts" ${categorySource==='parts'?'selected':''}>Roblox Parts</option></select></label><label class="sound-field">Search materials<input type="search" data-category-search placeholder="e.g. Sandstone" value="${escape(categorySearch)}" autocomplete="off"></label><span class="sound-hint" data-category-count role="status"></span><button type="button" data-category-reset>Reset current source</button></div><div class="sound-category-grid">${names.map(name=>`<label class="sound-field" data-category-name="${escape(name)}">${escape(name)}<select data-native-category="${escape(name)}" ${['Air','Water'].includes(name)?'disabled':''}>${choices.map(family=>`<option value="${escape(family)}" ${categoryValue(categorySource,name)===family?'selected':''}>${familyLabel(family)}</option>`).join('')}</select></label>`).join('')}</div><p class="sound-hint" data-category-empty hidden>No matching materials.</p></details>`;
  }
  function filterCategories(){
    const editor=el('environment-fields').querySelector('.sound-material-categories');
    if(!editor)return;
    const query=categorySearch.trim().toLowerCase(),rows=[...editor.querySelectorAll('[data-category-name]')];
    let visible=0;
    for(const row of rows){row.hidden=!row.dataset.categoryName.toLowerCase().includes(query);if(!row.hidden)visible++;}
    editor.querySelector('[data-category-count]').textContent=`${visible} / ${rows.length}`;
    editor.querySelector('[data-category-empty]').hidden=visible!==0;
  }

  const combatModes=['slash','blunt','pierce'];
  const impactLabel=mode=>mode.charAt(0).toUpperCase()+mode.slice(1);
  const impactRows=()=>['body',...env.materialFamilies];
  const impactSource=family=>family==='body'?'actor':'surface';
  const impactFamily=family=>family==='body'?'':family;
  const impactKey=(mode,family)=>`${mode}:${impactSource(family)}:${impactFamily(family)}`;
  const impactValue=(mode,family)=>combatValue(mode,impactSource(family),impactFamily(family));
  const impactSuggestion=(mode,family)=>{const id=`:${family}_${mode}:hit`;return env.groups.some(g=>g.id===id&&g.events.includes('hit'))?id:'';};
  const combatValue=(mode,source,family)=>combatDrafts[`${mode}:${source}:${family||''}`]??(source==='actor'?env.combat?.[mode]?.actor:env.combat?.[mode]?.[source]?.[family])??'';
  const dirtyEnvironment=()=>interactionEditor?.dirty()||assetLoopEditor?.dirty()||fishingEditor?.dirty()||progressionEditor?.dirty()||envDrafts.size||Object.keys(eventDrafts).length||Object.keys(materialDrafts).length||Object.keys(categoryDrafts).length||Object.keys(combatDrafts).length;
  const zoneDraft=()=>envDrafts.get(envZone)||{...defaults,...env?.zones[envZone]};
  const interactionPage=()=>page==='gameplay-interactions';
  const fishingPage=()=>page==='gameplay-fishing';
  const assetLoopPage=()=>page==='environment-assets';
  const createBindingEditor=(root,onChange)=>window.game1SoundBindingEditor?.({
    root,approved,isPending,preview:id=>previewLibrary(id,envStatus),stopPreview:stopAudio,
    onChange,onError:message=>envStatus(message,'error'),
  });
  const interactionEditor=createBindingEditor(el('environment-fields'),dirty=>{el('environment-save').disabled=!dirty;});
  const fishingEditor=createBindingEditor(el('environment-fields'),dirty=>{el('environment-save').disabled=!dirty;});
  const assetLoopEditor=createBindingEditor(el('environment-fields'),dirty=>{el('environment-save').disabled=!dirty;});
  const progressionHost=document.createElement('div');
  progressionHost.className='sound-wide sound-progression-bindings';
  const progressionEditor=createBindingEditor(progressionHost);
  function showEnvironment(){
    if(!env)return;
    const previousEditor=el('environment-fields').querySelector('.sound-material-categories');
    if(previousEditor)categoryOpen=previousEditor.open;
    const zones=page==='environment-zones',materials=page==='environment-materials',combat=page==='environment-combat';
    el('environment-heading').textContent=assetLoopPage()?'Environment assets':fishingPage()?'Fishing':interactionPage()?'Звуки взаимодействий':zones?'Zone audio':materials?'Run · surface contact':combat?'Combat contacts':page==='gameplay-events'?'Gameplay events':'Environment events';
    const hint=el('environment-hint');
    if(hint)hint.textContent=assetLoopPage()?'Only ground_torch_XX and wall_torch_XX. Sound follows fire_bone; fireplaces and campfires are excluded. Blank = silent.':fishingPage()?'Confirmed fishing actions only. Blank = silent. Wait plays once on entering the phase.':interactionPage()?'Звуки после подтверждённого действия. Пустая строка не меняет игру.':
      'Common Library groups · only approved Audio IDs play in Runtime';
    el('environment-zone-row').hidden=!zones;
    el('environment-clear').hidden=!zones;
    el('environment-save').disabled=true;el('environment-clear').disabled=true;
    const locations=[...env.locations,...Object.keys(env.zones).filter(id=>!env.locations.some(z=>z.id===id)).map(id=>({id,name:'Deleted · '+id,ready:false}))];
    if(assetLoopPage()){
      if(!assetLoopEditor||!Array.isArray(env.assetLoopSections)||!env.assetLoops){
        el('environment-fields').replaceChildren();
        envStatus('Environment asset sound bindings require an updated Control Center Host Agent.','error');
        return;
      }
      assetLoopEditor.render(env.assetLoops,env.assetLoopSections,data);
    }else if(fishingPage()){
      if(!fishingEditor||!Array.isArray(env.fishingSections)||!env.fishing){
        el('environment-fields').replaceChildren();
        envStatus('Fishing sound bindings require an updated Control Center Host Agent.','error');
        return;
      }
      fishingEditor.render(env.fishing,env.fishingSections,data);
    }else if(interactionPage()){
      if(!interactionEditor||!Array.isArray(env.interactionSections)||!env.interactions){
        el('environment-fields').replaceChildren();
        envStatus('Для звуков взаимодействий обнови Control Center и Host Agent.','error');
        return;
      }
      interactionEditor.render(env.interactions,env.interactionSections,data);
    }else if(zones){
      if(!locations.some(z=>z.id===envZone))envZone=locations[0]?.id||'';
      el('environment-zone').innerHTML=locations.map(z=>`<option value="${escape(z.id)}">${escape(z.name)}${z.ready?'':' · unavailable'}</option>`).join('');
      el('environment-zone').value=envZone;
      const current=locations.find(z=>z.id===envZone);
      if(!current){el('environment-fields').innerHTML='<p class="sound-hint">Create a volume in Zones first, then Reload.</p>';el('environment-warnings').textContent=env.warnings.join(' · ');envStatus('No zones');return;}
      const draft=zoneDraft();
      el('environment-fields').innerHTML=Object.entries(slotTypes).map(([k,event])=>groupSelect(k,slotLabels[k],event,draft[k])).join('')+
        [['priority','Overlap priority',-100,100,1],['fade','Fade · seconds',0,10,.1],['volume','Profile volume',0,1,.05],['intervalMin','Random interval min · seconds',3,600,1],['intervalMax','Random interval max · seconds',3,600,1]].map(([k,label,min,max,step])=>`<label class="sound-field">${label}<input required type="number" data-env-field="${k}" value="${escape(draft[k])}" min="${min}" max="${max}" step="${step}"></label>`).join('');
      el('environment-save').disabled=!current.ready;
      el('environment-clear').disabled=!env.zones[envZone];
    }else if(combat){
      const pending=impactRows().reduce((n,f)=>n+combatModes.filter(m=>!impactValue(m,f)&&impactSuggestion(m,f)).length,0);
      el('environment-fields').innerHTML=`<p class="sound-hint sound-wide">Impact profiles · confirmed contacts only. Blank = silent. Registered assets use Surface Material; native parts use their Material.</p><div class="sound-wide sound-impact-wrap"><table class="sound-impact-matrix"><thead><tr><th scope="col">Material</th>${combatModes.map(m=>`<th scope="col">${impactLabel(m)}<small>${escape((env.impactProfiles[m]||[]).join(' · '))}</small></th>`).join('')}</tr></thead><tbody>${impactRows().map(f=>`<tr><th scope="row">${impactLabel(f)}</th>${combatModes.map(m=>`<td>${groupSelect(impactKey(m,f),`${impactLabel(f)} · ${impactLabel(m)}`,'hit',impactValue(m,f),'None',true)}</td>`).join('')}</tr>`).join('')}</tbody></table></div><div class="sound-wide actions"><button type="button" data-impact-suggest ${pending?'':'disabled'}>Fill matching names · ${pending}</button></div><p class="sound-hint sound-wide">Common WAV: wood_slash_hit_01.wav. Fill matches only empty cells; Save applies the draft.</p>`;
      el('environment-save').disabled=false;
    }else if(materials){
      el('environment-fields').innerHTML='<p class="sound-hint sound-wide">Common run-step groups · existing Timeline markers own timing. Blank = keep the Timeline sound. Registered assets use Surface Material; ordinary Roblox Parts use their native Material.</p>'+
        materialSources.map(source=>`<div class="sound-material-bank"><b>All surfaces</b>${env.materialFamilies.map(family=>groupSelect(`${source}:${family}`,family.charAt(0).toUpperCase()+family.slice(1),'step',materialValue(source,family),'Timeline fallback')).join('')}</div>`).join('')+categoryEditor();
      filterCategories();
      el('environment-save').disabled=false;
    }else{
      const fields=el('environment-fields');
      fields.innerHTML=eventList();
      if(page==='gameplay-events'&&Array.isArray(env.progressionSections)&&progressionEditor){
        progressionEditor.render(env.progression,env.progressionSections,data);
        fields.lastElementChild.before(progressionHost);
      }
      el('environment-save').disabled=false;
    }
    el('environment-warnings').textContent=env.warnings.join(' · ');
    envStatus('Ready');
  }
  async function refreshEnvironment(){
    const latest=await api('/environment');
    // Refresh metadata after returning from Library/Zones without overwriting dirty drafts or their revision.
    if(env&&dirtyEnvironment())env={...env,locations:latest.locations,groups:latest.groups,warnings:latest.warnings,interactionSections:latest.interactionSections,progressionSections:latest.progressionSections,fishingSections:latest.fishingSections,assetLoopSections:latest.assetLoopSections};
    else env=latest;
    showEnvironment();
  }
  async function loadEnvironment(){
    if(interactionPage()||fishingPage()||assetLoopPage()) [env,data]=await Promise.all([api('/environment'),api()]);
    else env=await api('/environment');
    interactionEditor?.clear();assetLoopEditor?.clear();fishingEditor?.clear();progressionEditor?.clear();envDrafts.clear();eventDrafts={};materialDrafts={};categoryDrafts={};combatDrafts={};showEnvironment();
  }
  el('environment-zone').onchange=e=>{envZone=e.target.value;showEnvironment();};
  el('environment-fields').onclick=e=>{if(e.target.matches('[data-impact-suggest]')){for(const f of impactRows())for(const m of combatModes){const key=impactKey(m,f),suggestion=impactSuggestion(m,f);if(!impactValue(m,f)&&suggestion)combatDrafts[key]=suggestion;}showEnvironment();return;}if(e.target.matches('[data-category-reset]')){for(const [name,family] of Object.entries(env.materialCategoryDefaults[categorySource]))categoryDrafts[`${categorySource}:${name}`]=family;showEnvironment();}};
  el('environment-fields').onkeydown=e=>{if(e.target.matches('[data-category-search]')&&e.key==='Enter')e.preventDefault();};
  el('environment-fields').oninput=e=>{if(e.target.matches('[data-category-search]')){categorySearch=e.target.value;filterCategories();return;}if(e.target.matches('[data-category-source]')){categorySource=e.target.value;showEnvironment();return;}if(e.target.matches('[data-native-category]')){categoryDrafts[`${categorySource}:${e.target.dataset.nativeCategory}`]=e.target.value;return;}const key=e.target.dataset.envField;if(!key)return;if(page==='environment-zones'){const draft=zoneDraft();draft[key]=e.target.type==='number'?e.target.valueAsNumber:e.target.value;envDrafts.set(envZone,draft);}else if(page==='environment-materials')materialDrafts[key]=e.target.value;else if(page==='environment-combat'){combatDrafts[key]=e.target.value;const btn=el('environment-fields').querySelector('[data-impact-suggest]');const n=impactRows().reduce((sum,f)=>sum+combatModes.filter(m=>!impactValue(m,f)&&impactSuggestion(m,f)).length,0);if(btn){btn.disabled=!n;btn.textContent=`Fill matching names · ${n}`;}}else eventDrafts[key]=e.target.value;};
  el('environment-refresh').onclick=()=>run(async()=>{if(dirtyEnvironment()&&!confirm('Discard unsaved environment edits?'))return;await loadEnvironment();},envStatus);
  async function saveEnvironment(clear=false){
    if(assetLoopPage()){
      if(!assetLoopEditor.dirty())return;
      env=await api('/environment',{mode:'asset-loops',profile:assetLoopEditor.profile(),revision:env.revision});
      assetLoopEditor.clear();
    }else if(fishingPage()){
      if(!fishingEditor.dirty())return;
      env=await api('/environment',{mode:'fishing',profile:fishingEditor.profile(),revision:env.revision});
      fishingEditor.clear();
    }else if(interactionPage()){
      if(!interactionEditor.dirty())return;
      env=await api('/environment',{mode:'interactions',profile:interactionEditor.profile(),revision:env.revision});
      interactionEditor.clear();
    }else if(page==='environment-zones'){
      env=await api('/environment',{mode:'zone',id:envZone,profile:clear?null:zoneDraft(),revision:env.revision});envDrafts.delete(envZone);
    }else if(page==='environment-combat'){
      const conflicts=env.mergeConflicts?.combat||{};
      const confirmMerge=Object.keys(conflicts).length>0;
      if(confirmMerge&&!confirm('Merge different Terrain / Assets sound groups? Review the selected groups and warnings.'))return;
      const confirmImpactMigration=env.impactMigration===true;
      if(confirmImpactMigration&&!confirm('Migrate Melee / Bow to Slash / Blunt / Pierce? Review the selected groups; Bow takes priority in Pierce.'))return;
      const profile=Object.fromEntries(combatModes.map(mode=>[mode,{actor:combatValue(mode,'actor'),...Object.fromEntries(materialSources.map(source=>[source,Object.fromEntries(env.materialFamilies.map(family=>[family,combatValue(mode,source,family)]))]))}]));
      env=await api('/environment',{mode:'combat',profile,confirmMerge,confirmImpactMigration,revision:env.revision});combatDrafts={};
    }else if(page==='environment-materials'){
      const confirmMerge=Object.keys(env.mergeConflicts?.materials||{}).length>0;
      if(confirmMerge&&!confirm('Merge different Terrain / Assets sound groups? Review the selected groups and warnings.'))return;
      const profile=Object.fromEntries(materialSources.map(source=>[source,Object.fromEntries(env.materialFamilies.map(family=>[family,materialValue(source,family)]))]));
      env=await api('/environment',{mode:'materials',profile,materialCategories:Object.fromEntries(categorySources.map(source=>[source,Object.fromEntries(Object.keys(env.materialCategories[source]).map(name=>[name,categoryValue(source,name)]))])),confirmMerge,revision:env.revision});materialDrafts={};categoryDrafts={};
    }else{
      // The server validates a complete event profile. Save only this page's drafts;
      // retain saved values and unsaved edits belonging to the other event page.
      const keys=pageEvents();
      const profile=Object.fromEntries(Object.keys(eventLabels).map(k=>[k,(keys.includes(k)?eventDrafts[k]:undefined)??env.events[k]??'']));
      const payload={mode:'events',profile,revision:env.revision};
      if(page==='gameplay-events')payload.equipment=Object.fromEntries(env.equipmentEvents.map(e=>[e,Object.fromEntries(env.equipmentTypes.map(k=>[k,eventDrafts[equipmentKey(e,k)]??env.equipment?.[e]?.[k]??'']))]));
      if(page==='gameplay-events'&&progressionEditor?.dirty())payload.progression=progressionEditor.profile();
      env=await api('/environment',payload);
      if(page==='gameplay-events')progressionEditor?.clear();
      for(const key of keys)delete eventDrafts[key];
      if(page==='gameplay-events')for(const event of env.equipmentEvents)for(const kind of env.equipmentTypes)delete eventDrafts[equipmentKey(event,kind)];
    }
    showEnvironment();envStatus('Saved · next Play / Runtime build','success');
  }
  el('environment-form').onsubmit=e=>{e.preventDefault();run(()=>saveEnvironment(),envStatus);};
  el('environment-clear').onclick=()=>{if(confirm('Remove audio profile? Zone geometry and audio resources are preserved.'))run(()=>saveEnvironment(true),envStatus);};
  function stop(){active=false;clearTimeout(pollTimer);pollTimer=null;window.game1SoundTimelines?.stop();stopAudio();}
  function stopAudio(){previewToken++;const a=el('player');a.pause();a.removeAttribute('src');a.load();a.hidden=true;if(url){URL.revokeObjectURL(url);url=null;}}
  function play(blob,token,onError=status){if(token!==previewToken||el('player').closest('[hidden]')?.id==='sounds-view')return;url=URL.createObjectURL(blob);const a=el('player');a.src=url;a.hidden=false;a.play().catch(e=>onError('Preview unavailable: '+e.message,'error'));}
  function visibleRows(){
    const search=el('search').value.toLowerCase(),filter=el('filter').value,state=el('state-filter').value;
    const filterOwner=el('library-owner').value;
    return data.items.filter(r=>(filterOwner==='all'||(filterOwner==='common'?!r.owner:filterOwner==='monster:'+r.owner))&&(!filter||r.events.includes(filter))&&(!state||r.state===state)&&r.filename.includes(search));
  }
  function pending(){return Array.from(new Map(visibleRows().filter(r=>r.state==='registered'&&r.sourceAvailable).map(r=>[r.sha,r])).values());}
  function accessText(r){
    const effective=approved(r)?r:r.previousApproved;
    if(!effective?.asset_id)return '';
    const receipt=data?.permissions?.entries?.[effective.asset_id];
    const prefix=approved(r)?'':'Previous Audio · ';
    return prefix+(receipt?.state==='granted'?'Access granted':receipt?.state==='failed'?'Grant failed · '+receipt.detail:'Access unverified'+(receipt?.detail?' · '+receipt.detail:''));
  }
  let permissionDraft=false;
  function renderPermissions(){
    const p=data?.permissions;if(!p)return;
    if(!permissionDraft){el('universe').value=p.universe;el('permission-auto').checked=p.automatic;}
    el('permission-count').textContent=`· ${p.confirmed}/${p.total} confirmed`;
    el('permission-grant').disabled=busy||!data.publication.configured||!p.universe||permissionDraft||p.total===p.confirmed;
    el('permission-save').disabled=busy;
    el('permission-check').disabled=busy;
  }
  function permissionRows(){
    for(const r of data.items){const n=el('list').querySelector(`[data-id="${r.id}"] [data-pub-access]`);if(n){n.textContent=accessText(r);n.hidden=!n.textContent;}}
    renderPermissions();
  }
  el('universe').oninput=el('permission-auto').onchange=()=>{permissionDraft=true;renderPermissions();};
  el('permission-save').onclick=()=>run(async()=>{
    const universe=el('universe').value.trim(),automatic=el('permission-auto').checked;
    if(automatic&&!confirm(`Automatically grant newly approved Audio assets to Universe ${universe}? Roblox grants cannot be removed.`))return;
    data.permissions=await api('/permission-settings',{universe,automatic});permissionDraft=false;permissionRows();
    el('permission-status').textContent='Saved target · '+data.permissions.universe;
  });
  el('permission-check').onclick=()=>run(async()=>{
    const fresh=await api();data.permissions=fresh.permissions;permissionRows();
    el('permission-status').textContent='Saved Open Cloud grant receipts checked. Unverified does not mean denied.';
  });
  el('permission-grant').onclick=()=>run(async()=>{
    const p=data.permissions;if(permissionDraft||!p?.universe)return;
    if(!confirm(`Grant Use access to ${p.total-p.confirmed} unverified Audio IDs for Universe ${p.universe}? This cannot be undone.`))return;
    el('permission-status').textContent='Requesting Roblox permissions…';
    try{data.permissions=await api('/permission-grant',{universe:p.universe});permissionRows();
      const details=[...new Set(Object.values(data.permissions.entries).filter(r=>r.state!=='granted'&&r.detail).map(r=>r.detail))].slice(0,3);
      el('permission-status').textContent=`${data.permissions.confirmed}/${data.permissions.total} confirmed · ${data.permissions.total-data.permissions.confirmed} unverified / failed`+(details.length?' · '+details.join('; '):'');
    }catch(error){el('permission-status').textContent=error.message;throw error;}
  });
  function render(){
    if(!data)return;
    renderPermissions();
    const rows=visibleRows();
    el('cloud').textContent=data.publication.configured?'Open Cloud ready':'Open Cloud not configured';
    el('publish-pending').disabled=busy||!data.publication.configured||!pending().length;
    el('publish-pending').title=data.publication.configured?'Publish registered WAVs in this view':'Configure Open Cloud to publish; local registration is available';
    el('publish-pending').textContent='Publish pending · '+pending().length;
    const groups=new Map();for(const r of rows){if(!groups.has(r.group))groups.set(r.group,[]);groups.get(r.group).push(r);}
    el('count').textContent=`${groups.size} ${groups.size===1?'group':'groups'} · ${rows.length} ${rows.length===1?'variant':'variants'}`;
    el('list').innerHTML=Array.from(groups.values(),items=>`<details class="sound-group" open><summary>${escape(groupName(items[0]))} · ${items.length} · ${items[0].owner?'Unique':'Common'} <span class="sound-event">${escape(items[0].event)}</span></summary>${items.map(r=>`<div class="sound-row" data-id="${r.id}"><div><b>${escape(r.filename)}</b> <span class="pill" data-pub-state>${escape(r.state)}${r.moderation?' · '+escape(r.moderation):''}</span> <span class="sound-event">${escape(r.event)}</span></div><small data-pub-meta>${r.duration.toFixed(2)} s · ${r.rate} Hz ${r.asset_id?' · Audio ID '+escape(r.asset_id):''}${escape(previousLabel(r))}${r.sourceAvailable?'':' · Source missing'}</small><small data-pub-access ${accessText(r)?'':'hidden'}>${escape(accessText(r))}</small><div data-pub-error ${r.error?'':'hidden'}>${escape(r.error||'')}</div><div class="actions"><button data-action="preview" ${r.sourceAvailable?'':'disabled'}>Play</button>${r.state==='registered'?`<button data-action="publish" ${data.publication.configured&&r.sourceAvailable?'':'disabled'}>Publish</button>`:r.operation||r.asset_id?'<button data-action="refresh">Check Roblox</button>':''}<button data-action="move">Reassign…</button></div><div class="sound-move" hidden><label class="sound-field">Owner<select data-move="owner"><option value="">Common · shared</option>${allOwners().map(m=>`<option value="${escape(m.slug)}" ${r.owner===m.slug?'selected':''}>${escape(m.name)} · ${escape(m.filePrefix||m.slug)}</option>`).join('')}</select></label><label class="sound-field">Sound name<input data-move="name" value="${escape(r.name)}" placeholder="Optional for Unique"></label><label class="sound-field">Variant<input type="number" min="1" max="999" data-move="variant" value="${r.variant}"></label><div class="actions"><button data-action="move-save" class="primary">Save owner</button><button data-action="move-cancel">Cancel</button></div><small data-move-feedback role="status"></small></div><details><summary>Playback / additional tags</summary><div class="character-grid"><label>Volume<input data-profile="volume" type="number" min="0" max="1" step=".05" value="${r.profile.volume}"></label><label>Distance · studs<input data-profile="distance" type="number" min="1" max="300" value="${r.profile.distance}"></label><label>Pitch ± %<input data-profile="pitch" type="number" min="0" max="20" value="${r.profile.pitch}"></label></div><div class="sound-tags">${choices(data.events.filter(e=>e!==r.event),r.events)}</div><button data-action="save">Save settings</button></details></div>`).join('')}</details>`).join('')||'<div class="sound-empty"><strong>'+ (data.items.length>0?'No matching sounds':'Your sound library is empty') +'</strong><p>'+ (data.items.length?'Change the filters or register a sound for this library.':'Choose a WAV, register it locally, then publish when ready.') +'</p></div>';
    el('submit').disabled=busy;filename();
  }
  async function load(prefer=false){
    const fresh=await api(), first=!data;data=fresh;
    const oldOwner=owner(), oldFilter=el('library-owner').value;
    const options=ownerOptions(allOwners());
    el('owner').innerHTML='<option value="">Common · shared</option>'+options;
    // Never silently register a staged WAV under Common if its selected owner disappeared.
    if(oldOwner&&!allOwners().some(m=>m.slug===oldOwner))el('owner').insertAdjacentHTML('beforeend',`<option value="${escape(oldOwner)}" disabled>Unavailable · ${escape(oldOwner)}</option>`);
    el('owner').value=oldOwner;
    updateBindingOwners();
    const owners=new Map(allOwners().map(m=>[m.slug,m.name]));for(const row of data.items)if(row.owner&&!owners.has(row.owner))owners.set(row.owner,row.owner);
    el('library-owner').innerHTML='<option value="all">All owners</option><option value="common">Common · shared</option>'+Array.from(owners,([slug,name])=>`<option value="monster:${escape(slug)}">${escape(name)} · ${escape(slug)}</option>`).join('');
    el('library-owner').value=[...el('library-owner').options].some(o=>o.value===oldFilter)?oldFilter:'all';
    if(first){el('event').innerHTML='<option value="">Choose event</option>'+eventOptions();el('filter').innerHTML='<option value="">All events</option>'+eventOptions();updateTags(true);}
    renderNavigation();render();if(page==='mixer'){if(!mix)await loadMixer();}else if(profilePage(page)){await refreshEnvironment();}else syncTimeline(prefer);schedulePoll();
  }
  async function run(fn,onError=status){if(busy){onError('Another sound operation is running.','error');return;}busy=true;el('submit').disabled=true;try{renderPermissions();await fn();}catch(e){onError(e.message||String(e),'error');}finally{busy=false;el('submit').disabled=false;if(data){filename();el('publish-pending').disabled=!data.publication.configured||!pending().length;renderPermissions();}}}
  function readFile(file){return new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(String(reader.result).split(',')[1]);reader.onerror=()=>reject(Error('Could not read WAV'));reader.readAsDataURL(file);});}
  function fillFromFile(matchRegistered=false){
    const f=el('file').files[0];if(!data)return;if(!f){clearDraft();return;}
    if(batchFiles().length>1){fillBatch(matchRegistered);return;}
    stopAudio();
    const exact=matchRegistered&&data.items.find(r=>r.filename.toLowerCase()===f.name.toLowerCase()&&(!r.owner||allOwners().some(m=>m.slug===r.owner)));
    if(exact)el('owner').value=exact.owner;
    const parsed=exact?{name:exact.name,event:exact.event,variant:exact.variant}:infer(f.name,true);
    el('name').value=parsed.name;el('event').value=parsed.event;el('variant').value=parsed.variant?Number(parsed.variant):'';
    updateTags(true);el('source').hidden=false;el('source-name').textContent=f.name;el('source-meta').textContent=`${(f.size/1024).toFixed(1)} KiB · local source`;
    el('inference').textContent=parsed.event?`Detected event: ${parsed.event}.`+(parsed.variant?' Variant detected.':' Variant will be assigned automatically.'):parsed.ambiguous?'Several events in filename. Choose the intended event.':'No known event in filename. Choose it once.';
    filename();const wrong=mismatch();feedback(wrong||(owner()&&!sourceOwner(f.name).slug?'No registered monster prefix detected. The selected owner will be applied.':'Review the canonical name and register locally.'),wrong?'error':'');
  }
  function normalizeName(){
    if(!data||batchFiles().length>1)return;
    // Existing catalog names are canonical; do not strip an event token from them.
    if(selectedCollision()){filename();return;}
    const parsed=infer(el('name').value);
    // Never override a deliberate event selection. Strip a redundant matching suffix/token.
    if(parsed.name&&parsed.event&&(!el('event').value||el('event').value===parsed.event)){
      el('name').value=parsed.name;if(!el('event').value){el('event').value=parsed.event;updateTags();}
    }else el('name').value=normalize(el('name').value);
    filename();
  }
  window.game1SoundsLoad=()=>{active=true;return run(async()=>{await load();status('Ready · '+(data.publication.configured?'Open Cloud configured':'Configure Open Cloud to publish'));});};
  window.game1SoundsStop=stop;
  async function previewLibrary(id,onError=status){
    stopAudio();
    const token=previewToken, r=await api('/preview?id='+encodeURIComponent(id));
    const bytes=Uint8Array.from(atob(r.wav),c=>c.charCodeAt(0));
    play(new Blob([bytes],{type:'audio/wav'}),token,onError);
  }
  window.game1SoundsPreview=previewLibrary;
  el('refresh').onclick=window.game1SoundsLoad;
  el('publish-pending').onclick=()=>run(async()=>{const rows=pending();for(let i=0;i<rows.length;i++){status(`Publishing ${i+1}/${rows.length} · ${rows[i].filename}`);const r=await api('/publish',{id:rows[i].id});if(r.state==='uncertain'||r.state==='failed'){await load();throw Error(r.error||r.state);}}await load();status('Submitted · checking Roblox automatically');});
  document.querySelectorAll('#sounds-view [data-sound-page]').forEach(button=>{button.onclick=()=>switchPage(button.dataset.soundPage);});
  el('owner').onchange=()=>{if(data){if(el('file').files[0])fillFromFile();else filename();}};
  el('binding-owner').onchange=()=>{if(window.game1SoundTimelines&&!window.game1SoundTimelines.canSwitch()){el('binding-owner').value=window.game1SoundTimelines.owner();return;}lastBinding[bindingType()]=bindingOwner();stopAudio();syncTimeline();};
  el('library-owner').onchange=render;el('search').oninput=render;el('filter').onchange=render;el('state-filter').onchange=render;
  el('name').oninput=filename;el('name').onblur=normalizeName;el('event').onchange=()=>{updateTags();filename();};el('variant').oninput=filename;el('extra').onchange=()=>{el('tag-count').textContent=checked(el('extra')).length?`· ${checked(el('extra')).length} selected`:'';};el('clear').onclick=()=>{if(!busy&&data)clearDraft();};
  el('file').onchange=()=>fillFromFile(true);el('drop').ondragover=e=>e.preventDefault();el('drop').ondrop=e=>{e.preventDefault();if(busy||!e.dataTransfer.files.length)return;el('file').files=e.dataTransfer.files;fillFromFile(true);};
  el('local-preview').onclick=()=>{const f=el('file').files[0];if(f){stopAudio();play(f,previewToken,feedback);}else feedback('Choose a WAV first','error');};
  el('register').onsubmit=e=>{
    e.preventDefault();
    run(async()=>{
      if(!data)throw Error('Catalog is not loaded. Click Refresh.');
      if(batchFiles().length>1){await submitBatch();return;}
      normalizeName();
      const f=el('file').files[0],name=el('name').value,event=el('event').value,variant=el('variant').value;
      function invalid(field,message){el(field).focus();throw Error(message);}
      if(!f||!f.size||f.size>20*1024*1024||!f.name.toLowerCase().endsWith('.wav'))invalid('file','Choose a non-empty WAV up to 20 MiB.');
      if((!name&&!owner())||(name&&(!/^[a-z0-9]+(?:_[a-z0-9]+)*$/.test(name)||name.length>64)))invalid('name','Enter a sound name (lowercase letters, digits and underscores).');
      if(!data.events.includes(event))invalid('event','Choose the sound event.');
      if(variant&&(!/^\d{1,3}$/.test(variant)||Number(variant)<1||Number(variant)>999))invalid('variant','Variant must be 1–999 or empty for Auto.');
      if(owner()&&!allOwners().some(m=>m.slug===owner()))invalid('owner','Choose an available owner.');
      const wrong=mismatch();if(wrong)invalid('owner',wrong);
      const payload={owner:owner(),name,event,variant,sourceFilename:f.name,events:checked(el('extra'))};
      const collision=selectedCollision();
      if(collision?.replaceable){
        if(!confirm(`Replace ${collision.filename}? Existing bindings, tags and playback settings will be preserved. Approved audio stays active until the new version is approved. Publish separately.`)){feedback('Replacement cancelled.');return;}
        payload.replace={id:collision.id,sha:collision.sha};
      }
      feedback(payload.replace?'Replacing WAV locally…':'Registering WAV locally…','busy');el('submit').textContent=payload.replace?'Replacing…':'Registering…';
      payload.wav=await readFile(f);
      const result=await api('/register',payload);
      // A successful POST is already durable even if the follow-up refresh fails.
      clearDraft();el('library-owner').value='all';el('search').value='';el('filter').value=event;el('state-filter').value='';
      const message=(result.replaced?'Replaced · ':result.existing?'Already registered · ':'Registered · ')+result.filename+' · Publish separately.'+(result.conversion?' Converted: '+result.conversion+'.':'');
      feedback(message,'success');
      latestId=result.id;try{await load(true);}catch(error){feedback(message+' Library refresh failed: '+error.message,'error');}
      if(result.exportWarnings?.length)status(result.exportWarnings.join('; '),'error');
    },feedback);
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
        // Refresh authoritative replaceability after moderation (including other creators).
        r.replaceable=result.replaceable===true;
        const row=el('list').querySelector(`[data-id="${r.id}"]`);if(!row)continue;
        row.querySelector('[data-pub-state]').textContent=r.state+(r.moderation?' · '+r.moderation:'');
        row.querySelector('[data-pub-meta]').textContent=`${r.duration.toFixed(2)} s · ${r.rate} Hz`+(r.asset_id?' · Audio ID '+r.asset_id:'')+previousLabel(r)+(r.sourceAvailable?'':' · Source missing');
        const err=row.querySelector('[data-pub-error]');err.textContent=r.error||'';err.hidden=!r.error;
      }
      if(result.permissions){data.permissions=result.permissions;permissionRows();}
      filename();window.game1SoundTimelines?.updateCatalog(data);
      if(result.state!==previous||result.moderation!==previousModeration||result.exportWarnings?.length||result.permissionWarning)status(result.permissionWarning||result.exportWarnings?.join('; ')||'Roblox publication updated');
    }catch(error){pollDelay=Math.min(60000,pollDelay*2);status('Roblox status check will retry · '+error.message,'error');}
    finally{pollInFlight=false;schedulePoll();}
  }
  el('list').onclick=e=>{const b=e.target.closest('button[data-action]');if(!b)return;const row=b.closest('[data-id]'),id=Number(row.dataset.id),action=b.dataset.action;run(async()=>{if(action==='move'){const panel=row.querySelector('.sound-move');panel.hidden=false;const item=data.items.find(r=>r.id===id);const hit=sourceOwner(item.name);if(hit.slug&&hit.slug!==item.owner){panel.querySelector('[data-move=owner]').value=hit.slug;panel.querySelector('[data-move=name]').value=item.name.slice(hit.prefix.length).replace(/^_/,'');}return;}
    if(action==='move-cancel'){row.querySelector('.sound-move').hidden=true;return;}
    if(action==='move-save'){
      const field=k=>row.querySelector(`[data-move=${k}]`), output=row.querySelector('[data-move-feedback]');
      if(window.game1SoundTimelines?.hasDraft()||dirtyEnvironment()){output.textContent='Save or discard the unsaved sound bindings before reassigning resources.';output.dataset.kind='error';return;}
      try{const result=await api('/reassign',{id,owner:field('owner').value,name:normalize(field('name').value),variant:field('variant').value});latestId=id;el('library-owner').value='all';el('search').value='';el('filter').value=result.event;el('state-filter').value='';await load(true);status('Reassigned · '+result.filename+' · existing audio preserved','success');}catch(error){output.textContent=error.message;output.dataset.kind='error';}return;
    }
    if(action==='preview'){await previewLibrary(id);return;}if(action==='save'){const profile=Object.fromEntries(Array.from(row.querySelectorAll('[data-profile]'),n=>[n.dataset.profile,n.value]));const result=await api('/save',{id,profile,events:checked(row)});await load();status('Saved'+(result.exportWarnings?.length?' · '+result.exportWarnings.join('; '):''));return;}status('Roblox · '+action);const r=await api('/'+action,{id});await load();status(r.state+(r.error?' · '+r.error:'')+(r.moderation?' · '+r.moderation:'')+(r.exportWarnings?.length?' · '+r.exportWarnings.join('; '):''));});};
})();
