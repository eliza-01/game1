(() => {
  const ui = window.Game1NpcUi;
  const {el, label, button, card, text, actions, chosen, nextId, post} = ui;
  const copy = v=>JSON.parse(JSON.stringify(v));
  const equal = (a,b)=>JSON.stringify(a)===JSON.stringify(b);
  const caption=(id, title, dirty, duplicate)=> (title || id)+(duplicate?' · '+id:'')+(dirty?' *':'');
  const bindings = c=>Object.entries(c.roles || {}).filter(([,r])=>r.dialog && c.dialogs?.[r.dialog]).map(([id,r])=>({
    roleId:id,dialog:r.dialog,shops:actions(c.dialogs?.[r.dialog],r).filter(a=>a.type==='open_shop').map(a=>a.shopId)
  }));
  function publication(c, id, isNew) {
    const box=el('section',undefined,'shop-publication');
    box.setAttribute('aria-label','Готовность к сборке');
    const view=c.shopPublication?.shops?.[id], issues=view?.issues || [];
    const title = isNew?'Новый магазин ещё не сохранён':!c.shopPublication?.available?'Готовность не проверена':
      !view?.active?'Магазин не привязан через назначенную роль NPC':
      issues.length?'Магазин блокирует Runtime Build':'Все ссылки на товары готовы';
    box.dataset.state = isNew || !c.shopPublication?.available || !view?.active ? 'draft' : issues.length ? 'blocked' : 'ready';
    box.append(el('strong',title));
    if(isNew || !c.shopPublication?.available)
      box.append(el('p',isNew?'Сначала сохрани магазин, затем назначь его роли NPC.':
        'Каталог Items недоступен. Черновики можно сохранять.'));
    if(issues.length) {
      const list=el('ul');
      for(const row of issues){
        const reason={not_registered:'нет инвентарной записи',retired:'снят с публикации',not_published:'нет опубликованной карточки',missing_reference:'не указан предмет', not_stack:'не ресурсный стак',currency_pending:'предмет не опубликован как стек',shop_item_protected:'не обычный предмет инвентаря',invalid_quantity:'некорректное количество',stock_unsupported:'лимит товара не поддерживается'};
        list.append(el('li',row.pageId+' / '+row.recipeId+' · '+(row.field==='product'?'выдача':row.field.replace('ingredients','ингредиенты'))+': '+(row.slug || '—')+' ('+(reason[row.code] || row.code)+')'));
      }
      box.append(list);
    }
    return box;
  }
  ui.shopWorkspace=({catalog, accept, render, tell, setBusy, refresh, dirtyChanged})=>{
    const drafts=new Map();
    let selected=null,mode='multisell',bind=null;
    const needsUpgrade=(kind,entry)=>{
      const c=catalog();
      if(c.shopPublication) return false;
      if(kind==='shop') return true;
      return entry.value.some((row,i)=>!equal(row.shops,entry.baseline[i].shops) &&
        (entry.value.filter(v=>v.dialog===row.dialog).length>1 ||
         (!c.dialogs?.[row.dialog]?.actions && c.roles?.[row.roleId]?.actions?.length)));
    };
    const dirty=()=>[...drafts.values(),bind].some(e=>e?.dirty);
    function make(value,previous,revision) {return {value:copy(value),baseline:previous==null?null:copy(previous),revision,page:0,dirty:previous==null};}
    function update(c){
      for(const [id,e] of drafts){
        const latest=c.shops?.[id] ?? null;
        if(!e.dirty) drafts.delete(id);
        else if(equal(e.baseline,latest)) e.revision=c.revision;
      }
      if(bind && !bind.dirty) bind=null;
      else if(bind && equal(bind.baseline,bindings(c))) bind.revision=c.revision;
      dirtyChanged(dirty());
    }
    function edit(entry){
      entry.dirty=true; dirtyChanged(true);
      if(mode==='multisell') {
        const select=document.querySelector('#quest-dialog-flow .shop-picker select');
        if(select) shopOptions(select);
      }
      const note=document.querySelector('#quest-dialog-flow .npc-save-note');
      if(note) note.textContent='Не сохранено';
      document.querySelectorAll('#quest-dialog-flow [data-draft-action]').forEach(n=>{n.disabled=n.dataset.draftAction==='save' && needsUpgrade(mode==='bindings'?'bindings':'shop',entry);});
    }
    function footer(entry,kind,validate){
      const box=el('div',undefined,'shop-editor-footer');
      const note=el('span',entry.dirty?'Не сохранено':'Изменений нет','npc-save-note');
      const discard=button('Отменить изменения',async()=>{
        if(!confirm('Отменить изменения только в этом черновике и загрузить сохранённую версию?')) return;
        // A failed refresh must not discard the only copy of a draft.
        await refresh(()=>{if(kind==='shop') drafts.delete(entry.value.id); else bind=null;});
      });
      const save=button(kind==='shop'?'Сохранить магазин':'Сохранить привязки',async()=>{
        if(!entry.dirty || needsUpgrade(kind,entry) || !validate()) return;
        setBusy(true); tell('Сохранение…');
        try {
          const payload=kind==='shop'? {shop:entry.value} : {bindings:entry.value.flatMap((v,i)=>
            equal(v.shops,entry.baseline[i].shops)?[]:[{roleId:v.roleId,shopId:v.shops[0] || null}])};
          const result=await post(kind+'/save',{revision:entry.revision,...payload});
          const review=result.shopPublication?.shops?.[entry.value.id];
          if(kind==='shop') drafts.delete(entry.value.id); else bind=null;
          accept(result); render();
          if(kind==='shop' && entry.page && drafts.has(entry.value.id)) {
            drafts.get(entry.value.id).page=entry.page; render();
          }
          tell(kind==='bindings'?'Привязки сохранены.':review?.issues?.length?
            'Черновик сохранён. Проверьте отмеченные ссылки на предметы.':'Магазин сохранён.');
        } catch(e) {
          tell(/Catalog changed/i.test(e.message)?
            'Каталог изменился. Черновик сохранён в этой вкладке. Нажмите «Обновить»: несвязанные изменения можно будет сохранить; при конфликте сравните версии перед отменой.':
            'Не удалось сохранить: '+e.message,'error');
        } finally {setBusy(false);}
      },'primary');
      save.dataset.draftAction='save'; discard.dataset.draftAction='discard';
      save.disabled=!entry.dirty || needsUpgrade(kind,entry); discard.disabled=!entry.dirty;
      box.append(note,discard,save); return box;
    }
    function bindingsEditor(c){
      const shell=el('section',undefined,'shop-bindings');
      shell.append(el('h3','Какой магазин открывает NPC'),el('p','Выбирайте только сохранённые магазины. Роли с общим диалогом меняются вместе.','muted'));
      if(!bind){const rows=bindings(c);bind=make(rows,rows,c.revision);}
      const groups=new Map();
      bind.value.forEach(v=>{if(!groups.has(v.dialog))groups.set(v.dialog,[]);groups.get(v.dialog).push(v);});
      if(!groups.size) shell.append(card('Нет ролей','Для привязки магазина нужна роль с диалогом.'));
      for(const [id,rows] of groups){
        const names=rows.map(v=>text(c,c.roles[v.roleId]?.nameKey)+' ('+v.roleId+')').join(', ');
        const row=el('div',undefined,'shop-binding-row'), field=el('select');
        const shops=rows[0].shops, current=shops[0] || '';
        field.append(new Option('Без магазина',''));
        for (const [k,v] of Object.entries(c.shops || {})) field.append(new Option(v.title+' · '+k,k));
        if(current && !c.shops?.[current])field.append(new Option('Отсутствует: '+current,current));
        field.value=current;
        const ambiguous=rows.some(v=>!equal(v.shops,shops)) || shops.length>1;
        field.disabled=ambiguous || !c.dialogs?.[id];
        field.onchange=()=>{rows.forEach(v=>{v.shops=field.value?[field.value]:[];}); edit(bind);};
        row.append(label('Магазин для '+names,field),el('small',ambiguous?'Несовместимые действия в общем диалоге; автоматическая замена отключена.':!c.dialogs?.[id]?'Диалог отсутствует: '+id:'Диалог: '+id,'muted'));
        shell.append(row);
      }
      for(const issue of c.shopPublication?.bindingIssues || []) shell.append(el('p','Привязка роли '+issue.roleId+': отсутствует магазин '+(issue.shopId || 'без ID')+'.','shop-item-problem'));
      if(bind.dirty && bind.revision!==c.revision) {
        const conflict=card('Конфликт привязок','Скопируйте нужные назначения, затем отмените черновик и внесите изменения в актуальную версию.');
        const detail=el('details');detail.append(el('summary','Сохранённые назначения'));
        for(const row of bindings(c))detail.append(el('p',row.roleId+': '+(row.shops.join(', ') || 'без магазина')));
        conflict.append(detail);shell.prepend(conflict);
      }
      shell.append(footer(bind,'bindings',()=>true));
      return shell;
    }
    function shopOptions(select) {
      const persisted=catalog().shops || {};
      const names=[...select.options].map(opt=>drafts.get(opt.value)?.value.title ?? persisted[opt.value]?.title ?? '');
      const duplicates=new Map();
      for(const name of names) if(name) duplicates.set(name,(duplicates.get(name)||0)+1);
      [...select.options].forEach((opt,i)=>{
        opt.textContent=caption(opt.value,names[i],drafts.get(opt.value)?.dirty,duplicates.get(names[i])>1);
      });
    }
    function draw(flow){
      const c=catalog(), persisted=c.shops || {};
      const nav=el('nav',undefined,'npc-interaction-tabs npc-shop-modes'); nav.setAttribute('aria-label','Разделы магазинов');
      for(const [key,name] of [['multisell','Рецепты'],['bindings','Привязки NPC']]){
        const b=button(name,()=>{mode=key;render();flow.querySelector('[data-shop-mode="'+key+'"]').focus();});
        b.dataset.shopMode=key; chosen(b,mode===key); nav.append(b);
      }
      flow.replaceChildren(nav);
      if(!c.shopPublication) {
        const warning=card('Работает предыдущая версия Host Agent',mode==='multisell'?
          'Просмотр и ввод доступны. Для проверки предметов и сохранения рецептов нужен перезапуск Host Agent. Затем нажмите «Обновить», не перезагружая вкладку.':
          'Обычные назначения доступны. Для сохранения общих диалогов и унаследованных действий нужен перезапуск Host Agent.');
        flow.append(warning);
      }
      if(mode==='bindings'){flow.append(bindingsEditor(c));return;}
      const ids=[...new Set([...Object.keys(persisted),...drafts.keys()])];
      if(!ids.includes(selected)) selected=ids[0] ?? null;
      const picker=el('section',undefined,'shop-picker'),select=el('select');
      for(const id of ids){
        select.append(new Option(id,id,false,id===selected));
      }
      shopOptions(select);
      select.disabled=!ids.length;
      select.onchange=()=>{selected=select.value;render();flow.querySelector('.shop-picker select').focus();};
      const create=button('+ Создать магазин',()=>{
        const id=nextId(ids.map(id=>({id})),'shop_');
        drafts.set(id,make({id,title:'Новый магазин',pages:[{id:'page_1',title:'Новая страница',iconKey:'',recipes:[]}]},null,c.revision));
        selected=id;dirtyChanged(true);render();flow.querySelector('[data-field="title"]').select();
      },'shop-add-page');
      const choose=label('Магазин',select); choose.className='shop-select-field';
      if(selected) select.title=selected;
      picker.append(choose,create); flow.append(picker);
      if(!selected){flow.append(card('Пока нет магазинов','Создайте первый магазин, затем привяжите его к NPC.'));return;}
      if(!drafts.has(selected)) drafts.set(selected,make(persisted[selected],persisted[selected],c.revision));
      const entry=drafts.get(selected);
      flow.append(publication(c,selected,entry.baseline==null),ui.shopEditor({catalog:c,entry,
        nameSlot:field=>picker.insertBefore(field,create),edit:()=>edit(entry),tell,footer:validate=>footer(entry,'shop',validate)}));
      if(entry.dirty && entry.revision!==c.revision) {
        const warning=card('Конфликт версий','Изменения не будут перезаписаны. Скопируйте нужные значения, затем отмените этот черновик.');
        const detail=el('details');detail.append(el('summary','Сохранённая версия магазина'),el('pre',JSON.stringify(persisted[selected] ?? null,null,2)));
        warning.append(detail); flow.prepend(warning);
      }
    }
    return {draw,update,dirty,open(id){selected=id;mode='multisell';}};
  };
})();
