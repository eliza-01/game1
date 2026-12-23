/* Author server-owned buffer offers. The role references a saved profile. */
(() => {
  const ui=window.Game1NpcUi,{el,button,label,text,post}=ui;
  const copy=v=>structuredClone(v);
  function workspace({catalog,accept,render,tell,setBusy,dirtyChanged}){
    let selected=null,draft=null;
    const dirty=()=>!!draft?.dirty;
    function clear(){draft=null;dirtyChanged()}
    function update(c){
      if(draft&&!draft.dirty)draft=null;
      else if(draft&&JSON.stringify(c.buffers?.[draft.id]||null)===JSON.stringify(draft.baseline))draft.revision=c.revision;
      dirtyChanged();
    }
    function draw(flow){
      const c=catalog(),profiles=c.buffers||{},ids=Object.keys(profiles).sort();
      if(selected===null)selected=ids[0]||null;
      const picker=el('select');picker.setAttribute('aria-label','Профиль баффера');
      for(const id of ids)picker.append(new Option(profiles[id].title+' · '+id,id));
      if(draft&&!profiles[draft.id])picker.append(new Option((draft.value.title||draft.id)+' *',draft.id));
      picker.value=selected||'';picker.disabled=!picker.options.length;
      const bar=el('div',undefined,'npc-buffer-toolbar');
      picker.onchange=()=>{if(dirty()&&!confirm('Отменить несохранённые изменения?')){picker.value=selected;return}selected=picker.value;clear();render()};
      bar.append(label('Баффер',picker),button('+ Создать баффера',()=>{
        if(dirty()&&!confirm('Отменить несохранённые изменения?'))return;
        let i=1;while(profiles['buffer_'+String(i).padStart(3,'0')])i++;
        selected='buffer_'+String(i).padStart(3,'0');
        draft={id:selected,value:{id:selected,title:'Баффер',offers:(c.bufferEffects||[]).map(effect=>({effect,price:5}))},baseline:null,revision:c.revision,dirty:true};
        dirtyChanged();render()
      },'primary'));flow.append(bar);
      if(!selected)return;
      if(!draft||draft.id!==selected){const v=profiles[selected];if(!v)return;draft={id:selected,value:copy(v),baseline:copy(v),revision:c.revision,dirty:false}}
      const d=draft,form=el('section',undefined,'npc-buffer-form'),name=el('input');name.type='text';name.maxLength=80;name.value=d.value.title;name.setAttribute('aria-label','Название баффера');form.append(label('Название',name));
      const rows=el('div',undefined,'npc-buffer-offers'),notice=el('p',undefined,'muted');
      const save=button('Сохранить баффера',async()=>{
        if(save.disabled)return;setBusy(true);
        try{const result=await post('buffer/save',{revision:d.revision,buffer:d.value});clear();accept(result);render();tell('Баффер сохранён.')}
        catch(e){tell(e.message,'error')}finally{setBusy(false)}
      },'primary');
      function validate(){
        d.dirty=JSON.stringify(d.value)!==JSON.stringify(d.baseline);dirtyChanged();
        const valid=d.value.title.trim().length>0&&d.value.offers.length>0&&d.value.offers.every(o=>Number.isInteger(o.price)&&o.price>=0&&o.price<=1000000);
        save.disabled=!d.dirty||!valid||d.revision!==c.revision;
        notice.textContent=d.revision!==c.revision?'Каталог изменился. Обнови или отмени черновик.':valid?'Эффекты, длительность и сила из Skills. Цена в золоте.':'Выбери хотя бы один бафф и корректную цену.';
      }
      name.oninput=()=>{d.value.title=name.value.trim();validate()};
      for(const effect of c.bufferEffects||[]){
        const line=el('div',undefined,'npc-buffer-offer'),check=el('input'),price=el('input');
        check.type='checkbox';check.checked=d.value.offers.some(o=>o.effect===effect);check.setAttribute('aria-label','Бафф '+effect);
        price.type='number';price.min=0;price.max=1000000;price.step=1;price.value=d.value.offers.find(o=>o.effect===effect)?.price??5;
        price.setAttribute('aria-label','Цена '+effect);price.disabled=!check.checked;
        check.onchange=()=>{if(check.checked)d.value.offers.push({effect,price:Number(price.value)});else d.value.offers=d.value.offers.filter(o=>o.effect!==effect);price.disabled=!check.checked;validate()};
        price.oninput=()=>{const offer=d.value.offers.find(o=>o.effect===effect);if(offer)offer.price=price.value===''?null:Number(price.value);validate()};
        line.append(label(effect,check),label('Gold',price));rows.append(line)
      }
      form.append(rows,notice,button('Отменить изменения',()=>{selected=profiles[d.id]?d.id:ids[0]||null;clear();render()}),save);flow.append(form);validate();
      const bindings=el('section',undefined,'shop-bindings');
      bindings.append(el('h3','Роли NPC'),el('p','Привяжи сохранённый профиль к роли. Если других услуг и квестов нет, окно откроется сразу.','muted'));
      for(const [roleId,role] of Object.entries(c.roles||{})){
        const row=el('div',undefined,'shop-binding-row'),choice=el('select');choice.append(new Option('Без баффера',''));
        for(const [id,p] of Object.entries(profiles))choice.append(new Option(p.title+' · '+id,id));
        choice.value=role.bufferId||'';choice.setAttribute('aria-label','Баффер для '+text(c,role.nameKey));
        const assign=button('Применить',async()=>{
          setBusy(true);try{const next=await post('buffer-bindings/save',{revision:c.revision,bindings:[{roleId,bufferId:choice.value||null}]});accept(next);render();tell('Роль сохранена.')}catch(e){tell(e.message,'error')}finally{setBusy(false)}
        });
        assign.disabled=true;choice.onchange=()=>{assign.disabled=choice.value===(role.bufferId||'')};
        row.append(label(text(c,role.nameKey),choice),assign);bindings.append(row);
      }
      flow.append(bindings)
    }
    return {draw,update,dirty,open(id){selected=id;clear()}};
  }
  window.Game1NpcUi.bufferWorkspace=workspace;
})();
