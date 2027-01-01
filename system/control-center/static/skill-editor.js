/* Database/Main/Skills view. Parent owns the sole balance draft and save. */
(() => {
  const buffs=new Set(['might','haste','earth','life','wind']);
  const passive=s=>s.effect==='home_run';
  const canonical=s=>buffs.has(s.effect)&&typeof s.grade==='string'&&s.id==='skill_'+s.effect+'_'+s.grade.toLowerCase().replace('+','plus');
  const gradeColors={D:'#65b66b',C:'#65b66b',B:'#5599e8',A:'#5599e8',S:'#b378ea','S+':'#b378ea',SS:'#ea6864','SS+':'#ea6864',SSS:'#edc35b','SSS+':'#edc35b'};
  const unit=e=>({might:'% ATK',haste:'% ASPD',earth:'% HP',life:'HP/s',wind:'Speed'}[e]||'Control');
  const debuffInfo={
    poison:'Яд (Poison)',bleed:'Кровотечение (Bleed)',slow:'Замедление (Slow)',
    root:'Обездвиживание (Root)',stun:'Оглушение (Stun)',silence:'Безмолвие (Silence)',
  };
  const skillLabel=s=>`${s.name}${s.grade?' · '+s.grade:''} · ${s.duration}s`;
  const el=(tag,text)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=text;return n};
  let snapshot=null,root=null,kind='buff',grade='D',change=()=>{},applySearch=()=>{};
  function action(text,fn){const b=el('button',text);b.type='button';b.onclick=fn;return b}
  function num(value,fn,min,max,step='any'){const n=el('input');n.type='number';n.min=min;n.max=max;n.step=step;n.value=value;n.style.width='82px';n.oninput=()=>{fn(n.value===''?null:Number(n.value));change()};return n}
  function cell(tr,value){const n=el('td');if(typeof value==='string')n.textContent=value;else n.append(value);tr.append(n)}
  function table(parent,cols){const t=el('table'),h=el('thead'),r=el('tr'),b=el('tbody');for(const c of cols)r.append(el('th',c));h.append(r);t.append(h,b);parent.append(t);return b}
  function renderSkills(){
    root.replaceChildren();if(!snapshot)return;
    const debuff=kind==='debuff';
    const matching=snapshot.balance.skills.filter(s=>!passive(s)&&buffs.has(s.effect)===!debuff);
    const grades=[...new Map(matching.filter(canonical).sort((a,b)=>a.minLevel-b.minLevel).map(s=>[s.grade,s])).values()];
    const samples=matching.filter(s=>debuff||grade==='all'||s.grade===grade).sort((a,b)=>(a.minLevel||0)-(b.minLevel||0)||Number(canonical(b))-Number(canonical(a)));
    const top=el('div');top.className='actions database-skill-actions';
    if(!debuff){
      const filter=el('select');filter.setAttribute('aria-label','Buff grade');filter.id='buff-grade-filter';
      const all=el('option','All grades');all.value='all';filter.append(all);
      for(const row of grades){const opt=el('option',`${row.grade} · Lv. ${row.minLevel}–${row.maxLevel}`);opt.value=row.grade;filter.append(opt)}
      filter.value=grade;filter.onchange=()=>{grade=filter.value;renderSkills();applySearch()};
      const label=el('label','Grade ');label.append(filter);top.append(label);
    }
    const source=el('select');for(const sample of samples){const option=el('option',skillLabel(sample));option.value=sample.id;source.append(option)}
    const add=action('+ Variant',()=>{if(snapshot.balance.skills.length>=128)return;const sample=samples.find(s=>s.id===source.value);if(!sample)return;snapshot.balance.skills.push({...sample,id:'skill_'+crypto.randomUUID().replaceAll('-',''),name:(sample.name+' variant').slice(0,60)});change();renderSkills();applySearch()});top.append(source,add);root.append(top);
    if(!debuff){
      const zone=snapshot.balance.skills.find(passive);
      if(zone){
        const panel=el('div');panel.className='actions database-skill-actions';panel.id='home-run-buff';
        const multiplier=num(zone.power,v=>zone.power=v,1,4);
        multiplier.setAttribute('aria-label','Home Run speed multiplier');
        const title=el('strong',zone.name+' · Passive zone buff');
        panel.append(title,el('span','Speed ×'),multiplier,el('small','All five peaceful zones · automatic · no grade, timer or cooldown'));
        root.append(panel);
      }
    }
    if(debuff){
      const note=el('p','Damage per tick — % от максимального HP цели на момент наложения. Ticks/sec — сколько тиков в секунду (0,5 = один тик за 2 секунды). Например, 100 Max HP, Damage 1% и Ticks/sec 2: два тика по 1 HP в секунду, даже при текущих 50 HP.');
      note.className='spawn-note';root.append(note);
    }
    const body=table(root,debuff?['Название','Эффект','Damage per tick, % Max HP','Ticks/sec','Замедление, %','Длительность, с','ID']:['Name','Grade','Levels','Effect','Power','Unit','Duration · s','Cooldown · s','ID']);
    for(const s of samples){
      const tr=el('tr');
      const name=el('input');name.value=s.name;name.maxLength=60;name.oninput=()=>{s.name=name.value;change()};cell(tr,name);
      if(debuff){
        cell(tr,debuffInfo[s.effect]||s.effect);
        const periodic=['poison','bleed'].includes(s.effect);
        let rate=null;
        if(periodic){
          const damage=num(s.damagePct,v=>s.damagePct=v,.01,100);
          damage.setAttribute('aria-label','Damage per tick '+s.name);damage.title='Процент от максимального HP цели за тик';cell(tr,damage);
          rate=num(s.ticksPerSecond,v=>s.ticksPerSecond=v,.05,10);
          rate.setAttribute('aria-label','Ticks/sec '+s.name);rate.title='Количество тиков в секунду, допускаются дробные значения';cell(tr,rate);
        }else{cell(tr,'—');cell(tr,'—')}
        if(s.effect==='slow'){const slow=num(s.power,v=>s.power=v,1,100);slow.setAttribute('aria-label','Замедление '+s.name);cell(tr,slow)}else cell(tr,'—');
        const duration=num(s.duration,v=>{s.duration=v;if(rate&&Number.isFinite(v)&&v>0)rate.min=Math.max(.05,1/v)},.5,20);duration.setAttribute('aria-label','Длительность '+s.name);
        if(rate)rate.min=Math.max(.05,1/s.duration);
        cell(tr,duration);cell(tr,s.id);
      }else{
        const badge=el('strong',s.grade);badge.style.color=gradeColors[s.grade]||'';cell(tr,badge);cell(tr,`${s.minLevel}–${s.maxLevel}`);cell(tr,s.effect);
        cell(tr,num(s.power,v=>s.power=v,.01,1000));cell(tr,unit(s.effect));
        cell(tr,num(s.duration,v=>s.duration=v,.5,3600));cell(tr,num(s.cooldown,v=>s.cooldown=v,1.5,7200));cell(tr,s.id);
      }
      body.append(tr);
    }
    window.game1DatabaseTable.attach(body,'skills-'+kind,debuff?['name','effect','damagePct','ticksPerSecond','power','duration','id']:['name','grade','levels','effect','power','unit','duration','cooldown','id']);
    const hint=el('small',debuff?'Для монстров частота применения дебаффа, время каста и шанс наложения настраиваются отдельно в Monster Debuffs.':'Only the current level band can be received. Existing buffs remain until expiry; the buffer selects the eligible grade. Cooldown applies to combat casts.');hint.className='muted';root.append(hint);
  }
  window.game1RenderSkills=(parent,draft,markDirty,search,selectedKind='buff')=>{root=parent;snapshot=draft;change=markDirty;applySearch=search;kind=selectedKind;renderSkills()};
})();
