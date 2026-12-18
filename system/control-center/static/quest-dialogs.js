(() => {
  const ui=window.Game1NpcUi;
  const {el,button,card,actions,post}=ui;
  const root=document.getElementById('quest-dialogs-view');
  const get=id=>document.getElementById('quest-dialog-'+id);
  const picker=get('role'), flow=get('flow'), status=get('status'), assignment=get('assignment');
  const tabs=[...root.querySelectorAll('[data-npc-tab]')];
  let catalog=null, active='roles', busy=false;
  const text=key=>ui.text(catalog,key);
  const tell=(message,tone='')=>{status.dataset.tone=tone;status.textContent=message;};
  const setBusy=value=>{
    busy=value; get('content').inert=value; root.querySelector('[role=tablist]').inert=value;
    get('reload').disabled=value; get('content').setAttribute('aria-busy',String(value));
  };
  const shop=ui.shopWorkspace({catalog:()=>catalog,accept,render,tell,setBusy,refresh,
    dirtyChanged:dirty=>{get('dirty').hidden=!dirty;}});
  function accept(data){
    catalog=data;shop.update(data);
    const previous=picker.value;
    picker.replaceChildren(...Object.entries(data.roles || {}).map(([id,r])=>new Option(text(r.nameKey)+' · '+id,id)));
    if(data.roles?.[previous])picker.value=previous;
    picker.disabled=!picker.options.length;
    get('revision').textContent='Ревизия '+data.revision;
  }
  async function refresh(onSuccess){
    if(busy)return;setBusy(true);tell('Загрузка каталога…');
    try{
      const data=await request('/api/quest-dialogs',{cache:'no-store'});
      if(typeof onSuccess==='function')onSuccess();
      accept(data);render();tell(shop.dirty()?'Каталог обновлён. Несохранённые изменения остались в этой вкладке.':'');
    }catch(error){tell('Не удалось загрузить каталог: '+error.message+'. Нажмите «Обновить», чтобы повторить.','error');}
    finally{setBusy(false);}
  }
  const descriptions={
    roles:'Выберите роль, чтобы увидеть диалог, квест и действия её NPC.',
    dialogs:'Содержание диалогов и их связи с ролями. Тексты показаны на русском, если есть перевод.',
    quests:'Задания и цели навигации. Здесь не настраивается выдача наград.',
    routes:'Посмотрите, куда ведёт каждый квест. Редактирование и сохранение маршрута выполняются в Roblox Studio.',
    capabilities:'Действия, указанные в каталоге, и связанные с ними магазины.',
    shop:'Редактируйте рецепты и отдельно назначайте сохранённые магазины ролям.'
  };
  const linkedRoles=id=>Object.entries(catalog.roles || {}).filter(([,r])=>r.dialog===id);
  function openShop(id, preview=false){
    const title=catalog.shops?.[id]?.title;
    if(typeof title!=='string' || !title.trim())return el('p','Магазин не найден или без названия: '+(id || 'без ID'),'shop-item-problem');
    return button(preview?title:'Открыть магазин: '+title,()=>{shop.open(id);activate('shop',true);});
  }
  function showActions(container,list){
    if(!list.length){container.append(el('p','Нет действий','muted'));return;}
    for(const a of list) {
      if(a.type==='open_shop'){container.append(openShop(a.shopId,true));continue;}
      const row=el('div');
      if(a.labelKey) row.append(el('p','В игре: '+text(a.labelKey)),el('small',a.labelKey,'muted'));
      row.append(el('p',a.type));container.append(row);
    }
  }
  function routeInfo(q){
    const points=q.route?.points?.length || 0, path=q.route?.path?.length || 0;
    if(path>=2)return 'Маршрут: '+points+' опорных точек, '+path+' точек пути';
    if(Array.isArray(q.destination) && q.destination.length===3)return 'Прямой путь к координатам: '+q.destination.join(', ');
    if(q.targetNpcId)return 'Прямой путь к NPC: '+q.targetNpcId;
    return 'Цель маршрута не задана';
  }
  function routeButton(id){
    return button('Открыть маршрут в Studio',async event=>{
      if(busy)return;
      const initiator=event.currentTarget;
      setBusy(true);tell('Открываем маршрут '+id+' в Studio…');
      try{await post('route/open',{quest:id});tell('Маршрут '+id+' открыт. После сохранения в Studio нажмите «Обновить».');}
      catch(e){tell('Маршрут '+id+' не открыт: '+e.message,'error');}
      finally{setBusy(false);if(initiator.isConnected && !root.hidden)initiator.focus({preventScroll:true});}
    });
  }
  function roles(){
    const id=picker.value,r=catalog.roles?.[id];
    if(!r)return;
    const ids=Object.entries(catalog.assignments || {}).filter(([,value])=>value===id).map(([k])=>k);
    const role=card('Роль: '+text(r.nameKey),ids.length?'Назначено NPC: '+ids.length:'Не назначена ни одному NPC',id);
    if(r.nameKey) role.append(el('small','Ключ имени: '+r.nameKey,'muted'));
    if(ids.length){
      const d=el('details'), list=el('ul');
      d.append(el('summary','Модель и определение NPC'));
      for(const identity of ids) {
        const info=catalog.npcIdentityPreview?.[identity];
        const description=info ? info.assetSlug+' · '+text(info.assetNameKey)+' ('+info.assetNameKey+')' : identity;
        const row=el('li',description);
        if(info) row.append(el('small',identity,'muted'));
        list.append(row);
      }
      d.append(list);role.append(d);
    }
    flow.append(role);
    const dialog=catalog.dialogs?.[r.dialog];
    if(!dialog){flow.append(card('Диалог не найден','Проверьте ссылку роли на диалог.',r.dialog));return;}
    flow.append(card('Диалог',text(dialog.textKey),(dialog.kind==='service'?'Сервисный':'Сюжетный')+' · '+r.dialog+' · '+(dialog.textKey || 'без ключа')));
    const q=catalog.quests?.[dialog.quest];
    const quest=card('Квест',q?text(q.titleKey):dialog.quest?'Не найден: '+dialog.quest:'Квест не назначен',q?text(q.objectiveKey):'');
    if(q)quest.append(routeButton(dialog.quest));
    const caps=card('Действия NPC','Что доступно в этом взаимодействии');showActions(caps,actions(dialog,r));flow.append(quest,caps);
  }
  function dialogs(){
    for(const [id,d] of Object.entries(catalog.dialogs || {})){
      const roles=linkedRoles(id);
      const box=card(text(d.textKey),roles.length?'Роли: '+roles.map(([,r])=>text(r.nameKey)).join(', '):'Нет связанных ролей',id);
      if(d.quest)box.append(el('p',catalog.quests?.[d.quest]?'Квест: '+text(catalog.quests[d.quest].titleKey):'Квест не найден: '+d.quest));
      const all=d.actions ?? roles.flatMap(([,r])=>actions(null,r));
      showActions(box,[...new Map(all.filter(Boolean).map(a=>[JSON.stringify(a),a])).values()]);flow.append(box);
    }
  }
  function purchaseQuestStatus(q) {
    const rule=q.purchase;
    if (!rule || typeof rule.shopId!=='string' || !Array.isArray(rule.toolSlugs)) return null;
    const shop=catalog.shops?.[rule.shopId];
    const role=catalog.assignments?.[q.targetNpcId];
    const roles=catalog.shopBindings?.[rule.shopId]?.roles || [];
    const blocked=new Set((catalog.shopPublication?.shops?.[rule.shopId]?.issues || [])
      .map(row=>row.pageId+'/'+row.recipeId));
    const products=new Set((shop?.pages || []).flatMap(page=>(page.recipes || [])
      .filter(recipe=>!blocked.has(page.id+'/'+recipe.id)).map(recipe=>recipe.product?.slug)));
    const published=new Set((catalog.shopPublication?.items || []).map(row=>row.slug));
    const missing=rule.toolSlugs.filter(slug=>!published.has(slug) || !products.has(slug));
    const block=el('div',undefined,'npc-quest-purchase');
    block.append(el('strong','Покупки для квеста'),el('p',(shop?.title || rule.shopId)+': '+rule.toolSlugs.join(', ')));
    if (rule.materialBudget && typeof rule.materialBudget==='object') {
      const itemName=slug=>catalog.shopPublication?.items?.find(item=>item.slug===slug)?.name || slug;
      block.append(el('p','Бюджет материалов: '+Object.entries(rule.materialBudget)
        .map(([slug,amount])=>amount+' × '+itemName(slug)).join(', ')+'.'));
      const totals=new Map();
      for (const slug of rule.toolSlugs.filter(slug=>published.has(slug))) {
        const matching=(shop?.pages || []).flatMap(page=>page.recipes || [])
          .filter(recipe=>recipe.product?.slug===slug && recipe.product.count===1 && recipe.stock==null);
        if (matching.length!==1) continue;
        for (const row of matching[0].ingredients || []) {
          if (typeof row.slug==='string' && Number.isSafeInteger(row.count) && row.count>0)
            totals.set(row.slug,(totals.get(row.slug)||0)+row.count);
        }
      }
      const shortfall=[...totals].filter(([slug,amount])=>amount>(rule.materialBudget[slug] || 0))
        .map(([slug,amount])=>itemName(slug)+' '+amount+'/'+(rule.materialBudget[slug] || 0));
      if (shortfall.length) block.append(el('p','Цены выше бюджета квеста: '+shortfall.join(', ')+'.','shop-item-problem'));
    }
    if (Number.isSafeInteger(rule.rewardGold) && rule.rewardGold > 0)
      block.append(el('p','+ '+rule.rewardGold+' золота один раз за квест.'));
    if (missing.length) block.append(el('p',(catalog.shopPublication?.catalogMode==='registered'
      ? 'Нет инвентарной записи или рецепта: '
      : 'Ещё нет карточки или рецепта: ')+missing.join(', '),'shop-item-problem'));
    if (!role || !roles.includes(role)) block.append(el('p','Магазин не назначен целевому NPC.','shop-item-problem'));
    return block;
  }
  function quests(routes){
    for(const [id,q] of Object.entries(catalog.quests || {})){
      const box=card(text(q.titleKey),routes?routeInfo(q):text(q.objectiveKey),id);
      if(!routes){box.append(el('p',routeInfo(q)));const purchase=purchaseQuestStatus(q);if(purchase)box.append(purchase);}
      box.append(routeButton(id));flow.append(box);
    }
  }
  function capabilities(){
    for(const type of catalog.capabilities || [])flow.append(card(type,type==='open_shop'?'Открывает окно назначенного магазина.':'Тип действия из каталога NPC.'));
    for(const [id,s] of Object.entries(catalog.shops || {})){
      const bound=catalog.shopBindings?.[id]?.roles || [];
      const box=card(s.title,bound.length?'Роли: '+bound.join(', '):'Нет связанных ролей',id);box.append(openShop(id));flow.append(box);
    }
    for(const issue of catalog.shopPublication?.bindingIssues || [])flow.append(card('Отсутствует магазин',issue.shopId || 'Магазин не указан','Роль: '+issue.roleId));
  }
  function render(){
    const current=tabs.find(t=>t.dataset.npcTab===active);
    for(const t of tabs){const on=t===current;t.classList.toggle('active',on);t.setAttribute('aria-selected',String(on));t.tabIndex=on?0:-1;}
    get('content').setAttribute('aria-labelledby',current.id);
    picker.parentElement.hidden=active!=='roles';assignment.textContent=descriptions[active];
    flow.replaceChildren();flow.className=active==='shop'?'npc-shop-workspace':'npc-interaction-flow';
    if(!catalog)return;
    ({roles,dialogs,quests:()=>quests(false),routes:()=>quests(true),capabilities,shop:()=>shop.draw(flow)})[active]();
    if(!flow.children.length)flow.append(card('Нет записей','В сохранённом каталоге для этого раздела пока нет данных.'));
  }
  function activate(key,focus){
    active=key;tell('');render();if(focus)tabs.find(t=>t.dataset.npcTab===key).focus();
  }
  tabs.forEach((t,index)=>{
    t.onclick=()=>activate(t.dataset.npcTab,false);
    t.onkeydown=e=>{
      const dest={ArrowRight:(index+1)%tabs.length,ArrowLeft:(index-1+tabs.length)%tabs.length,Home:0,End:tabs.length-1}[e.key];
      if(dest===undefined)return;e.preventDefault();activate(tabs[dest].dataset.npcTab,true);
    };
  });
  picker.onchange=render;get('reload').onclick=()=>refresh();
  const guard=e=>{if(shop.dirty()){e.preventDefault();e.returnValue='';}};
  window.addEventListener('beforeunload',guard);
  window.game1QuestDialogsLoad=()=>{
    if(matchMedia('(max-width: 1050px)').matches && root.getBoundingClientRect().top>innerHeight)
      root.scrollIntoView({block:'start'});
    return refresh();
  };
  render();
})();
