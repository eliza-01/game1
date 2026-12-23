/* Authoring only: modal edits a private copy; the shared Database draft owns persistence. */
(() => {
  const el=(tag,text)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=text;return n};
  const button=(text,action)=>{const b=el('button',text);b.type='button';b.onclick=action;return b};
  const copy=value=>structuredClone(value);
  const fields={
    hp:'HP',damage:'Damage (ATK)',critChance:'Crit %',xp:'XP',attackRange:'Attack range (studs)',
    attackSpeed:'ASPD',attackDelayMs:'Attack delay (ms)',runSpeed:'Run speed (/10 studs/s)',aggroRadiusStuds:'Aggro radius (studs)'
  };
  function strongest(rows,level){
    return rows.filter(r=>r.level===level).sort((a,b)=>b.damage-a.damage||a.id.localeCompare(b.id))[0];
  }
  function nextId(rows){
    if(rows.length>=9999)throw Error('Maximum 9999 monster profiles reached.');
    return 'monster_'+String(rows.length+1).padStart(4,'0');
  }
  function open(snapshot,mode,changed){
    if(document.querySelector('.monster-profile-dialog'))return;
    const d=snapshot.balance,tiers=snapshot.monsterRarities,limits=snapshot.monsterFieldLimits;
    if(!limits){alert('Refresh Control Center to enable monster creation.');return}
    let id;
    try{id=nextId(d.monsters)}catch(e){alert(e.message);return}
    let row,localBalance,source;
    const dialog=el('dialog');dialog.className='monster-profile-dialog';
    const title=el('h3',mode==='duplicate'?'Duplicate monster':'Create monster');title.id='monster-profile-title';dialog.setAttribute('aria-labelledby',title.id);
    const header=el('header');header.append(title,el('small',id+' · new Database profile'));
    const selectors=el('div');selectors.className='monster-profile-selectors';
    const grid=el('div');grid.className='monster-profile-grid';
    const linkRow=el('div');linkRow.className='monster-profile-links';
    const info=el('p');info.className='monster-profile-info';
    const status=el('p');status.className='monster-profile-status';status.setAttribute('aria-live','polite');
    const actions=el('footer'),cancel=button('Cancel',close),apply=button('Add to draft',commit);
    apply.className='primary';actions.append(cancel,apply);
    dialog.append(header,selectors,info,grid,linkRow,status,actions);
    function close(){dialog.close();dialog.remove()}
    dialog.oncancel=e=>{e.preventDefault();close()};
    function field(container,label,input){
      const wrap=el('label',label);wrap.append(input);container.append(wrap);return input;
    }
    function select(options,value,fn,label){
      const pick=el('select');pick.setAttribute('aria-label',label);
      for(const [key,text] of options){const o=el('option',text);o.value=key;pick.append(o)}
      pick.value=String(value);pick.onchange=()=>fn(pick.value);return pick;
    }
    const levels=Array.from(new Set(d.monsters.map(r=>r.level))).sort((a,b)=>a-b);
    const level=field(selectors,'Level',select(levels.map(v=>[v,String(v)]),levels[0],value=>{
      if(mode==='create')load(strongest(d.monsters,Number(value)));else{row.level=Number(value);validate()}
    },'Profile level'));
    let sourcePick;
    if(mode==='duplicate'){
      sourcePick=field(selectors,'Copy from ID',select(d.monsters.map(r=>[r.id,r.id+' · '+(r.nameEn||'Unnamed')+' · Lv.'+r.level]),d.monsters[0].id,value=>load(d.monsters.find(r=>r.id===value)),'Duplicate source ID'));
    }
    function load(template){
      source=template;row={...copy(template),id};level.value=String(row.level);
      if(sourcePick)sourcePick.value=source.id;
      localBalance={...d,monsterModels:{},monsterLoot:{},monsterDebuffs:{}};
      if(d.monsterModels[source.id])localBalance.monsterModels[id]=d.monsterModels[source.id];
      if(d.monsterLoot[source.id])localBalance.monsterLoot[id]=copy(d.monsterLoot[source.id]);
      if(d.monsterDebuffs[source.id])localBalance.monsterDebuffs[id]=copy(d.monsterDebuffs[source.id]);
      info.textContent='Template: '+source.id+' · '+(source.nameEn||'Unnamed')+' · ATK '+source.damage+(mode==='create'?' (highest at level)':'')+'. Existing profile stays unchanged.';
      draw();
    }
    function draw(){
      grid.replaceChildren();
      for(const [key,label] of [['nameEn','Name EN'],['nameRu','Name RU']]){
        const input=el('input');input.type='text';input.maxLength=100;input.value=row[key];input.setAttribute('aria-label',label);input.oninput=()=>{row[key]=input.value.trim();validate()};
        if(key==='nameEn')input.onchange=()=>{const old=grid.querySelector('[data-model-row]');if(old)old.replaceWith(window.game1MonsterModelEditor.renderModel({...snapshot,balance:localBalance},row,validate));};
        field(grid,label,input);
      }
      field(grid,'Combat type',select([['melee','melee'],['ranged','ranged']],row.combatType||row.type,v=>{row.type=v;delete row.combatType;validate()},'Profile combat type'));
      const rarity=select(tiers.map(v=>[v,v[0].toUpperCase()+v.slice(1)]),row.rarity,v=>{row.rarity=v;rarity.dataset.rarityTier=v;validate()},'Profile rarity');
      rarity.className='db-rarity';rarity.dataset.rarityTier=row.rarity;for(const opt of rarity.options)opt.dataset.rarityTier=opt.value;
      field(grid,'Rarity',rarity);
      for(const [key,label] of Object.entries(fields)){
        const bounds=limits[key],input=el('input');input.type='number';input.min=bounds.min;input.max=bounds.max;input.step=bounds.integer?'1':'any';input.value=row[key];
        input.dataset.profileField=key;input.setAttribute('aria-label',label);
        input.oninput=()=>{row[key]=input.value===''?null:Number(input.value);validate()};field(grid,label,input);
      }
      for(const [key,label] of [['aggressive','Aggressive'],['deathChase','Death chase']]){
        const input=el('input');input.type='checkbox';input.checked=row[key];input.setAttribute('aria-label',label);input.onchange=()=>{row[key]=input.checked;validate()};
        const wrap=field(grid,label,input).parentElement;wrap.classList.add('monster-profile-check');
      }
      const model=window.game1MonsterModelEditor.renderModel({...snapshot,balance:localBalance},row,validate);
      field(grid,'Model',model);
      refreshLinks();validate();
    }
    function refreshLinks(){
      linkRow.replaceChildren();
      const loot=button('Loot · '+(localBalance.monsterLoot[id]||[]).length,()=>window.game1LootOpen(row,localBalance,()=>{refreshLinks();validate()}));
      const debuff=window.game1MonsterDebuffButton(row,localBalance,()=>{refreshLinks();validate()});
      const caption=el('span','Debuffs · '+(localBalance.monsterDebuffs[id]||[]).length);
      linkRow.append(loot,debuff,caption);
    }
    function validate(){
      let error='';
      for(const [key,bounds] of Object.entries(limits)){
        const v=row[key];
        if(typeof v!=='number'||!Number.isFinite(v)||v<bounds.min||v>bounds.max||(bounds.integer&&!Number.isInteger(v))){error=(fields[key]||key)+': '+bounds.min+'–'+bounds.max;break}
      }
      if(!error&&(row.combatType||row.type)==='ranged'&&row.attackRange<8)error='Ranged attack range must be at least 8 studs.';
      if(!error&&row.nameEn){
        const same=d.monsters.find(r=>r.nameEn.toLowerCase()===row.nameEn.toLowerCase());
        if(same&&['nameEn','nameRu','aggroRadiusStuds','aggressive','deathChase'].some(k=>row[k]!==same[k]))error='Existing species shares name, aggro and pursuit settings. Keep those settings or choose a new species name.';
      }
      status.textContent=error||'Add to draft, then Save Changes. No spawn is created.';apply.disabled=!!error;
    }
    function commit(){
      if(apply.disabled)return;
      if(nextId(d.monsters)!==id){status.textContent='Database draft changed. Reopen this dialog.';return}
      d.monsters.push(copy(row));
      for(const key of ['monsterModels','monsterLoot','monsterDebuffs'])if(Object.hasOwn(localBalance[key],id))d[key][id]=copy(localBalance[key][id]);
      close();changed(id);
    }
    document.body.append(dialog);load(mode==='duplicate'?d.monsters[0]:strongest(d.monsters,levels[0]));dialog.showModal();
  }
  function controls(snapshot,changed){
    const wrapper=el('div');wrapper.className='monster-profile-controls';
    wrapper.append(button('Create',()=>open(snapshot,'create',changed)),button('Duplicate',()=>open(snapshot,'duplicate',changed)));
    return wrapper;
  }
  window.game1MonsterProfileEditor={controls};
})();
