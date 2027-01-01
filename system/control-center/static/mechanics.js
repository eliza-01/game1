/* Compact mechanics tech cards + isolated, validated heat-source tuning. */
(() => {
  'use strict';
  const root = document.getElementById('mechanics-view');
  if (!root) return;
  const get = id => document.getElementById(id);
  const state = {catalog: null, domain: 'house', query: '', open: null, mode: new Map(), sources: new Map(), errors: new Map(), fireplaceSettings: null, fireplaceLimits: null, fireplaceBusy: false};
  state.mode.set('chest','settings');
  state.mode.set('woodcutting','settings');
  state.mode.set('crystal-ore','settings');
  state.mode.set('fishing','settings');
  state.mode.set('enchant','settings');
  state.mode.set('day-night','settings');
  state.mode.set('zone-entrances','settings');
  state.mode.set('windmill-02','settings');
  state.mode.set('gates-01','settings');
  state.mode.set('grass-02','settings');
  state.mode.set('character-swimming','settings');
  const DOMAIN_KEY = 'game1.mechanics.domain.v1';
  try {state.domain = localStorage.getItem(DOMAIN_KEY) || 'house';if(state.domain==='windmill')state.domain='assets';} catch {}

  function element(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = String(text);
    return node;
  }
  function currentDomain() {
    return state.catalog?.domains?.find(domain => domain.id === state.domain) || null;
  }
  function status(message, error = false) {
    const node = get('mechanics-status');
    node.textContent = message;
    node.classList.toggle('mx-error', error);
    node.hidden = !message;
  }
  function setDomain(id) {
    if (!state.catalog?.domains.some(d => d.id === id)) return;
    state.domain = id;
    state.open = id==='enchant'?'enchant':id==='time'?'day-night':id==='entrances'?'zone-entrances':null;
    state.query = '';
    get('mechanics-search').value = '';
    try {localStorage.setItem(DOMAIN_KEY, id);} catch {}
    render();
  }
  function renderTabs() {
    const host = get('mechanics-domains');
    host.replaceChildren();
    for (const domain of state.catalog.domains) {
      const button = element('button', 'mx-domain', domain.label);
      button.type = 'button';
      button.role = 'tab';
      button.id = `mx-tab-${domain.id}`;
      button.setAttribute('aria-selected', domain.id === state.domain ? 'true' : 'false');
      button.setAttribute('aria-controls', 'mechanics-list');
      const count = element('span', 'mx-tab-count', domain.items.length);
      button.append(count);
      button.addEventListener('click', () => setDomain(domain.id));
      host.append(button);
    }
  }
  function makeButton(text, active, callback) {
    const button = element('button', 'mx-switch'+(active?' active':''), text);
    button.type = 'button';
    button.setAttribute('aria-pressed', String(active));
    button.addEventListener('click', callback);
    return button;
  }
  function selectMode(item, body, mode) {
    state.mode.set(item.id, mode);
    renderBody(item, body);
  }
  const TUNING_LABELS = {
    FuelDurationSeconds: ['Дрова · сек', 'House'],
    EmbersDurationSeconds: ['Угли · сек', 'House'],
    CampfireDurationSeconds: ['Костёр · сек', 'Campfire'],
    CookingSecondsOnFire: ['Готовка на огне · сек', 'Cooking'],
    CookingSecondsOnEmbers: ['Готовка на углях · сек', 'Cooking'],
  };
  async function loadSettings(item, body) {
    if (state.fireplaceSettings || state.fireplaceBusy) return;
    state.fireplaceBusy = true;
    try {
      const response = await fetch('/api/mechanics/fireplace-settings');
      const data = await response.json();
      if (!response.ok || !data.settings) throw new Error(data.error || `HTTP ${response.status}`);
      state.fireplaceSettings = data.settings;
      state.fireplaceLimits = data.limits;
      if (body.isConnected) renderBody(item, body);
    } catch (error) {status(`Настройки: ${error.message}`, true);}
    finally {state.fireplaceBusy = false;}
  }
  function renderSettings(item, body, host) {
    if (!state.fireplaceSettings) {
      host.append(element('p','mx-footnote','Загрузка параметров…'));
      void loadSettings(item, body);
      return;
    }
    const form = element('form', 'mx-settings');
    const grid = element('div', 'mx-setting-grid');
    const entries = Object.entries(state.fireplaceSettings);
    for (const [key, value] of entries) {
      if (!TUNING_LABELS[key]) continue;
      const [title, group] = TUNING_LABELS[key];
      const field = element('label', 'mx-setting');
      const name = element('span', 'mx-setting-name', title);
      const input = element('input');
      const limits = state.fireplaceLimits?.[key] || [1, 7200];
      input.type = 'number';
      input.step = '1';
      input.min = String(limits[0]);
      input.max = String(limits[1]);
      input.value = String(value);
      input.required = true;
      input.name = key;
      input.setAttribute('aria-label', title);
      field.append(name, input, element('small','mx-setting-group',group));
      grid.append(field);
    }
    form.append(grid);
    const actions = element('div','mx-settings-actions');
    const save = element('button','primary','Сохранить настройки');
    save.type = 'submit';
    actions.append(save);
    actions.append(element('p','mx-footnote','После сохранения обнови Studio Sync и перезапусти Play. Fire Tuner на существующих кострах сохраняет свои настройки. Fireplace attachment scales и USE/AIM: World Interaction → Sockets → Real Estate.'));
    form.append(actions);
    form.addEventListener('submit', async event => {
      event.preventDefault();
      if (state.fireplaceBusy || !form.reportValidity()) return;
      const values = Object.fromEntries(entries.map(([key,value]) => [key,form.elements.namedItem(key) ? Number(form.elements.namedItem(key).value) : value]));
      save.disabled = true;
      state.fireplaceBusy = true;
      try {
        const response = await fetch('/api/mechanics/fireplace-settings',{
          method:'POST',headers:{'Content-Type':'application/json'},
          body:JSON.stringify({settings:values,expected:state.fireplaceSettings}),
        });
        const data = await response.json();
        if (!response.ok || !data.settings) throw new Error(data.error || `HTTP ${response.status}`);
        state.fireplaceSettings = data.settings;
        state.sources.delete(`${item.id}:fireplace-config`);
        status('Настройки сохранены · требуется Studio Sync и перезапуск Play.');
        if (body.isConnected) renderBody(item, body);
      } catch (error) {status(`Настройки: ${error.message}`,true);}
      finally {state.fireplaceBusy = false;save.disabled = false;}
    });
    host.append(form);
  }
  const ASSET_SETTINGS = {
    'chest': {group:'assetMechanics', slug:'chest_01', fields:[
      ['openDegrees','Open angle · °','number',1,180],
      ['openSeconds','Open · sec','number',0.1,10],
      ['closeSeconds','Close · sec','number',0.1,10],
      ['reverse','Reverse direction','checkbox'],
    ]},
    'character-swimming': {group:'playerSwimming', fields:[
      ['enabled','Swimming enabled','checkbox'],
      ['speedMultiplier','Speed · run multiplier','number',0.1,1],
      ['idleImmersionStuds','Idle immersion · studs','number'],
      ['moveImmersionStuds','Move immersion · studs','number'],
      ['jumpHeightMultiplier','Jump height · multiplier','number',0.1,4],
      ['bobAmplitude','Bobbing · studs','number',0,0.2],
      ['bobPeriod','Bobbing · sec','number',1,8],
    ]},
    'windmill-02': {group:'rotations', slug:'windmill_02', fields:[
      ['enabled','Вращение включено','checkbox'],
      ['secondsPerRevolution','360° · секунд','number',0.25,120],
    ]},
    'grass-02': {group:'assetMechanics', slug:'grass_02', fields:[
      ['enabled','Grass mechanics','checkbox'],
      ['windEnabled','Wind sway','checkbox'],
      ['contactEnabled','Player reaction · bend','checkbox'],
      ['leafBurstEnabled','Player reaction · leaf burst','checkbox'],
      ['windDegrees','Wind bend · degrees','number',0,30],
      ['windPeriod','Wind period · sec','number',0.25,30],
      ['windDirection','Wind direction · degrees (+X → +Z)','number',0,360],
      ['windWavelength','Wind wave · studs','number',2,200],
      ['contactRadius','Interaction radius · studs','number',0.5,12],
      ['contactDegrees','Interaction bend · degrees','number',0,65],
      ['recoverySeconds','Recovery time · sec','number',0.1,5],
      ['nearDistance','Near animation · studs','number',5,100],
      ['farDistance','Far animation · studs','number',5,160],
      ['maxBones','Max active bones · High','number',12,600,1],
    ]},
    'gates-01': {group:'assetMechanics', slug:'gates_01', fields:[
      ['openSeconds','Открытие · сек','number',0.25,10],
      ['closeSeconds','Закрытие · сек','number',0.25,10],
      ['openDistance','Автооткрытие · studs','number',1,99],
      ['closeDistance','Автозакрытие · studs','number',2,100],
      ['reverse','Обратное направление','checkbox'],
    ]},
  };
  async function renderAssetSettings(item, host) {
    const spec = ASSET_SETTINGS[item.id];
    host.append(element('p','mx-footnote','Загрузка параметров…'));
    try {
      const response = await fetch('/api/options');
      const data = await response.json();
      const values = spec.slug ? data[spec.group]?.[spec.slug] : data[spec.group];
      if (!response.ok || !values) throw new Error(data.error || 'Настройки недоступны');
      if (!host.isConnected) return;
      host.replaceChildren();
      const form = element('form','mx-settings');
      const grid = element('div','mx-setting-grid');
      for (const [key,label,type,min,max,step] of spec.fields) {
        const field=element('label','mx-setting');
        const input=element('input');
        input.type=type;input.name=key;
        if(type==='checkbox')input.checked=values[key]===true;
        else {if(min!==undefined)input.min=String(min);if(max!==undefined)input.max=String(max);input.step=String(step??'any');input.required=true;input.value=String(values[key]);}
        field.append(element('span','mx-setting-name',label),input);
        grid.append(field);
      }
      const actions=element('div','mx-settings-actions');
      const save=element('button','primary','Сохранить настройки');save.type='submit';
      actions.append(save,element('p','mx-footnote','После сохранения: Rojo Sync / новый Play.'));
      form.append(grid);
      if(item.id==='grass-02')form.append(element('p','mx-footnote','Wind, bend and leaf burst are independent. Grass mechanics is the master switch. Leaf asset, burst size, cooldown and pool are shared with Options → Flora.'));
      form.append(actions);host.append(form);
      form.addEventListener('submit',async event=>{
        event.preventDefault();
        if(save.disabled||!form.reportValidity())return;
        const next=Object.fromEntries(spec.fields.map(([key,label,type])=>{
          const input=form.elements.namedItem(key);
          return [key,type==='checkbox'?input.checked:input.valueAsNumber];
        }));
        if(item.id==='grass-02' && next.nearDistance>next.farDistance){
          status('Near animation must not exceed Far animation.',true);return;
        }
        if(item.id==='gates-01' && next.closeDistance<next.openDistance+1){
          status('Дистанция закрытия должна быть минимум на 1 stud больше дистанции открытия.',true);return;
        }
        save.disabled=true;
        try {
          const response=await fetch('/api/options',{method:'POST',headers:{'Content-Type':'application/json'},
            body:JSON.stringify({[spec.group]:spec.slug ? {[spec.slug]:next} : next})});
          const data=await response.json();
          if(!response.ok||!(spec.slug ? data[spec.group]?.[spec.slug] : data[spec.group]))throw new Error(data.error||`HTTP ${response.status}`);
          state.sources.delete(`${item.id}:windmill-options`);
          status('Настройки сохранены · Rojo Sync / новый Play.');
        }catch(error){status(`Настройки: ${error.message}`,true);}
        finally{save.disabled=false;}
      });
    }catch(error){if(host.isConnected)host.replaceChildren(element('p','mx-error',error.message));}
  }
  async function renderWoodCarry(host) {
    const section=element('div','mx-card-content');host.append(section);
    section.append(element('p','mx-lead','Wood carry · firewood_02 · pelvis · 1 wide × 3 deep × 10 high'));
    try {
      const response=await fetch('/api/mechanics/wood-carry-settings'),data=await response.json();
      if(!response.ok||!data.settings)throw new Error(data.error||`HTTP ${response.status}`);
      if(!host.isConnected)return;
      const form=element('form','mx-settings'),grid=element('div','mx-setting-grid');
      const labels={BackOffset:'Back offset · studs',HorizontalGap:'Depth gap · studs',VerticalGap:'Vertical gap · studs',HeightOffset:'Height offset · studs',RotationX:'Rotation X · °',RotationY:'Rotation Y · °',RotationZ:'Rotation Z · °'};
      for(const [key,value] of Object.entries(data.settings)){
        const field=element('label','mx-setting'),input=element('input');
        input.type='number';input.name=key;input.required=true;input.step='any';
        const [min,max]=data.limits[key];input.min=String(min);input.max=String(max);input.value=String(value);
        field.append(element('span','mx-setting-name',labels[key]),input);grid.append(field);
      }
      const save=element('button','primary','Save carry');save.type='submit';
      form.append(grid,save,element('p','mx-footnote','1 Wood = 1 visible log, up to 30. Inventory is not capped. Restart Play after Save.'));section.append(form);
      form.addEventListener('submit',async event=>{
        event.preventDefault();if(!form.reportValidity()||save.disabled)return;save.disabled=true;
        try {
          const settings=Object.fromEntries(Object.keys(data.settings).map(k=>[k,Number(form.elements.namedItem(k).value)]));
          const result=await fetch('/api/mechanics/wood-carry-settings',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({settings,expected:data.settings})});
          const body=await result.json();if(!result.ok)throw new Error(body.error||`HTTP ${result.status}`);
          data.settings=body.settings;status('Wood carry saved · Studio Sync required.');
        }catch(error){status(error.message,true)}finally{save.disabled=false}
      });
    }catch(error){section.append(element('p','mx-error',error.message));}
  }
  async function renderGathering(host) {
    host.append(element('p','mx-lead','christmas_tree_03 · Axe · Wood #1'));
    try {
      const response=await fetch('/api/mechanics/gathering-settings');
      const data=await response.json();
      if(!response.ok||!data.settings)throw new Error(data.error||`HTTP ${response.status}`);
      if(!host.isConnected)return;
      const form=element('form','mx-settings'),grid=element('div','mx-setting-grid');
      const labels={ResourceHP:'Resource HP',RewardQuantity:'Wood per tree',RespawnSeconds:'Respawn after sink · sec',ImpactDegrees:'Max bend · °',ImpactDurationMs:'Recovery · ms',ImpactSpreadDegrees:'Direction variation · °'};
      const reaction=element('div','mx-setting-grid');
      for(const [key,value] of Object.entries(data.settings)){
        const field=element('label','mx-setting'),input=element('input');
        input.type='number';input.name=key;input.required=true;input.step='1';
        const [min,max]=data.limits[key];
        if(min!=null)input.min=String(min);if(max!=null)input.max=String(max);input.value=String(value);
        field.append(element('span','mx-setting-name',labels[key]),input);(key.startsWith('Impact')?reaction:grid).append(field);
      }
      const actions=element('div','mx-settings-actions'),save=element('button','primary','Save');save.type='submit';
      actions.append(save,element('p','mx-footnote','Wood is granted per hit from the total tree yield. Range and arc: equipped weapon. Gathering Power: Database → Weapons. Angles have no gameplay ceiling; 0° bend disables the reaction. Sync Studio and restart Play after Save.'));
      form.append(element('p','mx-footnote','Resource'),grid,element('p','mx-footnote','Hit reaction · three bones'),reaction,actions);host.append(form);
      form.addEventListener('submit',async event=>{
        event.preventDefault();if(!form.reportValidity()||save.disabled)return;
        save.disabled=true;
        try{
          const settings=Object.fromEntries(Object.keys(data.settings).map(k=>[k,Number(form.elements.namedItem(k).value)]));
          const result=await fetch('/api/mechanics/gathering-settings',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({settings,expected:data.settings})});
          const body=await result.json();if(!result.ok)throw new Error(body.error||`HTTP ${result.status}`);
          data.settings=body.settings;status('Gathering saved · Studio Sync required.');
          state.sources.delete('woodcutting:gathering-profile');
        }catch(error){status(error.message,true)}finally{save.disabled=false}
      });
      void renderWoodCarry(host);
    } catch(error){host.append(element('p','mx-error',error.message));}
  }
  async function renderEntrances(host) {
    host.append(element('p','mx-lead','Zone entrances / server-authoritative level access'));
    try {
      const response=await fetch('/api/mechanics/entrances-settings'),data=await response.json();
      if(!response.ok||!data.settings)throw Error(data.error||`HTTP ${response.status}`);
      if(!host.isConnected)return;
      const form=element('form','mx-settings'),fields=new Map();
      const labels={minimumLevel:'Minimum entry level',openingSpeed:'Opening / closing speed (studs/sec)'};
      for(const [id,row] of Object.entries(data.settings)){
        const section=element('section','mx-doc-section');
        section.append(element('h4','',row.label),element('code','mx-token',id));
        const grid=element('div','mx-setting-grid'),inputs={};
        for(const [key,label] of Object.entries(labels)){
          const field=element('label','mx-setting'),input=element('input');
          input.type='number'; input.required=true; input.step=key==='minimumLevel'?'1':'any';
          input.min=String(data.limits[key][0]);input.max=String(data.limits[key][1]);input.value=String(row[key]);
          field.append(element('span','',label),input); grid.append(field); inputs[key]=input;
        }
        fields.set(id,inputs);section.append(grid);form.append(section);
      }
      const actions=element('div','mx-actions'),save=element('button','mx-switch active','Save entrances');
      save.type='submit';actions.append(save,element('p','mx-footnote','Entry requires the minimum level. Exit always allowed. Save, Sync Studio and restart Play.'));
      form.append(actions);host.append(form);
      form.onsubmit=async event=>{
        event.preventDefault();save.disabled=true;
        try{
          const settings=Object.fromEntries(Object.entries(data.settings).map(([id,row])=>[id,{label:row.label,minimumLevel:Number(fields.get(id).minimumLevel.value),openingSpeed:Number(fields.get(id).openingSpeed.value)}]));
          const response=await fetch('/api/mechanics/entrances-settings',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({settings,expected:data.settings})});
          const result=await response.json();if(!response.ok)throw Error(result.error||`HTTP ${response.status}`);
          data.settings=result.settings;state.sources.delete('zone-entrances:entrances-settings');state.sources.delete('zone-entrances:entrances-registry');
          status('Entrances saved; Studio Sync required.');
        }catch(error){status(error.message,true)}finally{save.disabled=false}
      };
    }catch(error){host.append(element('p','mx-error',error.message));}
  }
  async function renderOre(host) {
    host.append(element('p','mx-lead','Crystal Ore / Hands only / authored deposits'));
    try {
      const response=await fetch('/api/mechanics/ore-settings');const data=await response.json();
      if(!response.ok||!data.settings)throw new Error(data.error||`HTTP ${response.status}`);
      if(!host.isConnected)return;
      const form=element('form','mx-settings'),grid=element('div','mx-setting-grid');
      const labels={HitsToDeplete:'Hits to deplete',OrePerHit:'Ore per hit',RespawnSeconds:'Respawn seconds',ShardsPerHit:'Crystal shards per hit',NormalOreChance:'Iron ore chance (%)',CrystalOreChance:'Crystal ore chance (%)'};
      for(const [key,value] of Object.entries(data.settings)){
        const field=element('label','mx-setting'),input=element('input');input.type='number';input.name=key;input.required=true;input.step='1';
        const [min,max]=data.limits[key];input.min=String(min);input.max=String(max);input.value=String(value);
        field.append(element('span','mx-setting-name',labels[key]),input);grid.append(field);
      }
      const actions=element('div','mx-settings-actions'),save=element('button','primary','Save');save.type='submit';
      const chanceNote=element('p','mx-footnote','');
      const updateChances=()=>{
        const normal=Number(form.elements.namedItem('NormalOreChance').value),crystal=form.elements.namedItem('CrystalOreChance');
        const total=normal+Number(crystal.value);
        crystal.setCustomValidity(total>100?'Total ore chance cannot exceed 100%':'');
        chanceNote.textContent=total>100?'Total ore chance must be 100% or less.':`No loot: ${100-total}% per hit. One ore type per hit.`;
      };
      actions.append(save,element('p','mx-footnote','Whole deposit disappears after depletion. Empty hands only. Save, Sync Studio and restart Play.'));
      form.append(grid,chanceNote,actions);host.append(form);form.addEventListener('input',updateChances);updateChances();
      form.onsubmit=async event=>{event.preventDefault();updateChances();if(!form.reportValidity()||save.disabled)return;save.disabled=true;
        try{const settings=Object.fromEntries(Object.keys(data.settings).map(k=>[k,Number(form.elements.namedItem(k).value)]));
          const response=await fetch('/api/mechanics/ore-settings',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({settings,expected:data.settings})});
          const result=await response.json();if(!response.ok)throw new Error(result.error||`HTTP ${response.status}`);
          data.settings=result.settings;state.sources.delete('crystal-ore:ore-profile');status('Ore saved; Studio Sync required.');
        }catch(error){status(error.message,true)}finally{save.disabled=false}};
    }catch(error){host.append(element('p','mx-error',error.message));}
  }
  function fishingCatchTable(data,inputs) {
    const section=element('section','mx-fishing-section mx-fishing-catch');
    section.append(element('h4','','Улов по уровням удочек'),element('p','mx-footnote','Шансы при успешном улове. Веса пересчитываются только среди доступных редкостей; — означает, что уровень удочки не позволяет выловить эту рыбу. Стартовый D (1) и D (10) сохраняют прежние пределы улова.'));
    if(!data?.tiers?.length||!data?.rods?.length){section.append(element('p','mx-footnote','Нет зарегистрированных удочек или рыб.'));return {section,update:()=>{}};}
    const wrap=element('div','mx-fishing-matrix-wrap'), table=element('table','mx-fishing-matrix'), head=element('thead'),header=element('tr'),body=element('tbody');
    wrap.setAttribute('role','region');wrap.tabIndex=0;wrap.setAttribute('aria-label','Таблица доступного улова');
    const title=t=>t[0].toUpperCase()+t.slice(1);
    for(const text of ['Grade','Lvl',...data.tiers.map(t=>title(t.id))]){const cell=element('th','',text);cell.scope='col';header.append(cell);}
    data.tiers.forEach((tier,index)=>{header.cells[index+2].dataset.rarityTier=tier.id;header.cells[index+2].title=tier.species.map(f=>f.name['ru-ru']).join(', ');});
    head.append(header);table.append(head,body);wrap.append(table);section.append(wrap);
    const rows=data.rods.map(rod=>{
      const row=element('tr');row.dataset.rodGrade=rod.grade;row.dataset.rodId=rod.profileId;
      const label=element('th','',rod.grade);label.scope='row';label.title=rod.name;
      row.append(label,element('td','',String(rod.requiredLevel)));
      const cells=data.tiers.map((tier,index)=>{const cell=element('td','');cell.dataset.rarityTier=tier.id;cell.dataset.eligible=String(index<rod.maxTier);row.append(cell);return cell;});
      body.append(row);return {rod,cells};
    });
    const fish=element('div','mx-fishing-species');
    for(const tier of data.tiers){
      const group=element('div','mx-fishing-species-group');group.dataset.rarityTier=tier.id;
      group.append(element('strong','',title(tier.id)+' · '+tier.species.length));
      const names=element('span','',tier.species.map(f=>f.name['ru-ru']).join(', ')||'Нет видов');
      names.title=tier.species.map(f=>f.name['en-us']).join(', ');group.append(names);fish.append(group);
    }
    section.append(fish);
    const update=()=>{
      const weights=data.tiers.map(tier=>Number(inputs[title(tier.id)+'Weight']?.value));
      const valid=weights.every((weight,index)=>Number.isFinite(weight)&&weight>=0&&inputs[title(data.tiers[index].id)+'Weight']?.validity.valid);
      for(const {rod,cells} of rows){
        const accessible=data.tiers.map((tier,index)=>index<rod.maxTier&&tier.species.length>0&&valid?weights[index]:0);
        const total=accessible.reduce((a,b)=>a+b,0);
        cells.forEach((cell,index)=>{
          const eligible=index<rod.maxTier;
          cell.classList.toggle('mx-fishing-locked',!eligible);
          cell.classList.toggle('mx-fishing-zero',eligible&&accessible[index]===0);
          cell.textContent=!eligible?'—':!valid?'?':total>0?Number((100*accessible[index]/total).toFixed(2)).toLocaleString('ru-RU',{maximumFractionDigits:2})+'%':'0%';
          cell.title=!eligible?'Недоступно этому уровню удочки':accessible[index]===0?'Нет доступных видов или вес равен нулю':'Шанс этой редкости среди успешных уловов';
        });
      }
    };
    return {section,update};
  }
  async function renderFishing(host) {
    try {
      const response=await fetch('/api/mechanics/fishing-settings'),data=await response.json();
      if(!response.ok)throw Error(data.error);
      if(!host.isConnected)return;
      const form=element('form','mx-settings mx-fishing-settings'), sections=element('div','mx-fishing-sections');
      const labels={
        MaxDistanceStuds:['Дальность до воды · studs','От ног персонажа до доступной точки воды перед ним.'],
        CastDistanceStuds:['Дальность заброса · studs','Желаемая дальность от персонажа. Автоматически ограничена первым берегом и препятствиями.'],
        CatchChancePercent:['Шанс улова · %','Одна проверка после всех подсечек. Не шанс каждой подсечки.'],
        FirstBiteDelayMs:['Ожидание первой поклёвки · мс','Начинается после полного заброса и появления поплавка.'],
        TugCount:['Подсечек за цикл','Сколько полных анимаций control до вытягивания.'],
        TugIntervalMs:['Пауза между подсечками · мс','От конца одной подсечки до начала следующей.'],
        NextCastDelayMs:['Пауза до нового заброса · мс','После полного вытягивания и завершающей анимации.'],
        DisplaySeconds:['Рыба на земле · сек','Только время визуального отображения; в инвентаре она с момента улова.'],
      };
      const ranges={FirstBiteDelayMs:['FirstBiteDelayMinMs','FirstBiteDelayMaxMs'],TugCount:['TugCountMin','TugCountMax']};
      const rangeKeys=new Set(Object.values(ranges).flat());
      const fields={},inputs={};
      const makeInput=key=>{
        const input=element('input'),[min,max]=data.limits[key],weight=key.endsWith('Weight');
        input.type='number';input.name=key;input.required=true;input.step=weight||key==='CatchChancePercent'?'any':'1';input.min=min;input.max=max;input.value=data.settings[key];
        inputs[key]=input;
        return input;
      };
      for(const key of Object.keys(data.settings)){
        if(rangeKeys.has(key))continue;
        const field=element('label','mx-setting mx-fishing-field'),input=makeInput(key);
        let title,desc; if(labels[key]) [title,desc]=labels[key]; else title=key.startsWith('Quality')?key.match(/\d+/)[0]+' ★':key.replace('Weight','');
        field.append(element('span','mx-setting-name',title),input);
        if(desc)field.append(element('small','mx-fishing-hint',desc));
        fields[key]=field;
      }
      for(const [key,[min,max]] of Object.entries(ranges)){
        const [title,desc]=labels[key], group=element('div','mx-setting mx-fishing-field mx-fishing-range'),bounds=element('div','mx-fishing-bounds');
        for(const [bound,caption] of [[min,'Min'],[max,'Max']]){
          const label=element('label','mx-fishing-bound'),input=makeInput(bound);
          input.setAttribute('aria-label',title+' '+caption);
          label.append(element('span','',caption),input);bounds.append(label);
        }
        group.append(element('span','mx-setting-name',title),bounds,element('small','mx-fishing-hint',desc+' Случайное значение для каждого заброса.'));fields[key]=group;
      }
      function section(title,keys,description,compact=false){
        const section=element('section','mx-fishing-section'),grid=element('div','mx-setting-grid'+(compact?' mx-fishing-weights':''));
        section.append(element('h4','',title));if(description)section.append(element('p','mx-footnote',description));
        for(const key of keys)if(fields[key])grid.append(fields[key]);section.append(grid);return section;
      }
      const timing=element('section','mx-fishing-section mx-fishing-timing');
      timing.append(element('h4','','Анимации · автоматически'),element('p','mx-footnote','Длительность берётся из опубликованных клипов. Время подготовки не заменяет и не обрывает анимацию.'));
      const stages=element('div','mx-fishing-stages'),time=data.animationTiming||{}, names={fly:'Заброс',wait:'Ожидание (loop)',control:'Подсечка',pull:'Вытягивание',end:'Завершение'};
      const number=ms=>typeof ms==='number'?String(ms)+' мс':'нет клипа';
      for(const [key,title] of Object.entries(names)){
        const row=element('div','mx-fishing-stage');row.append(element('span','',title),element('strong','',time[key]?.minMs===time[key]?.maxMs?number(time[key]?.maxMs):number(time[key]?.minMs)+' – '+number(time[key]?.maxMs)));stages.append(row);
      }
      const estimate=element('p','mx-fishing-total');timing.append(stages,estimate);
      const updateEstimate=()=>{
        const val=key=>inputs[key].valueAsNumber;
        let ordered=true;
        for(const [min,max] of Object.values(ranges)){
          const inverted=val(min)>val(max);
          inputs[max].setCustomValidity(inverted?'Максимум должен быть не меньше минимума.':'');
          if(inverted)ordered=false;
        }
        const calculate=(bound,bite,count)=>time.fly?.[bound]+val(bite)+val(count)*time.control?.[bound]+Math.max(0,val(count)-1)*val('TugIntervalMs')+time.pull?.[bound]+time.end?.[bound]+val('NextCastDelayMs');
        const ready=['fly','control','pull','end'].every(p=>time[p]?.minMs>0);
        const low=calculate('minMs','FirstBiteDelayMinMs','TugCountMin'),high=calculate('maxMs','FirstBiteDelayMaxMs','TugCountMax');
        if(!ordered||!Object.values(inputs).every(input=>input.validity.valid)){
          estimate.textContent='Полный цикл: проверь настройки.';return;
        }
        estimate.textContent=ready&&Number.isFinite(low)&&Number.isFinite(high)?'Полный цикл ≈ '+(low===high?(high/1000).toFixed(2):(low/1000).toFixed(2)+'–'+(high/1000).toFixed(2))+' сек':'Полный цикл: сначала опубликуй все клипы рыбалки.';
      };
      const catches=fishingCatchTable(data.catchTable,inputs);
      form.addEventListener('input',()=>{updateEstimate();catches.update();});
      sections.append(section('Условия',['MaxDistanceStuds','CastDistanceStuds','CatchChancePercent']),section('Цикл рыбалки',['FirstBiteDelayMs','TugCount','TugIntervalMs','NextCastDelayMs']),timing,section('Отображение улова',['DisplaySeconds']),
          section('Редкость рыбы',['CommonWeight','UncommonWeight','RareWeight','MysticWeight','ImmortalWeight','HeroWeight'],'Относительные веса. Доступные редкости ограничены грейдом удочки.',true),catches.section,
          section('Качество рыбы',['Quality1Weight','Quality2Weight','Quality3Weight','Quality4Weight','Quality5Weight'],'Относительные веса. Независимы от редкости.',true));
      const actions=element('div','mx-settings-actions'),save=element('button','primary','Сохранить');save.type='submit';actions.append(save);
      form.append(sections,actions);host.append(form);updateEstimate();catches.update();
      form.onsubmit=async event=>{
        event.preventDefault();if(!form.reportValidity()||save.disabled)return;save.disabled=true;
        try{const settings=Object.fromEntries(Object.keys(data.settings).map(k=>[k,Number(form.elements.namedItem(k).value)]));
          const response=await fetch('/api/mechanics/fishing-settings',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({settings,expected:data.settings})});
          const result=await response.json();if(!response.ok)throw Error(result.error);
          data.settings=result.settings;state.sources.delete('fishing:fishing-profile');status('Fishing saved · restart Play after Sync.');
        }catch(error){status(error.message,true)}finally{save.disabled=false}
      };
    }catch(error){host.append(element('p','mx-error',error.message));}
  }
  function renderBody(item, body) {
    const mode = state.mode.get(item.id) || 'brief';
    body.replaceChildren();
    const switcher = element('div', 'mx-switcher');
    for (const [key, label] of [['brief','Кратко'], ['full','Полная карта'], ['scripts','Скрипты'], ...((item.id === 'fireplace' || item.id === 'woodcutting' || item.id === 'crystal-ore' || item.id === 'fishing' || item.id === 'enchant' || item.id === 'day-night' || item.id === 'zone-entrances' || ASSET_SETTINGS[item.id]) ? [['settings','Настройки']] : [])]) {
      switcher.append(makeButton(label, mode === key, () => selectMode(item, body, key)));
    }
    body.append(switcher);
    const content = element('div', 'mx-card-content');
    if (mode === 'brief') {
      content.append(element('p', 'mx-lead', item.summary));
      if (item.sockets?.length) {
        const label = element('div', 'mx-label', 'Сокеты / опоры');
        const tokens = element('div', 'mx-tokens');
        for (const socket of item.sockets) tokens.append(element('code', 'mx-token', socket));
        content.append(label, tokens);
      }
    } else if (mode === 'full') {
      content.append(element('p', 'mx-lead', item.summary));
      const sections = item.sections || [];
      for (const section of sections) {
        const sectionNode = element('section', 'mx-doc-section');
        sectionNode.append(element('h4', '', section.title));
        const list = element('ol', 'mx-steps');
        for (const line of section.lines) list.append(element('li', '', line));
        sectionNode.append(list);
        content.append(sectionNode);
      }
      const references = element('p', 'mx-footnote', 'Источники: действующие Luau-модули и техническая документация проекта. Полный текст доступен во вкладке «Скрипты».');
      content.append(references);
    } else if (mode === 'settings' && item.id === 'day-night') {
      void window.Game1DayNightEditor.render(content);
    } else if (mode === 'settings' && item.id === 'enchant') {
      void window.Game1EnchantPresetEditor.render(content);
    } else if (mode === 'settings' && item.id === 'fishing') {
      void renderFishing(content);
    } else if (mode === 'settings' && item.id === 'zone-entrances') {
      void renderEntrances(content);
    } else if (mode === 'settings' && item.id === 'crystal-ore') {
      void renderOre(content);
    } else if (mode === 'settings' && item.id === 'woodcutting') {
      void renderGathering(content);
    } else if (mode === 'settings' && item.id === 'fireplace') {
      renderSettings(item, body, content);
    } else if (mode === 'settings' && ASSET_SETTINGS[item.id]) {
      void renderAssetSettings(item, content);
    } else {
      content.append(element('p', 'mx-footnote', 'Исходный текст файлов проекта · только чтение. Содержимое загружается по запросу.'));
      const sourceList = element('div', 'mx-source-list');
      for (const source of item.sources || []) {
        const panel = element('details', 'mx-source');
        const summary = element('summary', 'mx-source-heading');
        summary.append(element('strong', '', source.title), element('code', '', source.path));
        const viewer = element('div', 'mx-source-viewer');
        viewer.append(element('p', 'mx-footnote', 'Открой файл, чтобы прочитать актуальную версию.'));
        panel.append(summary, viewer);
        panel.addEventListener('toggle', () => {
          if (panel.open) void loadSource(item.id, source, viewer);
        });
        sourceList.append(panel);
      }
      content.append(sourceList);
    }
    body.append(content);
  }
  async function loadSource(itemId, source, viewer) {
    const key = `${itemId}:${source.id}`;
    const present = state.sources.get(key);
    if (present !== undefined) {
      showSource(viewer, present);
      return;
    }
    if (viewer.dataset.loading === 'true') return;
    viewer.dataset.loading = 'true';
    viewer.replaceChildren(element('p','mx-footnote','Загрузка файла…'));
    try {
      const response = await fetch(`/api/mechanics/source?item=${encodeURIComponent(itemId)}&source=${encodeURIComponent(source.id)}`);
      const data = await response.json();
      if (!response.ok || typeof data.content !== 'string') throw new Error(data.error || `HTTP ${response.status}`);
      state.sources.set(key, data.content);
      if (viewer.isConnected) showSource(viewer, data.content);
    } catch (error) {
      if (viewer.isConnected) viewer.replaceChildren(element('p', 'mx-error', `Не удалось открыть файл: ${error.message}`));
    } finally {viewer.dataset.loading = 'false';}
  }
  function showSource(viewer, content) {
    const code = element('code', '', content);
    const pre = element('pre', 'mx-code');
    pre.append(code);
    viewer.replaceChildren(pre);
  }
  function addCard(item, host) {
    const details = element('details', 'mx-card');
    details.dataset.id = item.id;
    const summary = element('summary', 'mx-card-head');
    summary.append(element('span', 'mx-chevron', '›'));
    const label = element('span', 'mx-card-title', item.title);
    const brief = element('span', 'mx-card-subtitle', item.summary);
    const name = element('span', 'mx-card-name');
    name.append(label, brief);
    summary.append(name, element('span','mx-kind',item.kind));
    const body = element('div', 'mx-card-body');
    details.append(summary, body);
    details.open = state.open === item.id;
    if (details.open) renderBody(item, body);
    details.addEventListener('toggle', () => {
      if (!details.isConnected) return;
      if (details.open) {
        state.open = item.id;
        if (!body.children.length) renderBody(item, body);
        for (const other of host.querySelectorAll('.mx-card[open]')) if (other !== details) other.open = false;
      } else if (state.open === item.id) state.open = null;
    });
    host.append(details);
  }
  function render() {
    const domain = currentDomain();
    if (!domain) return;
    renderTabs();
    get('mechanics-domain-title').textContent = domain.label;
    get('mechanics-domain-description').textContent = domain.description;
    const query = state.query.trim().toLocaleLowerCase('ru');
    const filtered = domain.items.filter(item =>
      [item.title,item.summary,item.kind,item.group||'',...(item.sockets||[])].join(' ').toLocaleLowerCase('ru').includes(query));
    get('mechanics-result-count').textContent = `${filtered.length} / ${domain.items.length}`;
    const host = get('mechanics-list');
    host.replaceChildren();
    if (!filtered.length) {
      host.append(element('div','mx-empty',domain.items.length
        ? 'По запросу ничего не найдено.'
        : 'Карты этого раздела пока не опубликованы. Для NPC и Monster предусмотрены индивидуальные карточки и ссылки на скрипты каждого вида.'));
      return;
    }
    let group = null;
    for (const item of filtered) {
      if (item.group && item.group !== group) {
        group = item.group;
        host.append(element('h4','mx-footnote',group));
      }
      addCard(item, host);
    }
  }
  let loading = null;
  async function load() {
    if (state.catalog) return;
    if (loading) return loading;
    status('Загрузка технических карт…');
    loading = (async () => {
      try {
        const response = await fetch('/api/mechanics');
        const data = await response.json();
        if (!response.ok || !Array.isArray(data.domains)) throw new Error(data.error || `HTTP ${response.status}`);
        state.catalog = data;
        if (!currentDomain()) state.domain = 'house';
        render();
        status('');
      } catch (error) {status(`Не удалось загрузить Mechanics: ${error.message}`, true);}
      finally {loading = null;}
    })();
    return loading;
  }
  get('mechanics-refresh').addEventListener('click', () => {
    state.catalog = null;
    state.fireplaceSettings = null;
    state.sources.clear();
    state.open = null;
    get('mechanics-list').replaceChildren();
    void load();
  });
  get('mechanics-search').addEventListener('input', event => {
    state.query = event.target.value;
    render();
  });
  window.game1MechanicsLoad = () => {
    // Sockets and Mechanics share one CAS document. Refresh timer settings
    // when returning from another view so a stale draft cannot hide a scale edit.
    if(state.catalog && !state.fireplaceBusy){
      state.fireplaceSettings=null;
      if(state.open==='fireplace'&&state.mode.get('fireplace')==='settings')render();
    }
    return load();
  };
})();
