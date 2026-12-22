/* Database authoring: stable item IDs, explicit model bindings, revision guarded save. */
(() => {
  let snapshot=null, tab='rules', busy=false, dirty=false, skillsKind=null;
  const gradeNames=['Newbie','D','C','B','A','S','SS','SSS'];
  window.game1EquipmentGrade=level=>{const band=Math.max(0,Math.min(7,Math.floor(level/10)));return {name:gradeNames[band]+(level%10>=5?'+':''),required:Math.max(1,band*10)}};
  const groups={rules:'Character',levels:'Levels',monsters:'Monsters',lootTables:'Loot Tables',monsterDebuffs:'Monster Debuffs',weapons:'Weapons',armor:'Armor',bindings:'Weapon bindings',spawnZones:'Spawn Zones',rescueRoutes:'Rescue Routes'};
  const fields={levels:['level','hp','attackBonus','xpNext'],weapons:['id','type','level','damage','price','attackSpeedDelta','critChance','radius','arc','rarity','upgradePrice','gatheringPower'],armor:['id','level','hp','price'],monsters:['id','nameEn','nameRu','model','type','level','hp','damage','critChance','xp','attackRange','attackSpeed','attackDelayMs','runSpeed','aggroRadiusStuds','aggressive','deathChase']};
  const names={model:'Model',nameEn:'EN',nameRu:'RU',aggroRadiusStuds:'Aggro · studs',aggressive:'Aggressive',deathChase:'Death Chase',runSpeed:'RunSpeed · /10 studs/s',attackSpeed:'ASPD',attackDelayMs:'Attack Delay · ms',attackRange:'Range · studs',level:'LVL',hp:'HP',attackBonus:'Level ATK bonus',xpNext:'XP → next',damage:'ATK bonus',price:'Price',attackSpeedDelta:'ASPD Δ',critChance:'Crit %',radius:'Radius',arc:'Arc °',rarity:'Rarity',upgradePrice:'Upgrade cost',gatheringPower:'Gathering power',xp:'XP',id:'ID',type:'Type'};
  const labels={weapon:'Оружие',armor:'Броня',monster:'Монстр'};
  const label=id=>{const [kind,n]=id.split('_');return `${labels[kind]||kind}_${n}`};
  const node=(tag,text)=>{const el=document.createElement(tag);if(text!==undefined)el.textContent=text;return el};
  const rarityName=key=>key[0].toUpperCase()+key.slice(1);
  function rarityRank(td,tiers,key){const rank=tiers.indexOf(key);td.dataset.sortValue=rank<0?'':String(rank);}
  const status=(message)=>{$('balance-status').textContent=message;};
  const change=()=>{for(const row of snapshot?.balance?.weapons||[]){if(!row.recipe)continue;const source=snapshot.balance.weapons.find(w=>w.id===row.recipe.swordId);row.price=source?.price==null||row.recipe.fee==null?null:2*source.price+row.recipe.fee;const cell=document.querySelector(`[data-recipe-cost="${row.id}"]`);if(cell)cell.textContent=row.price??'—'}dirty=true;$('balance-save').disabled=busy||!snapshot;status('Unsaved changes');};
  function select(values,current,onChange){const el=node('select');for(const [value,text] of values){const option=node('option',text);option.value=value;el.append(option)}el.value=current;el.onchange=()=>onChange(el.value);return el}
  function number(value,apply){const el=node('input');el.type='number';el.step='any';el.value=value;el.oninput=()=>{apply(el.value===''?null:Number(el.value));change()};return el}
  function table(headers){const t=node('table'),head=node('thead'),tr=node('tr'),body=node('tbody');for(const h of headers)tr.append(node('th',h));head.append(tr);t.append(head,body);$('balance-content').append(t);return body}
  const tableView=(body,scope,keys)=>window.game1DatabaseTable.attach(body,scope,keys);
  const editing=()=>{const content=$('balance-content');return content.contains(document.activeElement)||!!content.querySelector('[data-column-dragging]')};
  function cell(tr,content){const td=node('td');if(typeof content==='string')td.textContent=content;else td.append(content);tr.append(td);return td}
  function bindingTable(kind,models,bindings,rows){
    const body=table([kind,'Balance ID']);
    const all=new Map(models.map(model=>[model.slug,model]));for(const slug of Object.keys(bindings))if(!all.has(slug))all.set(slug,{slug});
    for(const model of all.values()){
      const tr=node('tr');cell(tr,model.slug);const options=[['','—']];
      for(const r of rows)options.push([r.id,`${r.nameEn||label(r.id)} · ${r.combatType||r.type} · LVL ${r.level}`]);
      if(bindings[model.slug]&&!options.some(v=>v[0]===bindings[model.slug]))options.push([bindings[model.slug],`${label(bindings[model.slug])} · profile missing`]);
      cell(tr,select(options,bindings[model.slug]||'',value=>{if(value)bindings[model.slug]=value;else delete bindings[model.slug];change()}));body.append(tr);
    }
    tableView(body,'bindings',['model','balanceId']);
  }
  function applySearch(){const q=$('balance-search').value.trim().toLocaleLowerCase();for(const tr of $('balance-content').querySelectorAll('tbody tr')){const values=[...Array.from(tr.cells,td=>{const el=td.querySelector('input,select');return el?(el.tagName==='SELECT'?(el.selectedOptions[0]?.textContent||'')+' '+el.value:el.value):td.textContent}),tr.dataset.identity||''];tr.hidden=!!q&&!values.join(' ').toLocaleLowerCase().includes(q)}}
  $('balance-search').oninput=applySearch;
  function speciesEdit(row,key,value,body){const group=row.nameEn? snapshot.balance.monsters.filter(r=>r.nameEn===row.nameEn):[row];for(const r of group){r[key]=value;const input=body.querySelector(`[data-row="${r.id}"][data-field="${key}"]`);if(input){if(key==='aggressive'||key==='deathChase')input.checked=value;else if(document.activeElement!==input)input.value=value??''}}change()}
  let spawnLoadToken=0, spawnData=null;
  const spawnChanges=new Map();
  const hasChanges=()=>dirty||spawnChanges.size>0;
  function spawnChange(r,key,value,tr){
    const entry=spawnChanges.get(r.spawnId)||{spawnId:r.spawnId,expectedUpdatedAtUtc:r.updatedAtUtc??null,changes:{}};
    if(value===(key==='rarity'?(r.rarity||'origin'):r[key]))delete entry.changes[key];else entry.changes[key]=value;
    if(Object.keys(entry.changes).length)spawnChanges.set(r.spawnId,entry);else spawnChanges.delete(r.spawnId);
    tr.classList.toggle('spawn-dirty',spawnChanges.has(r.spawnId));
    const del=tr.querySelector('.spawn-delete');if(del)del.disabled=busy||spawnChanges.has(r.spawnId);
    $('balance-save').disabled=busy||!hasChanges();status(hasChanges()?'Unsaved changes':'Ready');
  }
  function drawSpawnZones(){
    if(!spawnData)return;
    const content=$('balance-content');content.replaceChildren();
    const note=node('p','Edit, show or delete saved zones here. Show / Delete require the matching Studio Place in Edit mode. Create / move in Studio → Monster Spawns.');note.className='spawn-note';content.append(note);
    const body=table(['Monster · LVL','Rarity · Effective LVL','Place','Position · studs','Radius','Count','Aggressive','Pursuit mode','Home leash','Respawn · s','Enabled','Status','']);
    body.parentElement.className='spawn-zone-table';
    const levels=new Map(spawnData.species.flatMap(g=>g.levels.map(l=>[l.id,l])));
    const choices=spawnData.species.flatMap(g=>g.levels.map(l=>[l.id,`${g.nameEn||g.key} · Lv.${l.level} · ${l.type}`]));
    const tiers=spawnData.monsterRarityLimits.tiers, offsets=spawnData.monsterRarityOffsets;
    for(const r of spawnData.records){
      const tr=node('tr');tr.dataset.identity=r.spawnId;tr.title=r.spawnId;
      const patch=spawnChanges.get(r.spawnId)?.changes||{}, draft={...r,...patch};
      tr.classList.toggle('spawn-dirty',spawnChanges.has(r.spawnId));
      const set=(key,value)=>{draft[key]=value;spawnChange(r,key,value,tr)};
      const opts=r.balanceId?choices:[['',`${r.monsterName||r.monster?.name} · Lv.${r.level??'?'} · legacy`],...choices];
      const raritySelect=node('select');raritySelect.setAttribute('aria-label','Monster rarity · effective level');
      let rarityCell;
      const refreshRarity=()=>{
        const level=levels.get(draft.balanceId||r.legacyBalanceId)?.level;
        const selected=draft.rarity||'origin';
        // Unbound legacy records must acquire an explicit Database identity first.
        raritySelect.replaceChildren(...tiers.filter(t=>level!=null||t==='origin'||t===selected).map(t=>{
          const option=node('option',rarityName(t)+(level!=null?` · Lv.${level+offsets[t]}`:''));
          option.value=t;return option;
        }));
        raritySelect.value=selected;
        rarityRank(rarityCell,tiers,selected);
        raritySelect.title=level!=null?`Base Lv.${level} · Effective Lv.${level+offsets[selected]}`:'Select a Database monster and level to enable rarity';
      };
      raritySelect.onchange=()=>{set('rarity',raritySelect.value);refreshRarity()};
      cell(tr,select(opts,draft.balanceId||'',v=>{const next=v||r.balanceId;if(next!==draft.balanceId){set('balanceId',next);if(!levels.has(next||r.legacyBalanceId)&&(draft.rarity||'origin')!=='origin')set('rarity','origin');refreshRarity()}}));
      rarityCell=cell(tr,raritySelect);refreshRarity();
      cell(tr,String(r.placeId));
      const p=r.position||{};const pos=node('span',[p.x,p.y,p.z].map(v=>Number.isFinite(v)?Number(v.toFixed(2)):'—').join(', '));pos.title=`${p.x}, ${p.y}, ${p.z}`;cell(tr,pos);
      const numeric=(key,min,max,step,label)=>{const el=node('input');el.type='number';el.min=min;el.max=max;el.step=step;el.value=draft[key]??'';el.setAttribute('aria-label',label);el.oninput=()=>set(key,el.value===''?null:Number(el.value));return el};
      const check=(key,label)=>{const el=node('input');el.type='checkbox';el.checked=!!draft[key];el.setAttribute('aria-label',label);el.onchange=()=>set(key,el.checked);return el};
      cell(tr,numeric('spawnRadius',0,10000,'any','Spawn radius'));cell(tr,numeric('maxAlive',1,1000,1,'Monster count'));
      cell(tr,check('aggressive','Aggressive'));
      const leash=numeric('homeRadiusStuds',1,10000,'any','Home leash');const dash=node('span','—');
      const mode=select([['home','Home Leash'],['death','Death Chase']],draft.deathChase?'death':'home',v=>{set('deathChase',v==='death');leash.hidden=draft.deathChase;dash.hidden=!draft.deathChase;leash.disabled=draft.deathChase});
      leash.hidden=draft.deathChase;leash.disabled=draft.deathChase;dash.hidden=!draft.deathChase;cell(tr,mode);const holder=node('span');holder.append(leash,dash);cell(tr,holder);
      cell(tr,numeric('respawnSeconds',0,86400,'any','Respawn seconds'));cell(tr,check('enabled','Enabled'));
      const changedModel=draft.balanceId!==r.balanceId;const ready=node('span',!draft.enabled?'Disabled':changedModel?'Save to check':r.readiness?.ready?(r.stub?'Stub · '+(r.monster?.slug||''):'Ready'):'Model pending');ready.className='tag';cell(tr,ready);
      const actions=node('span');actions.className='spawn-row-actions';
      const show=node('button','Show');show.type='button';show.title='Select zone and focus camera in Studio';show.disabled=busy;show.onclick=()=>showSpawnZone(r);
      const del=node('button','Delete');del.type='button';del.className='spawn-delete danger';del.title='Delete zone in Database and Studio';del.disabled=busy||spawnChanges.has(r.spawnId);del.onclick=()=>deleteSpawnZone(r);actions.append(show,del);cell(tr,actions);body.append(tr);
    }
    tableView(body,'spawnZones',['balanceId','rarity','placeId','position','spawnRadius','maxAlive','aggressive','pursuit','homeRadiusStuds','respawnSeconds','enabled','status','actions']);
    if(!spawnData.records.length)content.append(node('p','No saved zones.'));
    applySearch();
  }
  async function showSpawnZone(r){
    if(busy)return;
    busy=true;++spawnLoadToken;const content=$('balance-content'),tabs=$('balance-tabs');
    content.inert=true;tabs.inert=true;$('balance-save').disabled=true;status('Showing zone in Studio…');
    try{
      const result=await request('/api/monster-spawns/select',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({spawnId:r.spawnId})});
      if(!result.ok||result.selected!==true||result.spawnId!==r.spawnId)throw Error('Studio selection not confirmed');
      status('Selected in Studio'+(hasChanges()?' · Unsaved changes preserved':''));
    }catch(e){status(e.message)}
    finally{busy=false;content.inert=false;tabs.inert=false;render()}
  }
  async function deleteSpawnZone(r){
    if(busy||spawnChanges.has(r.spawnId))return;
    if(!confirm(`Delete ${r.monsterName||'Monster'} · LVL ${r.level??'?'} zone ${r.spawnId.slice(-8)} from Database and Studio?`))return;
    busy=true;++spawnLoadToken;const content=$('balance-content'),tabs=$('balance-tabs');
    content.inert=true;tabs.inert=true;$('balance-save').disabled=true;status('Deleting in Studio…');
    try{
      const result=await request('/api/monster-spawns/database-delete',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({spawnId:r.spawnId,expectedUpdatedAtUtc:r.updatedAtUtc??null})});
      if(!result.ok||result.spawnId!==r.spawnId)throw Error('Deletion not confirmed; refresh Database');
      spawnData.records=spawnData.records.filter(v=>v.spawnId!==r.spawnId);
      status('Deleted from Database and Studio · Rojo Sync before Play');
    }catch(e){status(e.message)}
    finally{busy=false;content.inert=false;tabs.inert=false;render()}
  }
  async function renderSpawnZones(){
    if(spawnChanges.size&&spawnData){drawSpawnZones();return}
    const token=++spawnLoadToken;
    try{
      const data=await request('/api/monster-spawns/catalog');
      if(token!==spawnLoadToken||tab!=='spawnZones'||busy||spawnChanges.size)return;
      if(editing())return;
      const same=JSON.stringify(data)===JSON.stringify(spawnData);spawnData=data;
      if((!same||!$('balance-content').querySelector('.spawn-zone-table'))&&!editing())drawSpawnZones();
    }catch(e){if(token===spawnLoadToken&&tab==='spawnZones')status(e.message)}
  }
  let rescueLoadToken=0, rescueFingerprint=null;
  async function renderRescueRoutes(){
    const token=++rescueLoadToken;
    try{
      const data=await request('/api/rescue-routes');
      if(token!==rescueLoadToken||tab!=='rescueRoutes'||editing())return;
      const fingerprint=JSON.stringify(data);
      if(fingerprint===rescueFingerprint&&$('balance-content').querySelector('table'))return;
      rescueFingerprint=fingerprint;
      $('balance-content').replaceChildren();
      $('balance-content').append(node('p','Studio → game1 → Rescue Routes. Read-only mirror of last synchronized Place.'));
      const body=table(['Place','Map ID','Catalog','Name','Route ID','Points','Length · studs']);
      for(const [id,map] of Object.entries(data.maps||{}))for(const route of map.routes){
        const tr=node('tr');tr.dataset.identity=route.id;
        for(const value of [map.placeId,map.mapId||id,route.catalog||'Unsorted',route.name||route.id,route.id,route.points.length,route.lengthStuds])cell(tr,String(value));
        body.append(tr);
      }
      tableView(body,'rescueRoutes',['placeId','mapId','catalog','name','routeId','points','length']);
      if(!body.rows.length)$('balance-content').append(node('p','No synchronized routes.'));
      applySearch();
    }catch(e){if(token===rescueLoadToken&&tab==='rescueRoutes')$('balance-content').replaceChildren(node('p',e.message))}
  }
  // Poll only clean, unfocused zones; never replace an active editor.
  setInterval(()=>{if($('database-view').hidden||$('balance-panel').hidden)return;if(tab==='spawnZones'&&!busy&&!spawnChanges.size&&!editing())renderSpawnZones();if(tab==='rescueRoutes'&&!editing())renderRescueRoutes()},3000);
  function renderRarityBalance(d){
    const limits=snapshot.monsterRarityLimits, offsets=d.monsterRarityOffsets;
    const panel=node('details');panel.className='balance-rarity';
    panel.append(node('summary','Rarity Balance · effective level'));
    const values=node('div');values.style.cssText='display:flex;flex-wrap:wrap;gap:12px;align-items:end;padding:8px 0';
    const previews=new Map();
    function update(){
      let previous=-1;
      for(const tier of limits.tiers){
        const value=offsets[tier], valid=Number.isInteger(value)&&value>=0&&value<=limits.maxOffset&&value>previous;
        previews.get(tier).textContent=valid?`Lv. ${1+value}–${limits.baseLevelCap+value}`:'Invalid offset';
        previous=value;
      }
    }
    for(const tier of limits.tiers){
      const field=node('label');field.style.cssText='display:grid;gap:4px;min-width:84px';
      field.append(node('span',rarityName(tier)));
      const input=number(offsets[tier],v=>{offsets[tier]=v;update()});
      input.min='0';input.max=String(limits.maxOffset);input.step='1';input.style.width='84px';
      input.dataset.rarityOffset=tier;input.disabled=tier==='origin';
      const preview=node('small');previews.set(tier,preview);field.append(input,preview);values.append(field);
    }
    panel.append(values,node('p',`Strictly increasing offsets · Origin fixed at 0 · max effective LVL ${limits.maxEffectiveLevel}. Stats 36+ extrapolate from the authored melee/ranged curves. Fixed rarity affects HP, ATK, Crit and XP on next Play. Loot uses the base profile.`));
    update();return panel;
  }
  function render(){
    $('balance-tabs').replaceChildren();$('balance-content').replaceChildren();$('balance-content').dataset.tab=tab;$('balance-save').disabled=busy||!snapshot||!hasChanges();
    for(const [key,title] of Object.entries(groups)){const b=node('button',title);b.type='button';b.className=key===tab?'primary':'';if(key==='monsterDebuffs'){const img=node('img');img.src='section-icons/ios/png/1f48a.png';img.alt='';img.style.cssText='width:20px;height:20px;vertical-align:middle;margin-right:5px';img.onerror=()=>{img.remove();b.prepend('💊 ')};b.prepend(img)}b.onclick=()=>{tab=key;$('balance-search').value='';render()};$('balance-tabs').append(b)}
    $('balance-movement-disclosure').hidden=tab!=='weapons';
    if(!snapshot)return;
    queueMicrotask(applySearch);
    if(tab==='spawnZones'){if(spawnData)drawSpawnZones();renderSpawnZones();return;}
    if(tab==='rescueRoutes'){renderRescueRoutes();return;}
    if(skillsKind){window.game1RenderSkills($('balance-content'),snapshot,change,applySearch,skillsKind);return;}
    const d=snapshot.balance;
    if(tab==='monsterDebuffs'){window.game1MonsterDebuffs($('balance-content'),d,()=>{change();render()},applySearch);return;}
    if(tab==='lootTables'){const content=$('balance-content');window.game1LootComparison(content,d,()=>{change();render()},applySearch);return;}
    if(tab==='rules'){
      window.game1RenderCharacterStartup($('balance-content'),d,change);return;
    }
    if(tab==='bindings'){
      bindingTable('Weapon model',snapshot.weaponModels,d.weaponBindings,d.weapons);
      return;
    }
    if(tab==='monsters'){
      $('balance-content').append(renderRarityBalance(d),window.game1MonsterModelEditor.renderStub(snapshot,()=>{change();render()}));
      const note=node('p','Attack Speed: values below 25 use 25 in combat. Attack Delay: pause before each attack in ms, limited to 50% of the attack cycle.');note.className='spawn-note';$('balance-content').append(note);
    }
    const columns=fields[tab], headers=columns.map(k=>tab==='monsters'&&k==='damage'?'Damage':names[k]);if(tab==='levels')headers.push('Total XP');if(tab==='weapons')headers.push('Grade · required LVL','ATK +0 / max','Craft recipe · fee');
    if(tab==='monsters')headers.unshift('Loot / Debuffs');
    const body=table(headers);let total=0;
    const xpCells=new Map();
    const rows=tab==='weapons'?[...d[tab]].sort((a,b)=>a.level-b.level||a.id.localeCompare(b.id)):d[tab];
    for(const row of rows){const tr=node('tr');tr.dataset.identity=row.id||'';let derived,gradeCell;
      if(tab==='monsters'){const b=node('button');b.type='button';b.className='monster-loot-button';b.title='Edit loot for '+(row.nameEn||row.id);b.setAttribute('aria-label',b.title);const image=node('img');image.src='section-icons/ios/png/1f381.png';image.alt='';image.onerror=()=>{image.remove();b.textContent='🎁'};b.append(image);b.onclick=()=>window.game1LootOpen(row,d,()=>{change();render()});const actions=node("span");actions.className="monster-row-actions";actions.append(b,window.game1MonsterDebuffButton(row,d,()=>{change();render()}));const td=cell(tr,actions);td.dataset.sortValue=String((d.monsterLoot?.[row.id]||[]).length)}
      function updateDerived(){if(gradeCell){const g=window.game1EquipmentGrade(row.level);gradeCell.textContent=`${g.name} · ${g.required}`;gradeCell.parentElement.dataset.sortValue=String(row.level)}if(tab==='weapons'&&derived){derived.parentElement.dataset.sortValue=String(d.rules.baseDamage+d.levels[row.level-1].attackBonus+row.damage);derived.textContent=`${d.rules.baseDamage+d.levels[row.level-1].attackBonus+row.damage} / ${d.rules.baseDamage+d.levels[row.level-1].attackBonus+Math.round(row.damage*(1+d.rules.maxUpgrade*d.rules.upgradePercent/100))}`}}
      for(const key of columns){
        if(key==='model')cell(tr,window.game1MonsterModelEditor.renderModel(snapshot,row,()=>{change();render()}));
        else if(key==='type'&&tab==='monsters'){
          const td=cell(tr,row.combatType||row.type);
          if(row.combatType&&row.combatType!==row.type)td.title='Combat behavior; balance progression remains '+row.type;
        }
        else if(key==='id'||key==='type'||(tab==='levels'&&key==='level'))cell(tr,key==='id'?label(row[key]):String(row[key]));
        else if(key==='aggressive'||key==='deathChase'){const input=node('input');input.type='checkbox';input.checked=row[key];input.dataset.row=row.id;input.dataset.field=key;input.onchange=()=>speciesEdit(row,key,input.checked,body);input.setAttribute('aria-label',`${row.nameEn||row.id} ${names[key]}`);cell(tr,input)}
        else if(key==='nameEn'||key==='nameRu'){const input=node('input');input.type='text';input.maxLength=100;input.value=row[key];input.dataset.row=row.id;input.dataset.field=key;input.placeholder='—';input.onchange=()=>{const value=input.value.trim();speciesEdit(row,key,value,body);if(key==='nameEn')for(const el of body.querySelectorAll('select[data-model-row]')){const r=d.monsters.find(r=>r.id===el.dataset.modelRow);el.replaceWith(window.game1MonsterModelEditor.renderModel(snapshot,r,()=>{change();render()}))}};cell(tr,input)}
        else if(key==='price'&&row.recipe){const source=d.weapons.find(w=>w.id===row.recipe.swordId);const cost=node('span',String(2*source.price+row.recipe.fee));cost.dataset.recipeCost=row.id;cell(tr,cost)}
        else if(key==='gatheringPower'&&row.type!=='axe')cell(tr,'—');
        else if(key==='rarity'){
          const tiers=Array.isArray(snapshot.weaponRarities)?snapshot.weaponRarities:[];
          if(!tiers.includes(row[key])){cell(tr,node('span','Refresh after updating rarity data'));continue;}
          const pick=select(tiers.map(v=>[v,rarityName(v)]),row[key],v=>{row[key]=v;rarityRank(td,tiers,v);change()});
          pick.setAttribute('aria-label','Weapon rarity');
          const td=cell(tr,pick);rarityRank(td,tiers,row[key]);
        }
        else if(key==='attackSpeed'&&tab==='monsters'){
          const input=number(row[key],v=>{row[key]=v});input.min='1';input.max='400';input.step='1';
          input.setAttribute('aria-label',`${row.nameEn||row.id} Attack Speed`);
          input.title='Attack cycle: 300 / Attack Speed seconds. Values below 25 use 25 in combat.';cell(tr,input);
        }
        else if(key==='attackDelayMs'){
          const input=number(row[key],v=>{row[key]=v});input.min='0';input.max='5000';input.step='1';
          input.setAttribute('aria-label',`${row.nameEn||row.id} Attack Delay in milliseconds`);
          input.title='Pause before attack. Effective delay is limited to 50% of the attack cycle.';cell(tr,input);
        }
        else if(key==='aggroRadiusStuds'){const input=number(row[key],v=>speciesEdit(row,key,v,body));input.dataset.row=row.id;input.dataset.field=key;cell(tr,input)}
        else cell(tr,number(row[key],v=>{row[key]=v;updateDerived();if(tab==='levels'&&key==='xpNext'){let sum=0;for(const r of d.levels){xpCells.get(r).textContent=String(sum);sum+=r.xpNext||0}}}));
      }
      if(tab==='levels'){cell(tr,String(total));xpCells.set(row,tr.lastElementChild);total+=row.xpNext||0}
      if(tab==='weapons'){gradeCell=node('span');cell(tr,gradeCell);derived=node('span');cell(tr,derived);updateDerived();const recipe=node('span');if(row.recipe){recipe.textContent=`2 × ${label(row.recipe.swordId)} + `;recipe.append(number(row.recipe.fee,v=>{row.recipe.fee=v}));}cell(tr,recipe)}
      body.append(tr);
    }
    const keys=[...columns];if(tab==='monsters')keys.unshift('loot');
    if(tab==='levels')keys.push('totalXp');
    if(tab==='weapons')keys.push('grade','derivedAttack','recipe');
    tableView(body,tab,keys);
  }
  async function load(force=false){if(busy)return;if(hasChanges()&&!force){render();return}if(hasChanges()&&!confirm('Discard unsaved Database changes?'))return;busy=true;status('Loading…');try{snapshot=await request('/api/balance');dirty=false;spawnChanges.clear();spawnData=null;status('Ready')}catch(e){status(e.message)}finally{busy=false;render()}}
  async function save(){
    if(busy||!snapshot||!hasChanges())return;
    busy=true;$('balance-save').disabled=true;const content=$('balance-content');content.inert=true;$('balance-tabs').inert=true;
    let balanceSaved=false;
    try{
      if(dirty){snapshot=await request('/api/balance',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({balance:snapshot.balance,revision:snapshot.revision})});dirty=false;balanceSaved=true;if(!spawnChanges.size)spawnData=null;else if(spawnData)spawnData.monsterRarityOffsets=snapshot.balance.monsterRarityOffsets}
      if(spawnChanges.size){
        const result=await request('/api/monster-spawns/database-update',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({updates:[...spawnChanges.values()]})});
        if(spawnData)for(const r of result.records){const i=spawnData.records.findIndex(v=>v.spawnId===r.spawnId);if(i>=0)spawnData.records[i]=r}
        spawnChanges.clear();
      }
      status('Saved · Rojo Sync required');
    }catch(e){status((balanceSaved?'Balance saved; spawn changes unsaved · ':'')+e.message)}
    finally{busy=false;content.inert=false;$('balance-tabs').inert=false;render()}
  }

  $('balance-reload').onclick=()=>load(true);$('balance-save').onclick=save;
  let logsLoading=false;
  async function loadLogs(){
    if(logsLoading)return;logsLoading=true;
    const status=$('balance-logs-status'),rows=$('balance-logs-rows'),refresh=$('balance-logs-refresh');
    refresh.disabled=true;status.textContent='Loading…';
    try{
      const data=await request('/api/balance/logs');
      rows.replaceChildren(...data.entries.map(entry=>{
        const li=node('li',entry.message+' · M'+entry.patch);return li;
      }));status.textContent=data.entries.length?'':'No changes yet';
    }catch(e){rows.replaceChildren();status.textContent=e.message}
    finally{logsLoading=false;refresh.disabled=false}
  }
  $('balance-logs-refresh').onclick=loadLogs;
  window.game1BalanceSkills=(kind)=>{
    skillsKind=kind;$('balance-search').value='';
    const panel=$('balance-panel');$('skills-effects-host').append(panel);panel.hidden=false;panel.classList.add('skills-effects-embedded');
    $('balance-tabs').hidden=true;$('balance-save').title='Saves the complete shared Database draft, including changes in other sections.';
    if(snapshot)render();else load();
  };
  window.game1BalanceRestore=()=>{
    if(!skillsKind)return;skillsKind=null;
    const panel=$('balance-panel');$('database-view').insertBefore(panel,$('balance-logs-panel'));
    panel.classList.remove('skills-effects-embedded');$('balance-tabs').hidden=false;$('balance-save').title='';
  };
  window.game1BalanceOpen=(target='main')=>{
    for(const [key,panel,nav] of [['main','balance-panel','nav-balance'],['history','database-history-panel','nav-asset-audit'],['logs','balance-logs-panel','nav-balance-logs']]){
      $(panel).hidden=target!==key;$(nav).classList.toggle('active',target===key);
    }
    if(target==='history')window.game1AssetAuditLoad?.();
    else if(target==='logs')loadLogs();
    else {load();window.game1WeaponMovementLoad?.()}
  };
})();
