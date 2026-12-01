/* Database → Main → Character. Balance draft is owned by game-balance.js;
   assembly selection uses the existing validated profile endpoint. */
(() => {
  const node=(tag,text)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=text;return n};
  const statGroups=[
    ['Starting stats', [
      ['Level',null,'New character · XP 0'], ['Max HP','hp','Levels · LVL 1'],
      ['Base damage','baseDamage','ATK before equipment'], ['Defense','baseDefense','Flat damage reduction'],
      ['Attack speed','baseAttackSpeed','ASPD'], ['Run speed','baseRunSpeed','/10 studs/s'],
      ['Crit chance','critChance','%'], ['Crit damage','critMultiplier','×']]],
    ['Combat & upgrades',[
      ['Max crit chance','maxCritChance','%'], ['Headshot multiplier','headshotMultiplier','×'],
      ['Upgrade bonus','upgradePercent','% per rank'], ['Max upgrade','maxUpgrade','Rank'],
      ['Monster cast','monsterCastSeconds','seconds']]]
  ];
  const bounds={hp:[1,1000000,1],baseDamage:[0,100000,1],baseDefense:[0,100000,1],baseAttackSpeed:[25,400,1],baseRunSpeed:[1,400,1],critChance:[0,50,'any'],critMultiplier:[1,5,'any'],maxCritChance:[1,50,'any'],headshotMultiplier:[1,5,'any'],upgradePercent:[0,100,'any'],maxUpgrade:[0,20,1],monsterCastSeconds:[.2,2,'any']};
  function stats(parent,d,change){
    const grid=node('div');grid.className='db-character-grid';
    for(const [title,entries] of statGroups){
      const section=node('section');section.className='db-character-section';section.append(node('h4',title));
      const table=node('table'),body=node('tbody');table.append(body);section.append(table);
      for(const [label,key,unit] of entries){
        const tr=node('tr'),name=node('th',label),val=node('td'),hint=node('td',unit);
        name.scope='row';hint.className='db-stat-unit';tr.dataset.identity=key||'level';
        if(!key){val.textContent=String(d.levels[0].level)}else{
          const input=node('input');input.type='number';[input.min,input.max,input.step]=bounds[key];
          const target=key==='hp'?d.levels[0]:d.rules;input.value=target[key];input.setAttribute('aria-label',label);
          input.oninput=()=>{target[key]=input.value===''?null:Number(input.value);change()};val.append(input);
        }
        tr.append(name,val,hint);body.append(tr);
      }
      grid.append(section);
    }
    parent.append(grid);
  }
  // The chosen profiles remain independent of the balance revision and are saved
  // explicitly. Never replace the balance draft when a profile is selected.
  let profileBusy=false;
  async function profiles(host){
    const status=node('p','Loading assemblies…');status.className='muted db-profile-status';status.setAttribute('role','status');
    host.replaceChildren(node('h4','Startup assemblies'),status);
    try{
      const snapshot=await request('/api/characters');
      if(!host.isConnected)return;
      const ready=snapshot.items.filter(r=>r.visual_mode==='assembly'&&r.assembly_resolved?.ready&&r.assembly?.schema_version===2);
      const table=node('table'),body=node('tbody');table.append(body);
      for(const [purpose,title,key] of [['default','Default · character creation','defaultArchetypeId'],['admin','Studio admin · test Play','studioAdminArchetypeId']]){
        const current=snapshot[key]||'';const tr=node('tr'),name=node('th',title),cell=node('td'),actions=node('td');name.scope='row';
        const picker=node('select');picker.setAttribute('aria-label',title);
        const first=node('option',current&&!ready.some(r=>r.id===current)?`${current} · not ready`:'Select ready assembly');first.value=current&&!ready.some(r=>r.id===current)?current:'';first.disabled=true;picker.append(first);
        for(const row of ready){const opt=node('option',`${row.display_name||row.id} · ${row.id}`);opt.value=row.id;picker.append(opt)}
        picker.value=current;const save=node('button','Apply');save.type='button';
        const update=()=>{save.disabled=profileBusy||!ready.some(r=>r.id===picker.value)||picker.value===current;picker.disabled=profileBusy};
        picker.onchange=update;update();
        save.onclick=async()=>{
          if(profileBusy||save.disabled)return;
          profileBusy=true;for(const control of host.querySelectorAll('button,select'))control.disabled=true;
          try{
            await request('/api/characters/assemblies/profile',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({id:picker.value,purpose})});
            // Refresh only this independent editor; no full page redraw or draft loss.
            profileBusy=false;await profiles(host);const out=host.querySelector('.db-profile-status');if(out)out.textContent='Saved · Rojo Sync / new Play required';
          }catch(e){profileBusy=false;for(const control of host.querySelectorAll('select')){control.disabled=false;control.onchange?.()}status.textContent=e.message}
        };
        cell.append(picker);actions.append(save);tr.append(name,cell,actions);body.append(tr);
      }
      host.insertBefore(table,status);status.textContent=ready.length?'Assembly selection saves separately from balance.':'No published, ready v2 assemblies.';
    }catch(e){status.textContent=e.message}
  }
  window.game1RenderCharacterStartup=(parent,d,change)=>{
    stats(parent,d,change);const host=node('section');host.className='db-character-section db-startup-profiles';parent.append(host);profiles(host);
    const note=node('p','New characters start at level 1. HP uses the same LVL 1 row as Levels; existing characters retain their XP and Gold. Save changes applies balance to the next synced Play / Runtime build.');note.className='muted db-startup-note';parent.append(note);
  };
})();
