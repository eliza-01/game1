(() => {
  const panels = ['gameplay', 'monsters', 'buffs', 'hud-controls'];
  const key = 'game1.interface.section.v1';
  const loaded = new Set();
  const cardFor = (name, icon) => {
    const card = document.createElement('div');
    card.style.cssText = 'border:1px solid var(--line,#48505a);border-radius:8px;padding:8px;display:grid;justify-items:center;gap:6px';
    const caption = document.createElement('small');
    caption.textContent = name;
    card.append(icon, caption);
    return card;
  };
  // The atlas is shared with the model registry; no second icon catalog.
  window.game1MonsterPortrait = (data, name, size=32) => {
    const icon = document.createElement('span');
    const tile=data?.tiles?.find(t=>t.name===name)||data?.tiles?.find(t=>t.name==='Unknown');
    icon.style.cssText=`display:block;width:${size}px;height:${size}px;flex:none;image-rendering:pixelated`;
    if(tile){const scale=size/data.tileSize;icon.style.cssText+=`;background-image:url(monster-icons/atlas.png);background-size:${data.width*scale}px ${data.height*scale}px;background-position:-${tile.x*scale}px -${tile.y*scale}px`}
    else icon.textContent='—';
    icon.title=name||'Unknown';return icon;
  };
  const monsterTile = (data, tile) => cardFor(tile.name,window.game1MonsterPortrait(data,tile.name,64));
  const node = id => document.getElementById(`gameplay-atlas-${id}`);
  let gameplayBusy = false, gameplayData = null, library = null, draft = {}, selected = 'Attack', atlasName = '';
  let sectionMode='gameplay', abilityKind='skills', abilityData={skills:[],buffs:[],debuffs:[]}, abilityGeneration=0, fallbackMasks=new Map(),buffFamilyKeys=new Map();
  const buffEffects=new Set(['might','haste','earth','life','wind','home_run']);
  const labels = {Attack:'Attack · mobile',Jump:'Jump · mobile',Aim:'Auto attack · mobile',WeaponMenu:'Weapon menu · desktop',dagger:'Weapon slot · dagger',sword:'Weapon slot · sword',bigsword:'Weapon slot · greatsword',bow:'Weapon slot · bow',DoorClosed:'Door · closed',DoorOpen:'Door · open',LockClosed:'Door lock · closed',LockOpen:'Door lock · open',AppearanceLockClosed:'Appearance · locked',AppearanceLockOpen:'Appearance · unlocked',Settings:'Settings',Save:'Appearance · save',Coins:'Gold · coins',wood:'Resource · wood',carrot:'Resource · carrot',onion:'Resource · onion',potato:'Resource · potato',meal:'Resource · meal',Skill1:'Skill slot 1',Skill2:'Skill slot 2',Skill3:'Skill slot 3',Skill4:'Skill slot 4'};
  Object.assign(labels,{SkillsToggle:'Skills',EmotesToggle:'Emotes',HotbarPage:'Quickbar page',FrameBadge:'Badge frame',
    InventoryToggle:'Inventory',QuestToggle:'Quest journal'});
  const post = (url, body) => request(url,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
  const clone = obj => JSON.parse(JSON.stringify(obj));
  const equal = (a,b) => JSON.stringify(a??null)===JSON.stringify(b??null);
  const changes = () => library ? Object.keys(library.defaults).filter(k=>!equal(draft[k],library.assignments[k])).length : 0;
  const atlasFor = name => library?.atlases.find(a=>a.name===name);
  const defaultRef = k => library.defaults[k] ? {atlas:library.atlases[0].name,sprite:library.defaults[k]} : null;
  const currentRef = k => draft[k] || defaultRef(k);
  const displayRef = k => currentRef(k) || (buffFamilyKeys.has(k)?currentRef(buffFamilyKeys.get(k)):null);
  const approved = a => a?.publication?.current === true && a.publication.moderationState === 'Approved';
  const repackFamilies = () => library?.repack?.families||[];
  const inRepack = a => repackFamilies().some(f=>f.atlas===a?.name);
  const repackActive = () => Object.values(library?.assignments||{}).some(ref=>repackFamilies().some(f=>f.atlas===ref.atlas));
  const canAssign = a => approved(a)&&(!inRepack(a)||repackActive());
  const blockedReason = a => !a?.publication?.current?'Publish this local atlas first':
    !approved(a)?'Wait for Roblox moderation approval':inRepack(a)&&!repackActive()?'Apply the approved atlas set first':'';
  const groupTitle=(label)=>{const h=document.createElement('h5');h.className='icon-editor-group-title';h.textContent=label;return h;};
  const spriteLabels={controls:'Controls',frames:'Frames',shops:'Shops',world_interactions:'World interactions',
    resources:'Resources',currency:'Currency',tools:'Tools',consumables:'Consumables',equipment:'Equipment',
    weapons:'Weapons',keys:'Keys',emotes:'Emotes',skills:'Skills'};
  const familyLabels={hud:'HUD',inventory:'Inventory',abilities:'Abilities'};
  const spriteView = (ref,size=44) => {
    const icon=document.createElement('span'); icon.className='icon-editor-sprite';
    icon.style.width=icon.style.height=`${size}px`;
    const a=atlasFor(ref?.atlas), rect=a?.atlas.sprites[ref?.sprite];
    if (!rect || !a.preview) {icon.textContent=ref?'—':'Default';return icon;}
    const [x,y]=rect.offset,[w,h]=rect.size,scale=size/Math.max(w,h);
    icon.style.width=`${w*scale}px`;icon.style.height=`${h*scale}px`;
    icon.style.backgroundImage=`var(--icon-atlas-${a.name})`;
    icon.style.backgroundSize=`${a.atlas.width*scale}px ${a.atlas.height*scale}px`;
    icon.style.backgroundPosition=`-${x*scale}px -${y*scale}px`;
    return icon;
  };
  const controls = () => {
    const a=atlasFor(atlasName),dirty=changes();
    const presets=a?.atlas?.recommendedBindings||{};
    const repack=library?.repack, apply=node('repack'), progress=node('repack-status');
    if(apply&&progress){
      apply.hidden=!repack;
      apply.disabled=gameplayBusy||!!dirty||!repack?.ready||!repack?.changed;
      const families=repackFamilies();
      progress.textContent=repack?.error||(!repack?'':!repack.ready?
        `${families.filter(f=>f.approved).length}/${families.length} atlases approved. Current game icons stay unchanged.`:
        !repack.changed?'New atlas set is active.':dirty?'Save or discard your draft before applying the approved set.':
        `Ready to apply the atlas set · ${repack.assignmentCount} icon bindings.`);
    }
    node('presets').hidden=!Object.keys(presets).length;
    node('presets').disabled=gameplayBusy||!canAssign(a)||!Object.entries(presets).some(([k,sprite])=>
      Object.hasOwn(library.defaults,k)&&a.atlas.sprites[sprite]&&!equal(currentRef(k),{atlas:a.name,sprite}));
    node('publish').disabled=gameplayBusy||!gameplayData||gameplayData.conflict||gameplayData.review.replacementRequired||Boolean(gameplayData.publication?.current);
    node('moderation-check').disabled=gameplayBusy||!a?.publication?.current;
    node('refresh').disabled=gameplayBusy;
    node('import').disabled=gameplayBusy;
    node('library').disabled=gameplayBusy;
    node('save').disabled=gameplayBusy||!dirty;
    node('discard').disabled=gameplayBusy||!dirty;
    node('reset').disabled=gameplayBusy||!selected||!draft[selected];
    node('dirty').textContent=dirty?`${dirty} unsaved change${dirty===1?'':'s'}`:'All changes saved';
  };
  function assignmentSprite(key,size){
    const ref=displayRef(key), tile=fallbackMasks.get(key);
    if(ref||!tile)return spriteView(ref,size);
    const canvas=document.createElement('canvas');canvas.width=canvas.height=9;
    canvas.className='icon-editor-sprite';canvas.style.width=canvas.style.height=size+'px';canvas.style.imageRendering='pixelated';
    const ctx=canvas.getContext('2d');if(ctx){ctx.fillStyle=tile.color;tile.mask.forEach((line,y)=>[...line].forEach((pixel,x)=>{if(pixel==='#')ctx.fillRect(x,y,1,1)}))}
    canvas.title='Current fallback mask';return canvas;
  }
  function drawAssignments() {
    if(!library)return;
    const search=node('control-search').value.trim().toLowerCase();
    const allGroups=Array.isArray(library.controlGroups)?library.controlGroups:[{label:'Controls',keys:Object.keys(library.defaults)}];
    const abilityKeys=new Set(abilityData.skills.map(r=>r.key));
    const allStatus=new Set([...abilityData.buffs,...abilityData.debuffs].map(r=>r.key));
    const orphans=Object.keys(library.assignments).filter(k=>k.startsWith('status.')&&!allStatus.has(k));
    for(const k of orphans)labels[k]='Unlinked effect · '+k;
    const groups=sectionMode==='buffs'?[{label:abilityKind,keys:abilityData[abilityKind].map(r=>r.key)},
      ...(abilityKind==='buffs'&&orphans.length?[{label:'Unlinked effects',keys:orphans}]:[]) ]:
      allGroups.map(g=>({...g,keys:(g.keys||[]).filter(k=>!abilityKeys.has(k)&&!k.startsWith('skill.'))}));
    const allowed=groups.flatMap(g=>g.keys||[]).filter(k=>Object.hasOwn(library.defaults,k));
    if(!allowed.includes(selected))selected=allowed[0]||'';
    const visible=groups.flatMap(group=>{
      const rows=(group.keys||[]).filter(k=>Object.hasOwn(library.defaults,k)&&
        `${labels[k]||k} ${k} ${group.label||''}`.toLowerCase().includes(search));
      return rows.length?[groupTitle(group.label),...rows.map(k=>{
      const button=document.createElement('button');button.type='button';button.className='icon-editor-row';button.setAttribute('aria-pressed',String(k===selected));
      const title=document.createElement('b');title.textContent=labels[k]||k;
      const caption=document.createElement('small');caption.textContent=(displayRef(k)?.sprite||(fallbackMasks.has(k)?'Fallback mask':'Built-in / empty'))+(draft[k]?' · custom':' · default')+(!equal(draft[k],library.assignments[k])?' · unsaved':'');
      const text=document.createElement('span');text.append(title,caption);button.append(assignmentSprite(k,36),text);
      button.onclick=()=>{selected=k;drawAssignments();drawTiles();node('controls').querySelector('[aria-pressed=true]')?.focus();};return button;
      })]:[];
    });
    node('controls').replaceChildren(...visible);
    if(!visible.length)node('controls').textContent='No matching controls';
    const title=document.createElement('div');const ref=currentRef(selected);title.textContent=`${labels[selected]||selected} · ${ref?.sprite||'Built-in / empty'}`;
    node('selection').replaceChildren(assignmentSprite(selected,56),title);
    controls();
  }
  function drawTiles() {
    const a=atlasFor(atlasName);if(!a)return;
    const search=node('sprite-search').value.trim().toLowerCase();
    const ref=currentRef(selected);
    const names=Object.keys(a.atlas.sprites), index=a.atlas.spriteGroups||{}, groups=new Map();
    for(const k of names){
      const label=spriteLabels[index[k]]||index[k]||'Icons';
      if(!`${k} ${label}`.toLowerCase().includes(search))continue;
      if(!groups.has(label))groups.set(label,[]);
      groups.get(label).push(k);
    }
    const grouped=Object.keys(index).length>0;
    const entries=[...groups].sort(([lhs],[rhs])=>lhs.localeCompare(rhs,undefined,{numeric:true}));
    node('tiles').replaceChildren(...entries.flatMap(([label,keys])=>[
      ...(grouped?[groupTitle(label)]:[]), ...keys.sort((lhs,rhs)=>lhs.localeCompare(rhs,undefined,{numeric:true})).map(k=>{
      const button=document.createElement('button');button.type='button';button.className='icon-editor-tile';button.disabled=gameplayBusy||!selected||!canAssign(a);
      button.setAttribute('aria-pressed',String(ref?.atlas===a.name&&ref.sprite===k));
      button.title=canAssign(a)?`Assign ${k} to ${labels[selected]||selected}`:blockedReason(a);
      const text=document.createElement('small');text.textContent=k;button.append(spriteView({atlas:a.name,sprite:k},48),text);
      button.onclick=()=>{if(gameplayBusy||!selected||!canAssign(a))return;const next={atlas:a.name,sprite:k};if(equal(next,defaultRef(selected)))delete draft[selected];else draft[selected]=next;drawAssignments();drawTiles();node('tiles').querySelector('[aria-pressed=true]')?.focus();};return button;
    })]));
    if(!node('tiles').children.length)node('tiles').textContent='No matching icons';
  }
  function drawAtlas() {
    const a=atlasFor(atlasName);if(!a)return;
    node('filename').textContent=a.atlas.image;
    node('meta').textContent=`${a.atlas.width} × ${a.atlas.height} px · ${Object.keys(a.atlas.sprites).length} icons · ${a.atlas.cell} px / cell`;
    node('id').value=a.publication?.assetId||'';
    node('moderation').textContent=a.error||blockedReason(a)||(a.publication?`Moderation: ${a.publication.moderationState}`:'Local atlas');
    node('state').textContent=approved(a)?'Approved':a.publication?.current?'Awaiting approval':'Local preview';
    node('preview').hidden=!a.preview;if(a.preview)node('preview').src=a.preview;else node('preview').removeAttribute('src');
    drawTiles();controls();
  }
  async function selectAtlas(name) {
    atlasName=name;gameplayData=null;drawAtlas();
    try {gameplayData=await request('/api/interface-icons/gameplay?atlas='+encodeURIComponent(name),{cache:'no-store'});}
    catch(error){node('status').textContent=error.message;}
    controls();
  }
  async function refreshGameplay(message='',replaceDraft=false,preferred='') {
    const data=await request('/api/interface-icons/library',{cache:'no-store'});
    if(!library||replaceDraft||!changes())draft=clone(data.assignments);
    else if(data.revision!==library.revision)throw Error('Assignments changed elsewhere. Discard local changes or reload before saving.');
    const panel=document.getElementById('interface-gameplay-panel');
    for(const a of library?.atlases||[])panel.style.removeProperty(`--icon-atlas-${a.name}`);
    library=data;
    for(const a of data.atlases)if(a.preview)panel.style.setProperty(`--icon-atlas-${a.name}`,`url("${a.preview}")`);
    const oldGroup=document.createElement('optgroup'), newGroup=document.createElement('optgroup');
    oldGroup.label='Existing library';newGroup.label='New classified atlas set';
    for(const a of data.atlases){
      const option=document.createElement('option');option.value=a.name;
      const family=familyLabels[a.atlas?.category];
      option.textContent=(family?`${family} · ${a.name}`:a.name)+(approved(a)?' · approved':a.publication?.current?' · awaiting approval':' · local preview');
      (inRepack(a)?newGroup:oldGroup).append(option);
    }
    node('library').replaceChildren(...[newGroup,oldGroup].filter(g=>g.children.length));
    node('library').value=atlasFor(preferred)?preferred:atlasFor(atlasName)?atlasName:data.atlases[0].name;
    drawAssignments();await selectAtlas(node('library').value);if(message)node('status').textContent=message;
  }
  async function runGameplay(task) {
    if(gameplayBusy)return;gameplayBusy=true;controls();drawTiles();
    try {await task();}catch(error){node('status').textContent=error.message;}
    finally{gameplayBusy=false;controls();drawTiles();}
  }
  node('control-search').oninput=drawAssignments;
  node('sprite-search').oninput=drawTiles;
  node('library').onchange=()=>runGameplay(()=>selectAtlas(node('library').value));
  node('presets').onclick=()=>{
    const a=atlasFor(atlasName);
    if(gameplayBusy||!canAssign(a))return;
    for(const [k,sprite] of Object.entries(a.atlas.recommendedBindings||{})){
      if(Object.hasOwn(library.defaults,k)&&a.atlas.sprites[sprite])draft[k]={atlas:a.name,sprite};
    }
    drawAssignments();drawTiles();
  };
  node('reset').onclick=()=>{delete draft[selected];drawAssignments();drawTiles();};
  node('discard').onclick=()=>runGameplay(()=>refreshGameplay('Unsaved changes discarded.',true));
  node('save').onclick=()=>runGameplay(async()=>{
    await post('/api/interface-icons/assignments',{revision:library.revision,assignments:draft});
    await refreshGameplay('Saved · sync Rojo, restart Play or rebuild DEV.',true);
  });
  const applyAtlasSet=node('repack');
  if(applyAtlasSet)applyAtlasSet.onclick=()=>runGameplay(async()=>{
    const plan=library?.repack;
    if(!plan?.ready||!plan.changed||changes())return;
    if(!confirm(`Apply the approved atlas set (${plan.assignmentCount} bindings)?`))return;
    await post('/api/interface-icons/assignments',{revision:library.revision,repackRevision:plan.planRevision});
    await refreshGameplay('Atlas set applied. Sync Rojo and start a fresh Play session.',true);
  });
  node('refresh').onclick=()=>runGameplay(()=>refreshGameplay('Library refreshed.'));
  node('moderation-check').onclick=()=>runGameplay(async()=>{
    const result=await post('/api/texture-atlases/gameplay-moderation',{atlas:atlasName});
    await refreshGameplay(`Roblox moderation: ${result.publication.moderationState}. Verify DEV experience access.`);
  });
  node('publish').onclick=()=>runGameplay(async()=>{
    const plan=gameplayData?.review;
    if(!plan||gameplayData.conflict||plan.replacementRequired||gameplayData.publication?.current)return;
    node('status').textContent='Publishing via Atlas Registry…';
    const result=await post('/api/texture-atlases/publish-reviewed',{
      sourcePath:plan.sourcePath,sha256:plan.sha256,expectedVariantId:plan.existing?.id||0,
      expectedPublishedId:plan.existing?.publishedId||'',approveReplacement:false,
    });
    await refreshGameplay(['Image ID recorded. Choose icons, then Save assignments.',...(result.exportWarnings||[])].join(' · '));
  });
  node('import').onclick=()=>runGameplay(async()=>{
    const file=node('file').files[0];if(!file)throw Error('Choose a PNG atlas');if(file.size>4*1024*1024)throw Error('PNG must be at most 4 MB');
    const url=await new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=()=>reject(Error('Cannot read PNG'));reader.readAsDataURL(file);});
    await post('/api/interface-icons/import',{filename:file.name,cell:Number(node('cell').value),png:url.split(',')[1]});
    node('file').value='';await refreshGameplay('Imported · inspect cells and publish when ready.',false,file.name.slice(0,-4));
  });
  async function loadAbilities(){
    const generation=++abilityGeneration;
    try{
      const [skills,balance,masks]=await Promise.all([request('/api/skills',{cache:'no-store'}),request('/api/balance',{cache:'no-store'}),
        fetch('buff-icons/catalog.json?v=547',{cache:'no-store'}).then(r=>r.ok?r.json():null).catch(()=>null)]);
      fallbackMasks=new Map((masks?.tiles||[]).map(t=>['status.skill_'+t.effect+(t.grade==='Passive'?'':'_d'),t]));
      if(generation!==abilityGeneration||sectionMode!=='buffs')return;
      abilityData.skills=(skills.skills||[]).filter(r=>r.iconKey).map(r=>({key:r.iconKey,name:r.name?.['en-us']||r.id}));
      const rows=balance.balance?.skills||[];
      abilityData.buffs=rows.filter(r=>buffEffects.has(r.effect)).map(r=>({key:'status.'+r.id,name:r.name+(r.grade?' · '+r.grade:'')}));
      buffFamilyKeys=new Map();
      for(const row of rows.filter(r=>buffEffects.has(r.effect))){
        const key='status.'+row.id,family=row.effect==='home_run'?key:'status.skill_'+row.effect+'_d';
        if(key!==family)buffFamilyKeys.set(key,family);
        if(fallbackMasks.has(family))fallbackMasks.set(key,fallbackMasks.get(family));
      }
      abilityData.debuffs=rows.filter(r=>!buffEffects.has(r.effect)).map(r=>({key:'status.'+r.id,name:r.name}));
      for(const rows of Object.values(abilityData))for(const r of rows)labels[r.key]=r.name+' · '+r.key;
      drawAssignments();drawTiles();
    }catch(error){if(generation===abilityGeneration&&sectionMode==='buffs')node('status').textContent='Skills catalog unavailable: '+error.message}
  }
  const abilityHint=document.createElement('p');abilityHint.className='muted';abilityHint.hidden=true;
  const abilityTabs=document.createElement('div');abilityTabs.className='actions';abilityTabs.hidden=true;
  for(const [kind,title] of [['skills','Skills'],['buffs','Buffs'],['debuffs','Debuffs']]){
    const b=document.createElement('button');b.type='button';b.textContent=title;b.dataset.kind=kind;
    b.onclick=()=>{abilityKind=kind;abilityHint.textContent=kind==='debuffs'?'Debuff icon assignments are saved, but debuff HUD is not implemented.':kind==='buffs'?'Shop buffs use assigned icons in HUD; existing masks remain fallback. Other variants have no active HUD yet.':'Icons for registered player skills.';for(const x of abilityTabs.children)x.classList.toggle('primary',x===b);node('control-search').value='';drawAssignments();drawTiles()};
    abilityTabs.append(b);
  }
  abilityTabs.firstElementChild.classList.add('primary');
  document.getElementById('interface-gameplay-panel').insertBefore(abilityTabs,document.querySelector('#interface-gameplay-panel .icon-editor-toolbar'));
  abilityTabs.after(abilityHint);
  const load = (section) => {
    if (section === 'gameplay' || section === 'buffs') { if(library){drawAssignments();drawTiles();if(section==='buffs')loadAbilities();}else runGameplay(async()=>{await refreshGameplay();if(sectionMode==='buffs')await loadAbilities();}); return; }
    if (section === 'hud-controls') { window.game1HudControlsOpen?.(); return; }
    if (loaded.has(section)) return;
    const host = document.getElementById('monster-icon-atlas-preview');
    if (!host) return;
    loaded.add(section);
    fetch('monster-icons/catalog.json', {cache:'no-store'})
      .then(r => { if (!r.ok) throw Error(r.status); return r.json(); })
      .then(data => host.replaceChildren(...data.tiles.map(tile => monsterTile(data, tile))))
      .catch(err => { loaded.delete(section); host.textContent = 'Icon catalog unavailable: ' + err.message; });
  };
  const open = (section) => {
    sectionMode=section;++abilityGeneration;
    abilityTabs.hidden=section!=='buffs';abilityHint.hidden=section!=='buffs';if(section==='buffs'&&!abilityHint.textContent)abilityHint.textContent='Icons for registered player skills.';
    document.querySelector('#interface-gameplay-panel h3').textContent=section==='buffs'?'Skills · Buffs · Debuffs':'Gameplay icon assignments';
    for (const id of panels) {
      const active = id === section;
      const button = document.getElementById(`interface-nav-${id}`);
      document.getElementById(`interface-${id}-panel`).hidden = !(id==='gameplay' ? section==='gameplay'||section==='buffs' : active && id!=='buffs');
      button.classList.toggle('primary', active);
      button.setAttribute('aria-pressed', String(active));
    }
    try { localStorage.setItem(key, section); } catch {}
    load(section);
  };
  if (!document.getElementById('interface-nav-monsters')) return;
  for (const id of panels) document.getElementById(`interface-nav-${id}`).addEventListener('click', () => open(id));
  let initial = 'gameplay';
  try { const saved = localStorage.getItem(key); if (panels.includes(saved)) initial = saved; } catch {}
  open(initial);
})();
