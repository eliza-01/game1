(() => {
  'use strict';
  const el=id=>document.getElementById('sound-timeline-'+id), esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const clone=v=>JSON.parse(JSON.stringify(v));
  let catalog=null, data=null, owner='', key='', draft=null, events={}, session='', poll=null, revision=-1, busy=false, loading=0, dirty=false, eventDirty=false, sessionEpoch=0;
  const openedOverrides=new Map();
  const status=t=>el('status').textContent=t;
  async function api(path,body){const r=await fetch(path,body===undefined?{}:{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});const j=await r.json();if(!r.ok)throw Error(j.error||`HTTP ${r.status}`);return j;}
  const route=(path,body)=>api('/api/sounds/'+path,body);
  function stop(){sessionEpoch++;if(poll)clearInterval(poll);poll=null;session='';revision=-1;}
  function change(){dirty=true;stop();renderPicker();}
  const rowOwner=c=>c.owner||c.subjectId;
  const timedEvents=()=>selected()?.subjectType&&selected().subjectType!=="monsters"?(data.actorTimedEvents||data.timedEvents):data.timedEvents;
  function selected(){return data?.clips.find(c=>c.key===key);}
  function choices(event){const rows=(catalog?.items||[]).filter(r=>(!r.owner||r.owner===owner)&&r.events.includes(event));const groups=new Map();for(const r of rows)if(!groups.has(r.group))groups.set(r.group,[]);for(const r of rows)groups.get(r.group).push(r);return groups;}
  const slotEvents=slot=>({walk:['step'],run:['step'],swim_move:['swim'],swim_idle:['idle'],swim_death:['death','fall'],attack:['attack','release'],jump_start:['jump'],jump_loop:['jump'],jump_end:['land'],land:['land'],death:['death','fall'],idle:['idle'],idle_special:['idle'],combat_idle:['combatidle'],combatidle:['combatidle']}[slot]||[]);
  function recent(event){return [...(catalog?.items||[])].filter(r=>(!r.owner||r.owner===owner)&&(!event||r.events.includes(event))).sort((a,b)=>b.id-a.id)[0];}
  function clipFor(item,rows){if(!item)return rows.find(c=>c.animationAssetId)||rows[0];const matches=rows.filter(c=>slotEvents(c.slot).includes(item.event));return matches.find(c=>c.animationAssetId)||matches[0]||rows.find(c=>c.animationAssetId)||rows[0];}
  function defaultCue(){const preferred=slotEvents(selected()?.slot).filter(e=>timedEvents().includes(e));const eligible=[...(catalog?.items||[])].filter(r=>(!r.owner||r.owner===owner)&&preferred.some(e=>r.events.includes(e))).sort((a,b)=>b.id-a.id)[0];const item=eligible||[...(catalog?.items||[])].filter(r=>(!r.owner||r.owner===owner)&&timedEvents().some(e=>r.events.includes(e))).sort((a,b)=>b.id-a.id)[0];const event=(item&&((preferred.includes(item.event)?item.event:preferred.find(e=>item.events.includes(e)))||(timedEvents().includes(item.event)?item.event:timedEvents().find(e=>item.events.includes(e)))))||preferred[0]||timedEvents()[0];return {event,group:item?.group||'',variant:'',gain:1};}
  function options(values,current,empty){const list=Array.from(values);let text=empty===undefined?'':`<option value="">${esc(empty)}</option>`;if(current&&!list.some(([v])=>v===current))text+=`<option value="${esc(current)}" selected>Unavailable · ${esc(current)}</option>`;return text+list.map(([v,label])=>`<option value="${esc(v)}" ${v===current?'selected':''}>${esc(label)}</option>`).join('');}
  function cueFields(cue,empty='Choose sound',label='Sound group',groups=choices(cue.event),compact=false){const rows=groups.get(cue.group)||[], disabled=compact&&!cue.group?'disabled':'';return `<label><span>${label}</span><select data-cue="group" aria-label="${label}">${options(Array.from(groups,([g,r])=>[g,`${r[0].filename.replace(/_\d{2,3}\.wav$/i,'')} · ${r[0].owner?'Unique':'Common'} · ${r.length}`]),cue.group,empty)}</select></label><label><span>Variant</span><select data-cue="variant" aria-label="Variant" ${disabled}>${options(rows.map(r=>[r.filename,r.filename]),cue.variant,'Random variants')}</select></label><label><span>Volume ×</span><input ${disabled} aria-label="Volume multiplier" data-cue="gain" type="number" min="0" max="2" step=".05" value="${cue.gain??1}"></label><button data-audition type="button" title="Play WAV">${compact?'Play':'Play WAV'}</button>`;}
  function supportsOverrides(m){return selected()?.subjectType==='characters'&&(data?.overrideEvents||[]).includes(m.event);}
  function overrideFields(m){if(!supportsOverrides(m))return '';const values=m.weaponOverrides||{},groups=choices(m.event);return `<details class="sound-cue-overrides" data-override-panel="${esc(m.id)}" ${(openedOverrides.get(m.id)??(Object.keys(values).length>0))?'open':''}><summary>Weapon overrides · ${Object.keys(values).length} / ${(data.overrideWeapons||[]).length}</summary><div class="sound-override-head" aria-hidden="true"><span>Weapon</span><span>Sound group</span><span>Variant</span><span>Volume ×</span><span></span></div>${(data.overrideWeapons||[]).map(w=>{const c=values[w]||{group:'',variant:'',gain:1};return `<div class="sound-override-row${c.group?' is-custom':''}" data-weapon="${esc(w)}"><strong>${esc(w)}</strong>${cueFields({...c,event:m.event},'Use Default','Sound group',groups,true)}</div>`;}).join('')}</details>`;}
  function renderTrack(){const row=selected();if(!row||!draft){el('track').innerHTML='';return;}el('track').innerHTML=`<div class="sound-cue-ruler">${Array.from({length:5},(_,i)=>`<span style="left:${i*25}%">${draft.duration?(draft.duration*i/4).toFixed(2)+'s':i*25+'%'}</span>`).join('')}</div>${Object.entries(row.combatEvents||{}).map(([name,e])=>`<i class="sound-cue-hit" style="left:${Number(e.normalizedTime)*100}%" title="${esc(name)} (read-only)"></i>`).join('')}${draft.markers.map((m,i)=>`<button type="button" class="sound-cue-point" data-point="${i}" style="left:${Number(m.normalizedTime)*100}%" title="${esc(m.event)} ${(100*m.normalizedTime).toFixed(1)}%"></button>`).join('')}`;el('track').querySelectorAll('[data-point]').forEach(b=>b.onclick=()=>{const r=el('markers').querySelector(`[data-marker="${b.dataset.point}"]`);r?.scrollIntoView({block:'nearest'});r?.querySelector('[data-time]')?.focus();});el('combat').textContent=Object.entries(row.combatEvents||{}).map(([k,v])=>`${k} ${(100*v.normalizedTime).toFixed(1)}% · read only`).join(' / ');}
  const categoryLabels={attack:'Attack',combat:'Combat stance',movement:'Movement',skill:'Skills',fishing:'Fishing',social:'Emotes and social',base:'Base'};
  const weaponLabels={'1hs':'1HS','2hs':'2HS',dualswords:'Dual swords',hands:'Hands',bow:'Bow',dagger:'Dagger'};
  const weaponLabel=v=>weaponLabels[v]||v;
  function categoryFor(c){
    if(c.scope==='skill'||c.scope==='fishing')return c.scope;
    if(c.scope==='emotions'||c.scope==='social')return 'social';
    if(c.slot==='attack')return 'attack';
    if(c.slot==='combat_idle'||c.slot==='combatidle')return 'combat';
    if(c.sharedRun||/^(walk|run|sprint|swim|jump|land|fall)(_|$)/.test(c.slot))return 'movement';
    return 'base';
  }
  const optionRender=new WeakMap();
  function setOptions(node,markup,value){
    if(optionRender.get(node)!==markup){node.innerHTML=markup;optionRender.set(node,markup);}
    if(node.value!==value)node.value=value;
  }
  function clipLabel(c){return c.sharedRun?`Run (shared lower: ${c.runWeapons.join(' / ')})`:`${c.weaponSet?weaponLabel(c.weaponSet)+' / ':''}${c.slot} ${c.variant} / ${c.clipName}${c.animationAssetId?'':' (unpublished)'}`;}
  function renderPicker(){
    const rows=data.clips.filter(c=>rowOwner(c)===owner),row=selected();
    const category=el('category'),weapon=el('weapon'),search=el('search'),clip=el('clip');
    const useFilters=rows.some(c=>c.subjectType==='characters');
    el('filters').hidden=!useFilters;
    let visible=rows;
    if(useFilters){
      const ids=new Set(rows.map(categoryFor));
      const cat=ids.has(category.value)?category.value:'';
      setOptions(category,options(Object.entries(categoryLabels).filter(([id])=>ids.has(id)),cat,'All categories'),cat);
      if(cat)visible=visible.filter(c=>categoryFor(c)===cat);
      const arms=cat?[...new Set(visible.map(c=>c.weaponSet).filter(Boolean))].sort():[];
      const arm=arms.includes(weapon.value)?weapon.value:'';
      el('weapon-field').hidden=!arms.length;
      setOptions(weapon,options(arms.map(id=>[id,weaponLabel(id)]),arm,'All weapons'),arm);
      if(arm)visible=visible.filter(c=>c.weaponSet===arm);
      const query=search.value.trim().toLowerCase();
      if(query)visible=visible.filter(c=>[c.clipName,c.slot,c.weaponSet,weaponLabel(c.weaponSet),categoryLabels[categoryFor(c)]].filter(Boolean).join(' ').toLowerCase().includes(query));
      el('clear-filters').disabled=!(cat||arm||query);
    }
    const hiddenCurrent=!!row&&!visible.some(c=>c.key===key);
    const list=visible.map(c=>[c.key,clipLabel(c)]);
    if(hiddenCurrent)list.unshift([key,`Editing: ${clipLabel(row)} (outside filters)`]);
    setOptions(clip,options(list,key,visible.length?'Select animation':'No matching animations'),key);
    el('filter-status').textContent=useFilters?(!visible.length?'No matching animations. Reset filters or change your search.':`${visible.length} of ${rows.length} animations`)+(hiddenCurrent?' Current timeline stays open.':''):'';
    el('selection').textContent=row?`${categoryLabels[categoryFor(row)]}${row.weaponSet?' / '+weaponLabel(row.weaponSet):''} / ${row.clipName}${dirty?' / Unsaved changes':''}`:'Select an animation to begin.';
  }
  function render(){if(!data||!owner)return;el('content').hidden=false;renderPicker();const row=selected();el('duration').value=draft?.duration||'';el('duration').disabled=!draft;el('add').disabled=!draft||draft.markers.length>=32;el('open').disabled=!row||!row.modelAssetId||!row.animationAssetId;el('save').disabled=!draft;el('markers').innerHTML=draft?draft.markers.map((m,i)=>`<div class="sound-cue-row" data-marker="${i}"><div class="character-grid sound-marker-fields"><label><span>Event</span><select data-cue="event">${options(timedEvents().map(e=>[e,e]),m.event)}</select></label><label><span>Time %</span><input data-time type="number" min="0" max="99.9999" step=".1" value="${Number((m.normalizedTime*100).toFixed(4))}"></label>${cueFields(m,'Choose sound',supportsOverrides(m)?'Sound group · Default':'Sound group')}<button type="button" data-remove>Remove</button></div>${overrideFields(m)}</div>`).join(''):'<p class="muted">Choose an animation.</p>';el('events').innerHTML=data.gameplayEvents.map(event=>{const m=events[event]||{event,group:'',variant:'',gain:1};return `<details class="sound-cue-row" data-event="${esc(event)}" ${m.group?'open':''}><summary>${esc(event)} · ${m.group?esc(m.group.split(':')[1]||m.group.split(':')[0]):'unassigned'}</summary><div class="character-grid">${cueFields(m)}</div></details>`;}).join('');renderTrack();}
  function select(k){stop();if(k!==key)openedOverrides.clear();key=k;const row=selected();draft=row?clone(data.bindings[k]||{duration:row.duration||0,markers:[]}):null;dirty=false;render();}
  async function refresh(preserve=true,preferred=null){const ticket=++loading, target=owner;const result=await route('timelines');if(ticket!==loading||target!==owner||!owner)return;data=result;const exists=data.clips.some(c=>c.key===key&&rowOwner(c)===owner);if(!preserve||!eventDirty)events=clone(data.events[owner]||{});if(!exists||!preserve||!draft||!dirty){const rows=data.clips.filter(c=>rowOwner(c)===owner);const hint=preferred&&(!preferred.owner||preferred.owner===owner)?preferred:null;select((hint&&!dirty?clipFor(hint,rows)?.key:exists?key:clipFor(recent(),rows)?.key)||'');}else render();status(data.warnings.length?data.warnings.join(' · '):'Ready');}
  async function run(fn){if(busy)return;busy=true;try{await fn();}catch(e){status(e.message);}finally{busy=false;}}
  function cueChanged(e,container,cue,isMarker){const prop=e.target.dataset.cue;if(prop){if(prop==='gain')cue.gain=Number(e.target.value);else cue[prop]=e.target.value;if(prop==='event'){cue.group=recent(cue.event)?.group||'';cue.variant='';delete cue.weaponOverrides;}if(prop==='group')cue.variant='';}else if(e.target.matches('[data-time]')){cue.normalizedTime=Math.max(0,Math.min(.999999,Number(e.target.value)/100));}else return;if(isMarker)change();else{eventDirty=true;events[cue.event]=cue;}render();}
  function audition(cue){const rows=choices(cue.event).get(cue.group)||[];const candidates=rows.filter(r=>r.sourceAvailable&&(!cue.variant||r.filename===cue.variant));if(!candidates.length){status('No local WAV for this selection');return;}run(()=>window.game1SoundsPreview(candidates[Math.floor(Math.random()*candidates.length)].id));}
  async function pollState(){const id=session;if(!id)return;try{const result=await api('/api/timelines/editor-state?session='+encodeURIComponent(id));if(session!==id)return;if(result.revision!==revision){revision=result.revision;draft.duration=Number(result.duration||0);for(const m of draft.markers)if(result.events[m.id])m.normalizedTime=result.events[m.id].normalizedTime;dirty=true;render();status('Studio markers received · Save sound timeline');}}catch(e){if(session===id){stop();status(e.message);}}}
  el('category').onchange=()=>{el('weapon').value='';if(data)renderPicker();};
  el('weapon').onchange=el('search').oninput=()=>{if(data)renderPicker();};
  el('clear-filters').onclick=()=>{el('category').value='';el('weapon').value='';el('search').value='';if(data)renderPicker();};
  el('clip').onchange=()=>{if(dirty&&!confirm('Discard unsaved sound timeline?')){el('clip').value=key;return;}select(el('clip').value);};
  el('duration').onchange=()=>{if(draft){draft.duration=Number(el('duration').value);change();renderTrack();}};
  el('refresh').onclick=()=>run(async()=>{if((dirty||eventDirty)&&!confirm('Discard unsaved sound bindings?'))return;stop();dirty=false;eventDirty=false;await refresh(false);});
  el('add').onclick=()=>{if(!draft||draft.markers.length>=32)return;draft.markers.push({id:'m'+Date.now().toString(36)+Math.random().toString(36).slice(2,8),...defaultCue(),normalizedTime:0});change();render();};
  el('markers').addEventListener('toggle',e=>{if(e.target.isConnected&&e.target.matches('[data-override-panel]'))openedOverrides.set(e.target.dataset.overridePanel,e.target.open);},true);
  el('markers').onchange=e=>{const row=e.target.closest('[data-marker]');if(!row||!draft)return;const m=draft.markers[Number(row.dataset.marker)],w=e.target.closest('[data-weapon]')?.dataset.weapon;if(!w){cueChanged(e,row,m,true);return;}const prop=e.target.dataset.cue;if(!prop||!supportsOverrides(m))return;const overrides=m.weaponOverrides||(m.weaponOverrides={});const cue=overrides[w]||{group:'',variant:'',gain:1};if(prop==='group'){cue.group=e.target.value;cue.variant='';}else if(prop==='variant')cue.variant=e.target.value;else if(prop==='gain')cue.gain=Number(e.target.value);if(cue.group)overrides[w]=cue;else delete overrides[w];openedOverrides.set(m.id,true);change();render();};
  el('markers').onclick=e=>{const summary=e.target.closest('[data-override-panel] > summary');if(summary)openedOverrides.set(summary.parentElement.dataset.overridePanel,!summary.parentElement.open);const row=e.target.closest('[data-marker]');if(!row||!draft)return;const i=Number(row.dataset.marker);if(e.target.closest('[data-remove]')){draft.markers.splice(i,1);change();render();}else if(e.target.closest('[data-audition]')){const m=draft.markers[i],w=e.target.closest('[data-weapon]')?.dataset.weapon;audition(w&&m.weaponOverrides?.[w]?{...m.weaponOverrides[w],event:m.event}:m);}};
  el('events').onchange=e=>{const row=e.target.closest('[data-event]');if(row){const event=row.dataset.event;cueChanged(e,row,events[event]||{event,group:'',variant:'',gain:1},false);}};
  el('events').onclick=e=>{const row=e.target.closest('[data-event]');if(row&&e.target.closest('[data-audition]'))audition(events[row.dataset.event]||{event:row.dataset.event});};
  el('open').onclick=()=>run(async()=>{if(!draft)return;stop();const target=key,epoch=sessionEpoch;status('Opening Studio…');const result=await route('timeline-open',{key,...clone(draft)});if(key!==target||!owner||epoch!==sessionEpoch)return;session=result.session.sessionId;revision=-1;await pollState();if(session&&epoch===sessionEpoch)poll=setInterval(pollState,700);});
  el('save').onclick=()=>run(async()=>{if(!draft)return;if(session)await pollState();const target=key;const merge=selected()?.runMergeReview===true;if(merge&&!confirm('Replace the previous weapon Run timelines with this shared Run?'))return;const result=await route('timeline-save',{key,...clone(draft),confirmRunMerge:merge});if(key!==target)return;stop();data=result;dirty=false;draft=clone(data.bindings[key]||{duration:draft.duration,markers:[]});render();status('Saved · Rojo Sync before Play'+(data.warnings.length?' · '+data.warnings.join(' · '):''));});
  el('save-events').onclick=()=>run(async()=>{const target=owner;const result=await route('event-save',{owner,events:Object.values(events).filter(e=>e.group)});if(owner!==target)return;data=result;eventDirty=false;events=clone(data.events[owner]||{});render();status('Saved gameplay sounds · Rojo Sync before Play'+(data.warnings.length?' · '+data.warnings.join(' · '):''));});
  window.game1SoundTimelines={context(next,nextOwner,preferred=null){catalog=next;if(nextOwner!==owner){stop();openedOverrides.clear();owner=nextOwner;key='';draft=null;events={};dirty=false;eventDirty=false;data=null;loading++;}el('content').hidden=!data||!owner;el('refresh').disabled=!owner;if(owner){status('Loading bindings…');refresh(true,preferred).catch(e=>status(e.message));}else status('No animated actors registered.');},updateCatalog(next){catalog=next;},stop,owner:()=>owner,hasDraft:()=>dirty||eventDirty||busy,canSwitch:()=>!busy&&(!(dirty||eventDirty)||confirm("Discard unsaved sound bindings?"))};
})();
