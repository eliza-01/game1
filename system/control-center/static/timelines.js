const timelineState = {
  data:null, subjectType:'characters', subjectId:'', clipId:'', drafts:new Map(),
  session:null, pollTimer:null, opening:null, saving:null, load:null, dataVersion:0, selectionVersion:0,
};
const timelineVisible = () => !$('timelines-view').hidden;
const timelineItems = () => (timelineState.data?.items || []).filter(r=>r.subjectType===timelineState.subjectType && r.subjectId===timelineState.subjectId);
const timelineSelected = () => timelineItems().find(r=>r.clipId===timelineState.clipId) || null;
const timelineCloneEvents = events => JSON.parse(JSON.stringify(events || {}));
const timelineValidDuration = n => Number.isFinite(n) && n > 0 && n <= 600;
const timelineValidPoint = n => Number.isFinite(n) && n >= 0 && n <= 1;
const timelineAssetsReady = row => /^\d+$/.test(row.modelAssetId || '') && /^\d+$/.test(row.animationAssetId || '');

function timelineStatus(title,text,error=false) {
  const box=$('timeline-status');
  box.className='status-box'+(error?' blocked':'');
  box.innerHTML=`<strong>${esc(title)}</strong><span>${esc(text)}</span>`;
}

function timelineCatalog(row) {
  return row.eventCatalog?.length ? row.eventCatalog : timelineState.data?.eventCatalogs?.[row.subjectType] || [];
}

function timelineHostReady(row) {
  // A stale Host silently drops HitFirst from these two rows on read and save.
  if(!/^human_(male|female)__weapon__hands__attack__01$/.test(row?.clipId || ''))return true;
  return Array.isArray(row.eventCatalog) && ['HitFirst','HitEnd'].every(n=>row.eventCatalog.some(e=>e.name===n));
}

function timelineEntry(row) {
  if(!timelineState.drafts.has(row.clipId))timelineState.drafts.set(row.clipId,{
    duration:Number(row.duration || 0), events:timelineCloneEvents(row.events),
    manualDuration:false, manualEvents:new Set(), version:0,
  });
  return timelineState.drafts.get(row.clipId);
}

function timelineCanSave(row,entry) {
  if(!row || !entry || !timelineHostReady(row) || !timelineAssetsReady(row) || !timelineValidDuration(entry.duration))return false;
  const names=timelineCatalog(row).map(def=>def.name), points=entry.events;
  return names.length>0 && names.every(name=>timelineValidPoint(points[name]?.normalizedTime))
    && (!names.includes('HitFirst') || names.includes('HitEnd') && points.HitFirst.normalizedTime<points.HitEnd.normalizedTime);
}

function timelineDescribe() {
  const row=timelineSelected(), entry=row && timelineEntry(row);
  if(!row){timelineStatus('no attack selected','Choose a character or monster with an attack animation.');return;}
  if(!timelineHostReady(row)){timelineStatus('Host update required','Reload the updated Control Center before editing this two-hit timeline.',true);return;}
  if(!timelineAssetsReady(row)){timelineStatus('preview unavailable','Publish the rig/model and attack animation before opening or saving this timeline.');return;}
  if(entry.version>0){timelineStatus('unsaved changes','Your edited duration and markers are kept until you save or close this page.');return;}
  const markers=timelineCatalog(row).map(def=>def.name).join(' + ');
  timelineStatus(row.configured?'timeline configured':'hit timing required',
    row.configured?'Saved markers are shown below.':`Open in Studio or enter the verified duration and ${markers} manually.`);
}

function timelinePausePoll(){
  if(timelineState.pollTimer!==null)clearTimeout(timelineState.pollTimer);
  timelineState.pollTimer=null;
}
function timelineEndSession(){
  timelinePausePoll();
  timelineState.session=null;
  $('timeline-studio-state').textContent='studio idle';
}
function timelineClearSelection(){
  timelineState.selectionVersion++;
  timelineEndSession();
}

function timelineRender() {
  if(!timelineState.data)return;
  $('timeline-subject-type').value=timelineState.subjectType;
  const subjects=timelineState.data.subjects?.[timelineState.subjectType] || [];
  if(!subjects.some(s=>s.id===timelineState.subjectId))timelineState.subjectId=subjects[0]?.id || '';
  const subject=$('timeline-subject');
  subject.innerHTML=subjects.map(s=>`<option value="${esc(s.id)}">${esc(s.name)} · ${esc(s.id)}</option>`).join('');
  subject.value=timelineState.subjectId;
  const rows=timelineItems(), clips=$('timeline-clips');
  if(!rows.some(r=>r.clipId===timelineState.clipId)){
    timelineClearSelection();timelineState.clipId=rows[0]?.clipId || '';
  }
  clips.innerHTML=rows.length?rows.map(row=>{
    const active=row.clipId===timelineState.clipId;
    const marks=Object.entries(row.events || {}).map(([n,e])=>`${n} ${Math.round(Number(e.normalizedTime)*1000)/10}%`).join(' · ');
    const label=timelineState.drafts.get(row.clipId)?.version>0?'unsaved':row.needsReview?'preset · review timing':row.configured?'configured':'new';
    return `<button class="timeline-clip ${active?'active':''}" aria-pressed="${active}" data-timeline-clip="${esc(row.clipId)}" type="button"><span><b>${esc(row.clipName)}</b><small>${esc(row.weaponSet?row.weaponSet+' · ':'')}${esc(marks || 'not configured')}</small></span><i>${label}</i></button>`;
  }).join(''):'<span class="muted">no registered attack animations for this target.</span>';
  for(const button of clips.querySelectorAll('[data-timeline-clip]'))button.onclick=()=>{
    if(timelineState.clipId===button.dataset.timelineClip)return;
    timelineClearSelection();timelineState.clipId=button.dataset.timelineClip;
    timelineRender();timelineDescribe();
    [...clips.querySelectorAll('[data-timeline-clip]')].find(x=>x.dataset.timelineClip===timelineState.clipId)?.focus();
  };
  timelineRenderEditor();
}

let timelineEditorKey;
function timelineRenderEditor(){
  const row=timelineSelected(), entry=row && timelineEntry(row), duration=$('timeline-duration-input'), editor=$('timeline-events');
  $('timeline-selected-title').textContent=row?`${row.subjectName} · ${row.clipName}`:'select attack';
  $('timeline-clip-id').textContent=row?.clipId || '—';
  $('timeline-duration').textContent=timelineValidDuration(entry?.duration)?`${entry.duration.toFixed(4)} s`:'—';
  duration.disabled=!row;
  const defs=row?timelineCatalog(row):[];
  const key=JSON.stringify([row?.clipId,defs]);
  if(key!==timelineEditorKey){
    timelineEditorKey=key;
    editor.innerHTML=row?defs.map(def=>`<div class="timeline-event-row"><div><b>${esc(def.label || def.name)}</b><small>${esc(def.name)}</small></div><label>${esc(def.name)} · position %<input data-timeline-event="${esc(def.name)}" type="number" min="0" max="100" step="any" placeholder="—"></label><button data-timeline-clear="${esc(def.name)}" type="button" aria-label="Clear ${esc(def.name)}">clear</button></div>`).join('')
      :'<span class="muted">select an attack animation.</span>';
    for(const input of editor.querySelectorAll('[data-timeline-event]')){
      const update=()=>timelineEditPoint(input.dataset.timelineEvent,input.value===''?null:Number(input.value)/100);
      input.oninput=update;input.onchange=update;
    }
    for(const button of editor.querySelectorAll('[data-timeline-clear]'))
      button.onclick=()=>timelineEditPoint(button.dataset.timelineClear,null);
  }
  if(document.activeElement!==duration || duration.dataset.clipId!==row?.clipId)
    duration.value=timelineValidDuration(entry?.duration)?String(entry.duration):'';
  duration.dataset.clipId=row?.clipId || '';
  duration.setAttribute?.('aria-invalid',String(!!entry?.manualDuration&&!timelineValidDuration(entry.duration)));
  for(const input of editor.querySelectorAll('[data-timeline-event]')){
    const point=entry?.events[input.dataset.timelineEvent]?.normalizedTime;
    if(document.activeElement!==input)input.value=point==null?'':String(Number((point*100).toFixed(7)));
    input.setAttribute?.('aria-invalid',String(point!=null&&!timelineValidPoint(point)));
  }
  for(const button of editor.querySelectorAll('[data-timeline-clear]'))
    button.disabled=entry?.events[button.dataset.timelineClear]==null;
  $('timeline-open-studio').disabled=!row || !timelineHostReady(row) || !timelineAssetsReady(row) || !!timelineState.opening || !!timelineState.saving;
  $('timeline-save').disabled=!!timelineState.saving || !timelineCanSave(row,entry);
}

function timelineEditPoint(name,point){
  const row=timelineSelected();
  if(!row || !timelineCatalog(row).some(def=>def.name===name))return;
  const entry=timelineEntry(row), before=entry.events[name]?.normalizedTime ?? null;
  entry.manualEvents.add(name);
  if(point==null)delete entry.events[name];
  else entry.events[name]={normalizedTime:point};
  if(before!==point)entry.version++;
  timelineRenderEditor();
}

function timelineMergeStudio(row,entry,session){
  const duration=Number(session.duration || 0);
  if(!entry.manualDuration && timelineValidDuration(duration) && entry.duration!==duration){entry.duration=duration;entry.version++;}
  for(const def of timelineCatalog(row)){
    const point=session.events?.[def.name]?.normalizedTime;
    if(!entry.manualEvents.has(def.name) && timelineValidPoint(point) && entry.events[def.name]?.normalizedTime!==point){
      entry.events[def.name]={normalizedTime:point};entry.version++;
    }
  }
}

function timelineSchedulePoll(){
  const s=timelineState.session;
  if(!s || s.pending || !timelineVisible() || timelineState.pollTimer!==null)return;
  timelineState.pollTimer=setTimeout(timelinePoll, Math.min(5600,700*2**s.failures));
}

async function timelinePoll(){
  timelineState.pollTimer=null;
  const local=timelineState.session;
  if(!local || !timelineVisible() || local.pending)return;
  local.pending=true;
  try {
    const incoming=await request('/api/timelines/editor-state?session='+encodeURIComponent(local.id),{cache:'no-store'});
    if(timelineState.session!==local || !timelineVisible())return;
    if(incoming.sessionId!==local.id || incoming.clipId!==local.clipId)throw Error('Studio returned a different timeline session.');
    const recovered=local.failures>0;
    local.failures=0;
    const changed=Number(incoming.revision)>local.revision;
    if(changed || recovered){
      local.revision=Math.max(local.revision,Number(incoming.revision) || 0);
      const row=timelineSelected();
      if(row?.clipId!==local.clipId)return;
      if(changed)timelineMergeStudio(row,timelineEntry(row),incoming);
      $('timeline-studio-state').textContent=incoming.studioReady?'studio connected':'studio opening';
      timelineStatus('Studio connected','Confirmed Studio markers are mirrored here; manual fields are kept.');
      timelineRenderEditor();
    }
  } catch(error) {
    if(timelineState.session!==local || !timelineVisible())return;
    if(/session expired or was not found/i.test(error.message)){
      timelineEndSession();
      $('timeline-studio-state').textContent='studio session ended';
      timelineStatus('Studio session ended','Open in Studio again or continue editing manually. Your draft is unchanged.');
    }else{
      local.failures=Math.min(3,local.failures+1);
      $('timeline-studio-state').textContent='studio reconnecting';
      timelineStatus('Studio connection interrupted','Retrying automatically. Your draft is unchanged.');
    }
  } finally {
    local.pending=false;
    timelineSchedulePoll();
  }
}

function timelineError(error,fallback){
  if(/private\/reserved IP addresses/i.test(error.message))
    return 'Roblox Studio blocked its local HTTP connection. You can still enter the timeline manually.';
  if(/no timeline editor command was received/i.test(error.message))
    return 'Studio did not receive the preview request. Retry with Game1Bridge active, or edit the timeline manually.';
  return error.message || fallback;
}

async function timelineOpenStudio(){
  const row=timelineSelected();
  if(!row || timelineState.opening || timelineState.saving || !timelineHostReady(row) || !timelineAssetsReady(row))return;
  timelineEndSession();
  const ticket={clipId:row.clipId,selection:timelineState.selectionVersion};
  const isCurrent=()=>ticket.selection===timelineState.selectionVersion && timelineSelected()?.clipId===ticket.clipId;
  timelineState.opening=ticket;
  timelineRenderEditor();
  $('timeline-studio-state').textContent='opening studio';
  timelineStatus('opening Studio',`${row.subjectName} · ${row.clipName}`);
  try {
    const result=await request('/api/timelines/open',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({clipId:row.clipId})});
    if(!isCurrent())return;
    const session=result.session;
    if(!session?.sessionId || session.clipId!==row.clipId)throw Error('Studio did not return this timeline session.');
    timelineState.session={id:session.sessionId,clipId:row.clipId,revision:Number(session.revision) || 0,pending:false,failures:0};
    timelineMergeStudio(row,timelineEntry(row),session);
    $('timeline-studio-state').textContent=session.studioReady?'studio connected':'studio opening';
    timelineStatus('Studio editor open','Scrub the clip to confirm markers, or keep editing manually.');
    timelineSchedulePoll();
  } catch(error) {
    if(!isCurrent())return;
    $('timeline-studio-state').textContent='studio unavailable';
    timelineStatus('Studio preview unavailable',timelineError(error,'Use Open in Studio to retry, or enter the verified duration and markers manually.'));
  } finally{
    timelineState.opening=null;
    timelineRenderEditor();
  }
}

async function timelineSave(){
  const row=timelineSelected(), entry=row && timelineEntry(row);
  if(timelineState.saving || !timelineCanSave(row,entry))return;
  timelineClearSelection(); // Old Open/Poll replies cannot overwrite browser edits after Save.
  const ticket={clipId:row.clipId,selection:timelineState.selectionVersion,version:entry.version};
  const isCurrent=()=>ticket.selection===timelineState.selectionVersion && timelineSelected()?.clipId===ticket.clipId;
  timelineState.saving=ticket;timelineRenderEditor();
  timelineStatus('saving','Writing the timeline and runtime data…');
  try {
    const events=Object.fromEntries(timelineCatalog(row).map(def=>[def.name,entry.events[def.name]]));
    const data=await request('/api/timelines/save',{method:'POST',headers:{'Content-Type':'application/json'},
      body:JSON.stringify({clipId:row.clipId,duration:entry.duration,events})});
    const saved=data.items?.find(r=>r.clipId===row.clipId);
    if(!saved)throw Error('The saved timeline could not be verified. Reload the catalog before retrying.');
    timelineState.dataVersion++;
    timelineState.data={...timelineState.data,items:timelineState.data.items.map(r=>r.clipId===saved.clipId?saved:r)};
    if(entry.version===ticket.version)timelineState.drafts.delete(row.clipId);
    timelineRender();
    if(isCurrent())timelineStatus('saved',entry.version===ticket.version?'Timeline exported to runtime data.':'Timeline saved. Newer edits remain unsaved.');
    Promise.resolve().then(()=>window.game1AnimationUI?.refreshAttackTimelines?.()).catch(()=>{});
  } catch(error) {
    if(isCurrent())timelineStatus('save failed',error.message || 'The timeline could not be saved.',true);
  } finally {
    timelineState.saving=null;timelineRenderEditor();
  }
}

async function timelineLoad(){
  if(timelineState.load)return timelineState.load;
  if(!timelineState.data)timelineStatus('loading','Reading the attack catalog…');
  const dataVersion=timelineState.dataVersion;
  const pending=(async()=>{
    try {
      const data=await request('/api/timelines',{cache:'no-store'});
      if(dataVersion!==timelineState.dataVersion)return;
      if(!Array.isArray(data.items) || !data.subjects)throw Error('The attack catalog response is invalid.');
      for(const row of data.items)if(timelineState.drafts.get(row.clipId)?.version===0)timelineState.drafts.delete(row.clipId);
      timelineState.data=data;timelineRender();
      if(timelineState.session)timelineSchedulePoll();
      else if(!timelineState.opening && !timelineState.saving)timelineDescribe();
    } catch(error) {
      if(dataVersion===timelineState.dataVersion)
        timelineStatus('could not load timelines',`${error.message || 'The Host Agent is unavailable.'} Use Refresh to try again.`,true);
    }
  })();
  timelineState.load=pending;
  try{await pending;}finally{timelineState.load=null;}
}

window.game1TimelinesSelectAttack=(characterId,clipId)=>{
  timelineClearSelection();
  timelineState.subjectType='characters';
  timelineState.subjectId=String(characterId || '');
  timelineState.clipId=String(clipId || '');
};
window.game1TimelinesLoad=timelineLoad;
$('timeline-subject-type').onchange=()=>{
  timelineClearSelection();
  timelineState.subjectType=$('timeline-subject-type').value;
  timelineState.subjectId='';timelineState.clipId='';timelineRender();timelineDescribe();
};
$('timeline-subject').onchange=()=>{
  timelineClearSelection();
  timelineState.subjectId=$('timeline-subject').value;
  timelineState.clipId='';timelineRender();timelineDescribe();
};
$('timeline-refresh').onclick=timelineLoad;
$('timeline-open-studio').onclick=timelineOpenStudio;
$('timeline-save').onclick=timelineSave;
const timelineDurationInput=$('timeline-duration-input');
timelineDurationInput.oninput=timelineDurationInput.onchange=()=>{
  const row=timelineSelected();
  if(!row)return;
  const entry=timelineEntry(row), duration=Number(timelineDurationInput.value);
  entry.manualDuration=true;
  if(entry.duration!==duration){entry.duration=duration;entry.version++;}
  timelineDurationInput.setAttribute?.('aria-invalid',String(!timelineValidDuration(duration)));
  timelineRenderEditor();
};
if(typeof MutationObserver!=='undefined')new MutationObserver(()=>{
  if(timelineVisible())timelineSchedulePoll();
  else timelinePausePoll();
}).observe($('timelines-view'),{attributes:true,attributeFilter:['hidden']});
