/* Per-profile debuff assignment; shared balance draft owns save and revision. */
(() => {
 const el=(tag,text)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=text;return n};
 const effects=new Set(['poison','bleed','slow','root','stun','silence']);
 const skillsOf=balance=>balance.skills.filter(s=>effects.has(s.effect));
 function pill(title,action){const b=el('button');b.type='button';b.className='monster-debuff-button';b.title=title;b.setAttribute('aria-label',title);
 const i=el('img');i.src='section-icons/ios/png/1f48a.png';i.alt='';i.onerror=()=>{i.remove();b.textContent='💊'};b.append(i);b.onclick=action;return b}
 const columns=[
  ['castMs','Каст, мс',100,30000,1,'Время от начала анимации до попадания'],
  ['useChancePct','Выбор, %',0,100,'any','Шанс применить дебафф вместо обычного удара'],
  ['applyChancePct','Наложение, %',0,100,'any','Шанс успеха выбранного дебаффа при попадании'],
 ];
 const pct=n=>Number.isFinite(n)?String(Number(n.toFixed(2)))+'%':'—';
 function edit(row,balance,changed){
  if(document.querySelector('dialog.monster-loot-dialog'))return;
  const skills=skillsOf(balance),draft=(balance.monsterDebuffs[row.id]||[]).map(x=>({...x})),before=JSON.stringify(draft);
  const dialog=el('dialog');dialog.className='monster-loot-dialog monster-debuff-dialog';
  dialog.setAttribute('aria-labelledby','monster-debuff-title');
  const head=el('header');head.className='debuff-modal-head';
  const heading=el('h3','Дебаффы');heading.id='monster-debuff-title';
  const monster=el('span',(row.nameEn||row.id)+' · Lv. '+row.level);monster.className='debuff-monster';
  head.append(heading,monster);
  const intro=el('p','Выбор — шанс заменить удар дебаффом. Наложение — шанс успеха выбранного каста.');intro.className='debuff-intro';
  const help=el('details');help.className='debuff-help';
  help.append(el('summary','Как работают шансы'),el('p','30% выбора × 50% наложения = до 15% успешных наложений. Если эффект уже есть, монстр атакует обычно; неудачный каст не наносит обычный урон.'));
  const summary=el('div');summary.className='debuff-summary';summary.setAttribute('aria-live','polite');
  const metrics=el('div');metrics.className='debuff-metrics';
  const normal=el('span'),special=el('span');metrics.append(normal,special);
  const meter=el('div');meter.className='debuff-meter';meter.setAttribute('aria-hidden','true');
  const fill=el('div');fill.className='debuff-meter-fill';meter.append(fill);summary.append(metrics,meter);
  const grid=el('div');grid.className='debuff-grid';
  const labels=el('div');labels.className='debuff-grid-head';
  labels.append(el('span','Дебафф'),...columns.map(c=>{const label=el('span',c[1]);label.title=c[5];return label}),el('span',''));
  const list=el('div');list.className='debuff-list';grid.append(labels,list);
  const pick=el('select');pick.setAttribute('aria-label','Выбрать дебафф');
  const add=el('button','+ Добавить');add.type='button';add.dataset.action='add-debuff';
  const picker=el('div');picker.className='debuff-picker';picker.append(pick,add);
  const error=el('p');error.className='debuff-error';error.setAttribute('role','alert');error.hidden=true;
  const footer=el('footer');footer.className='debuff-footer';
  const saveHint=el('small','После применения нажми Save Changes в Database.');saveHint.className='debuff-save-hint';
  const actions=el('div');actions.className='debuff-footer-actions';
  const cancel=el('button','Отмена'),apply=el('button','В черновик');
  cancel.type=apply.type='button';cancel.dataset.action='cancel';apply.dataset.action='apply';apply.className='primary';
  actions.append(cancel,apply);footer.append(saveHint,actions);
  dialog.append(head,intro,help,summary,grid,picker,error,footer);
  document.body.append(dialog);dialog.showModal();
  const close=()=>{dialog.close();dialog.remove()};cancel.onclick=close;dialog.oncancel=e=>{e.preventDefault();close()};
  const skill=id=>skills.find(s=>s.id===id);
  let views=[];
  function validate(){
   let msg='',total=0,validUse=true;const seen=new Set();
   for(const {data,inputs,result} of views){
    const definition=skill(data.skillId);
    if(!definition||seen.has(definition.effect))msg||='Удали недоступные или повторяющиеся эффекты.';
    else seen.add(definition.effect);
    for(const [key,,min,max] of columns){
     const n=data[key],valid=Number.isFinite(n)&&n>=min&&n<=max&&(key!=='castMs'||Number.isInteger(n));
     inputs[key].setAttribute('aria-invalid',String(!valid));
     if(!valid)msg||=key==='castMs'?'Время каста: 100–30000 мс, целое число.':'Шанс должен быть от 0 до 100%.';
     if(key==='useChancePct'&&!valid)validUse=false;
    }
    total+=data.useChancePct;
    const validChance=Number.isFinite(data.useChancePct)&&data.useChancePct>=0&&data.useChancePct<=100&&Number.isFinite(data.applyChancePct)&&data.applyChancePct>=0&&data.applyChancePct<=100;
    result.textContent=validChance?'До '+pct(data.useChancePct*data.applyChancePct/100)+' успеха':'—';
   }
   const budgetValid=validUse&&Number.isFinite(total)&&total<=100+1e-9;
   if(validUse&&!budgetValid){
    msg||='Сумма шансов выбора не может превышать 100%.';
    for(const {inputs} of views)inputs.useChancePct.setAttribute('aria-invalid','true');
   }
   normal.textContent=budgetValid?'Обычная атака: не менее '+pct(Math.max(0,100-total)):'Обычная атака: —';
   special.textContent=budgetValid?'Выбор дебаффа: до '+pct(total):'Выбор дебаффа: '+(validUse?pct(total):'—');
   fill.style.width=budgetValid?Math.max(0,100-total)+'%':'0%';meter.classList.toggle('invalid',!budgetValid);
   error.textContent=msg;error.hidden=!msg;
   apply.disabled=!!msg||before===JSON.stringify(draft);
  }
  function draw(){
   const selected=pick.value,used=new Set(draft.map(d=>skill(d.skillId)?.effect));
   pick.replaceChildren(...skills.filter(s=>!used.has(s.effect)).map(s=>{const o=el('option',s.name);o.value=s.id;return o}));
   if(Array.from(pick.options).some(o=>o.value===selected))pick.value=selected;
   add.disabled=!pick.options.length;pick.disabled=add.disabled;
   labels.hidden=!draft.length;list.replaceChildren();views=[];
   if(!draft.length){const empty=el('div','Дебаффы не назначены. Монстр использует обычные атаки.');empty.className='debuff-empty';list.append(empty)}
   draft.forEach((data,index)=>{
    const line=el('div');line.className='debuff-row';
    const name=skill(data.skillId)?.name||data.skillId;
    const identity=el('div');identity.className='debuff-identity';
    const result=el('small');result.className='debuff-result';result.title='Максимальный шанс успешного наложения за один удар, пока эффект не активен.';
    identity.append(el('strong',name),result);line.append(identity);
    const inputs={};
    for(const [key,label,min,max,step,tooltip] of columns){
     const wrap=el('label');wrap.className='debuff-field';wrap.title=tooltip;
     const caption=el('span',label);caption.className='debuff-field-label';
     const input=el('input');input.type='number';input.min=min;input.max=max;input.step=step;input.value=data[key]??'';
     input.dataset.field=key;input.title=tooltip;input.setAttribute('aria-label',label+' '+name);
     input.oninput=()=>{data[key]=input.value===''?null:Number(input.value);validate()};
     wrap.append(caption,input);line.append(wrap);inputs[key]=input;
    }
    const del=el('button','×');del.type='button';del.className='debuff-remove';del.title='Удалить '+name;del.setAttribute('aria-label','Удалить '+name);
    del.onclick=()=>{draft.splice(index,1);draw();pick.focus()};line.append(del);list.append(line);
    views.push({data,inputs,result});
   });
   validate();
  }
  add.onclick=()=>{
   const definition=skill(pick.value);
   if(!definition||draft.some(d=>skill(d.skillId)?.effect===definition.effect))return;
   draft.push({skillId:definition.id,castMs:2000,useChancePct:0,applyChancePct:100});draw();
   views.at(-1)?.inputs.useChancePct.focus();
  };
  apply.onclick=()=>{
   if(apply.disabled)return;
   if(draft.length)balance.monsterDebuffs[row.id]=draft.map(x=>({...x}));
   else delete balance.monsterDebuffs[row.id];
   close();changed();
  };
  draw();if(views.length)views[0].inputs.castMs.focus();else pick.focus();
 }
 window.game1MonsterDebuffButton=(row,balance,changed)=>pill("Edit debuffs "+row.id,()=>edit(row,balance,changed));
 window.game1MonsterDebuffs=(container,balance,changed,search)=>{
  const note=el('p','Выбери существующий дебафф из Skills → Debuffs. Настройки отдельные для каждого уровня монстра. После Apply to draft нажми Save Changes.');note.className='spawn-note';container.append(note);
  const table=el('table'),head=el('thead'),hr=el('tr'),body=el('tbody');['','Level','Monster','Дебафф · каст, мс · выбор, % · наложение, %'].forEach(x=>hr.append(el('th',x)));head.append(hr);table.append(head,body);container.append(table);
  const skills=skillsOf(balance);
  for(const row of [...balance.monsters].sort((a,b)=>a.level-b.level||a.id.localeCompare(b.id))){const tr=el('tr');tr.dataset.identity=row.id;const btn=el('td');btn.append(window.game1MonsterDebuffButton(row,balance,changed));tr.append(btn,el('td',String(row.level)),el('td',(row.nameEn||row.id)+' · '+(row.combatType||row.type)));const td=el('td'),wrap=el('div');wrap.className='monster-loot-blocks';for(const d of balance.monsterDebuffs[row.id]||[]){const block=el('span',(skills.find(s=>s.id===d.skillId)?.name||d.skillId)+' · '+d.castMs+' ms · '+d.useChancePct+'% · '+d.applyChancePct+'%');block.className='monster-loot-block';wrap.append(block)}if(!wrap.childNodes.length)wrap.textContent='—';td.append(wrap);tr.append(td);body.append(tr)}
  window.game1DatabaseTable.attach(body,'monsterDebuffs',['edit','level','name','debuffs']);search();
 };
})();
