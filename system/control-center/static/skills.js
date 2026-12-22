(() => {
  const form=document.getElementById('skills-form'), select=document.getElementById('skills-select');
  const status=document.getElementById('skills-status'), metadata=document.getElementById('skills-metadata');
  const saveButton=document.getElementById('skills-save'), refreshButton=document.getElementById('skills-refresh');
  const sigilPanel=document.getElementById('skills-sigil-tuning'), sigilReset=document.getElementById('skills-sigil-reset');
  const gripAngles=document.getElementById('skills-grip-angles');
  const teleportPanel=document.getElementById('skills-teleport-cast');
  const propAngles=document.getElementById('skills-cast-prop-angles');
  const propAngleFields=['rotationXDeg','rotationYDeg','rotationZDeg'];
  const gripAngleFields=['animatedWeaponGripPitchDeg','animatedWeaponGripYawDeg','animatedWeaponGripRollDeg'];
  const sigilPreset='sweet-home-golden-sigil', defaultGlow='#FFF7CC', defaultColumnTransparency=81;
  const fields=form.elements;
  let snapshot=null, busy=false;
  function resetSigil() {
    fields.sigilForward.value=fields.sigilRight.value='0';
    fields.sigilGlow.value=defaultGlow;
    fields.sigilColumnTransparency.value=defaultColumnTransparency;
  }
  function updateSigil() {
    const active=fields.castVfx.value===sigilPreset;
    sigilPanel.hidden=!active;
    fields.sigilForward.disabled=fields.sigilRight.disabled=fields.sigilGlow.disabled=
      fields.sigilColumnTransparency.disabled=sigilReset.disabled=!active;
    if(!active)resetSigil();
  }
  function updateGrip() {
    const active=Boolean(fields.castAnimation.value);
    fields.animatedWeaponGrip.disabled=!active;
    if(!active)fields.animatedWeaponGrip.checked=false;
    const enabled=active&&fields.animatedWeaponGrip.checked;
    gripAngles.hidden=!enabled;
    for(const key of gripAngleFields) {
      fields[key].disabled=!enabled;
      if(!enabled)fields[key].value='0';
    }
  }
  const isTeleport=row=>row?.effect?.type==='teleport';
  function updateTeleport() {
    const active=isTeleport(snapshot?.skills.find(item=>item.id===select.value));
    const withProp=active&&Boolean(fields.castPropModel.value);
    teleportPanel.hidden=!active;
    fields.castPropModel.disabled=!active||fields.castPropModel.options.length<2;
    propAngles.hidden=!withProp;
    for(const key of propAngleFields)fields[key].disabled=!withProp;
    fields.propLingerMs.disabled=!withProp;
    fields.reverseArrivalAnimation.disabled=!active||!fields.castAnimation.value;
  }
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
    const castAnimations=(choices.animation||[]).filter(choice=>choice.scope!=='skill'||
      choice.slot===`${row.id}_cast`||(choice.slot==='cast'&&row.kind==='spell')||
      (choice.slot==='sweet_home_cast'&&['town_teleport','house_teleport'].includes(row.id)));
    drawPresentationField(form.elements.castAnimation,animationKey(current.animation),castAnimations,animationKey,'skills-animation-help',
      'Published one-shot animation compatible with playable rigs.','Publish a matching cast in Animations → Skill, then select it here.');
    drawPresentationField(form.elements.castSound,current.sound,choices.sound||[],soundKey,'skills-sound-help',
      'Approved one-shot cue from the existing Sound catalog.','No approved one-shot sound cues are available.');
    fields.sigilForward.value=current.vfxTuning?.forwardStuds??0;
    fields.sigilRight.value=current.vfxTuning?.rightStuds??0;
    fields.sigilGlow.value=current.vfxTuning?.glowColor??defaultGlow;
    fields.sigilColumnTransparency.value=current.vfxTuning?.columnTransparencyPct??defaultColumnTransparency;
    fields.animatedWeaponGrip.checked=current.animatedWeaponGrip===true;
    for(const key of gripAngleFields)fields[key].value=current[key]??0;
    drawPresentationField(fields.castPropModel,current.castProp?.weaponSlug,choices.castProp||[],soundKey,'skills-cast-prop-help',
      'Uses the synced model and sigil glow color. If the model is not synced, the held weapon stays visible.','No approved published weapon models are available.');
    for(const key of propAngleFields)fields[key].value=current.castProp?.[key]??0;
    fields.reverseArrivalAnimation.checked=current.arrival?.reverseAnimation===true;
    fields.propLingerMs.value=current.arrival?.propLingerMs??0;
    updateSigil();updateGrip();updateTeleport();
  }
  function draw() {
    const row=snapshot?.skills.find(item=>item.id===select.value);
    form.hidden=!row;
    metadata.hidden=!row;
    updateButtons();
    if(!row)return;
    document.getElementById('skills-kind').textContent=row.kind==='spell'?'Spell':'Physical';
    document.getElementById('skills-rank').textContent=row.rank;
    document.getElementById('skills-effect').textContent=isTeleport(row) ? (row.effect.destination==='square'?'Teleport to town square':'Teleport to own plot') : row.effect.type;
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
  fields.castVfx.addEventListener('change',updateSigil);
  fields.castAnimation.addEventListener('change',()=>{updateGrip();updateTeleport();});
  fields.castPropModel.addEventListener('change',updateTeleport);
  fields.animatedWeaponGrip.addEventListener('change',updateGrip);
  sigilReset.addEventListener('click',resetSigil);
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
    if(fields.castVfx.value)presentation.vfx=fields.castVfx.value;
    if(presentation.vfx===sigilPreset) {
      const forwardStuds=Number(fields.sigilForward.value), rightStuds=Number(fields.sigilRight.value);
      const glowColor=fields.sigilGlow.value.toUpperCase(), tuning={};
      const columnTransparencyPct=fields.sigilColumnTransparency.valueAsNumber;
      if(forwardStuds)tuning.forwardStuds=forwardStuds;
      if(rightStuds)tuning.rightStuds=rightStuds;
      if(glowColor!==defaultGlow)tuning.glowColor=glowColor;
      if(columnTransparencyPct!==defaultColumnTransparency)tuning.columnTransparencyPct=columnTransparencyPct;
      if(Object.keys(tuning).length)presentation.vfxTuning=tuning;
    }
    if(form.elements.castAnimation.value) {
      const [scope,slot,variant]=form.elements.castAnimation.value.split('|');
      presentation.animation={scope,slot,variant:Number(variant)};
      if(fields.animatedWeaponGrip.checked) {
        presentation.animatedWeaponGrip=true;
        for(const key of gripAngleFields) {
          const angle=Number(fields[key].value);
          if(angle)presentation[key]=angle;
        }
      }
    }
    if(form.elements.castSound.value)presentation.sound=form.elements.castSound.value;
    if(isTeleport(row)) {
      const arrival={};
      if(fields.castPropModel.value) {
        const prop={weaponSlug:fields.castPropModel.value};
        for(const key of propAngleFields) {
          const angle=Number(fields[key].value);
          if(angle)prop[key]=angle;
        }
        presentation.castProp=prop;
        const linger=Number(fields.propLingerMs.value);
        if(linger)arrival.propLingerMs=linger;
      }
      if(presentation.animation&&fields.reverseArrivalAnimation.checked)arrival.reverseAnimation=true;
      if(Object.keys(arrival).length)presentation.arrival=arrival;
    }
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
  // Do not reload and erase an in-progress Character form when changing sections.
  window.game1SkillsLoad=()=>{if(!snapshot)load()};
})();
