(() => {
  const form=document.getElementById('skills-form'), select=document.getElementById('skills-select');
  const status=document.getElementById('skills-status'), metadata=document.getElementById('skills-metadata');
  const saveButton=document.getElementById('skills-save'), refreshButton=document.getElementById('skills-refresh');
  let snapshot=null, busy=false;
  async function request(options) {
    const response=await fetch('/api/skills',options);
    let data={}; try { data=await response.json(); } catch (_) {}
    if(!response.ok) throw Error(data.error||`HTTP ${response.status}`);
    return data;
  }
  function setStatus(message, error=false) {
    status.dataset.error=String(error);
    status.textContent=message;
  }
  function updateButtons() {
    select.disabled=busy||!snapshot?.skills.length;
    refreshButton.disabled=busy;
    saveButton.disabled=busy||!snapshot?.skills.some(item=>item.id===select.value);
  }
  const animationKey=row=>row?[row.scope,row.slot,row.variant].join('|'):'';
  const soundKey=row=>row?.id||'';
  function drawPresentationField(select,current,options,key,help,description,empty) {
    select.replaceChildren(new Option('None',''),...options.map(item=>new Option(item.label,key(item))));
    const stale=Boolean(current)&&!options.some(item=>key(item)===current);
    if(stale)select.add(new Option('Unavailable · '+current,current));
    select.value=current||'';
    const note=document.getElementById(help);
    note.textContent=stale?'This reference is unavailable. Choose None or another option.':
      snapshot.presentationOptionsError?'Asset list unavailable. Refresh before choosing an asset.':
      options.length?description:empty;
    select.disabled=!options.length&&!stale;
  }
  function drawPresentation(row) {
    const choices=snapshot.presentationOptions||{}, current=row.presentation||{};
    drawPresentationField(form.elements.castVfx,current.vfx,choices.vfx||[],soundKey,'skills-vfx-help',
      'Visual preset during casting.','No cast VFX presets available.');
    const castAnimations=(choices.animation||[]).filter(choice=>choice.scope!=='skill'||choice.slot===`${row.id}_cast`);
    drawPresentationField(form.elements.castAnimation,animationKey(current.animation),castAnimations,animationKey,'skills-animation-help',
      'Published one-shot animation compatible with playable rigs.','Publish a matching cast in Animations → Skill, then select it here.');
    drawPresentationField(form.elements.castSound,current.sound,choices.sound||[],soundKey,'skills-sound-help',
      'Approved one-shot cue from the existing Sound catalog.','No approved one-shot sound cues are available.');
  }
  function draw() {
    const row=snapshot?.skills.find(item=>item.id===select.value);
    form.hidden=!row;
    metadata.hidden=!row;
    updateButtons();
    if(!row)return;
    document.getElementById('skills-kind').textContent=row.kind==='spell'?'Spell':'Physical';
    document.getElementById('skills-rank').textContent=row.rank;
    document.getElementById('skills-effect').textContent=row.effect.type;
    form.elements.nameEn.value=row.name['en-us']||'';
    form.elements.nameRu.value=row.name['ru-ru']||'';
    form.elements.descriptionEn.value=row.description['en-us']||'';
    form.elements.descriptionRu.value=row.description['ru-ru']||'';
    form.elements.castMs.value=row.castMs;
    form.elements.cooldownMs.value=row.cooldownMs;
    drawPresentation(row);
  }
  function drawOptions(previous) {
    select.replaceChildren(...snapshot.skills.map(row=>new Option(row.name['en-us']+' — '+row.id,row.id)));
    if(snapshot.skills.some(row=>row.id===previous))select.value=previous;
  }
  async function load() {
    if(busy)return;
    busy=true;updateButtons();setStatus('Loading skills…');
    try {
      const previous=select.value;
      snapshot=await request();
      drawOptions(previous);
      setStatus(snapshot.skills.length?'':'No skills in the catalog.');draw();
    } catch(error) {
      snapshot=null;select.replaceChildren();draw();
      setStatus('Skills unavailable: '+error.message+' Try Refresh.',true);
    }
    finally {busy=false;updateButtons();}
  }
  select.addEventListener('change',draw);
  refreshButton.addEventListener('click',load);
  form.addEventListener('submit',async event=>{
    event.preventDefault();
    if(busy||!snapshot)return;
    const source=snapshot.skills.find(item=>item.id===select.value);
    if(!source)return;
    const row=structuredClone(source);
    row.name['en-us']=form.elements.nameEn.value;
    row.name['ru-ru']=form.elements.nameRu.value;
    row.description['en-us']=form.elements.descriptionEn.value;
    row.description['ru-ru']=form.elements.descriptionRu.value;
    row.castMs=Number(form.elements.castMs.value);
    row.cooldownMs=Number(form.elements.cooldownMs.value);
    const presentation={};
    if(form.elements.castVfx.value)presentation.vfx=form.elements.castVfx.value;
    if(form.elements.castAnimation.value) {
      const [scope,slot,variant]=form.elements.castAnimation.value.split('|');
      presentation.animation={scope,slot,variant:Number(variant)};
    }
    if(form.elements.castSound.value)presentation.sound=form.elements.castSound.value;
    if(Object.keys(presentation).length)row.presentation=presentation;
    else delete row.presentation;
    busy=true;updateButtons();setStatus('Saving…');
    try {
      snapshot=await request({method:'POST',headers:{'Content-Type':'application/json'},
        body:JSON.stringify({revision:snapshot.revision,skill:row})});
      drawOptions(row.id);draw();setStatus('Saved. Start a new Play session after syncing.');
    } catch(error) { setStatus('Save failed: '+error.message+' Refresh before retrying.',true); }
    finally {busy=false;updateButtons();}
  });
  window.game1SkillsLoad=load;
})();
