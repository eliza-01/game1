(() => {
  const ui=window.Game1NpcUi;
  const {el,button,card,actions,post}=ui;
  const root=document.getElementById('quest-dialogs-view');
  const get=id=>document.getElementById('quest-dialog-'+id);
  const picker=get('role'), flow=get('flow'), status=get('status'), assignment=get('assignment');
  const tabs=[...root.querySelectorAll('[data-npc-tab]')];
  let catalog=null, active='roles', busy=false;
  let questDrafts=null, questEdit=null, questDirty=false, questOriginal=null, questEditRevision=null, questArchiveOpen=false;
  const standardByInstant=new WeakMap();
  let questEditCatalogRevision=null;
  const text=key=>ui.text(catalog,key);
  const tell=(message,tone='')=>{status.dataset.tone=tone;status.textContent=message;};
  const setBusy=value=>{
    busy=value; get('content').inert=value; root.querySelector('[role=tablist]').inert=value;
    get('reload').disabled=value; get('content').setAttribute('aria-busy',String(value));syncApplyAvailability();
  };
  const roleEditor=ui.rolesWorkspace({catalog:()=>catalog,render,tell,setBusy,dirtyChanged:()=>syncDirty(),
    complete:(data,id,message)=>{accept(data);if(data.roles?.[id])picker.value=id;previousRole=picker.value;render();tell(message);}});
  let previousRole='';
  const shop=ui.shopWorkspace({catalog:()=>catalog,accept,render,tell,setBusy,refresh,
    dirtyChanged:()=>syncDirty()});
  function syncDirty(){get('dirty').hidden=!(shop.dirty() || questDirty || roleEditor.dirty());syncApplyAvailability();}
  function accept(data){
    catalog=data;shop.update(data);
    const previous=picker.value;
    picker.replaceChildren(...Object.entries(data.roles || {}).map(([id,r])=>
      new Option(text(r.nameKey)+(r.titleKey ? ' · '+text(r.titleKey) : ''),id)));
    if(data.roles?.[previous])picker.value=previous;
    picker.disabled=!picker.options.length;
    previousRole=picker.value;
    get('revision').textContent='Ревизия '+data.revision;
  }
  async function refresh(onSuccess){
    if(busy)return;setBusy(true);tell('Загрузка каталога…');
    try{
      const data=await request('/api/quest-dialogs',{cache:'no-store'});
      if(typeof onSuccess==='function')onSuccess();
      accept(data);render();tell((shop.dirty() || questDirty || roleEditor.dirty())?'Каталог обновлён. Несохранённые изменения остались в этой вкладке.':'');
    }catch(error){tell('Не удалось загрузить каталог: '+error.message+'. Нажмите «Обновить», чтобы повторить.','error');}
    finally{setBusy(false);}
  }
  const descriptions={
    roles:'Создайте роль с именем и титулом, затем выберите размещённого NPC ниже.',
    dialogs:'Содержание диалогов и их связи с ролями. Тексты показаны на русском, если есть перевод.',
    quests:'Черновики квестов: настройте начало, промежуточные этапы и завершение.',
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
    if(catalog.roleEditor)roleEditor.draw(flow,id);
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
    if(!catalog.roleEditor)flow.append(role);
    const dialog=catalog.dialogs?.[r.dialog];
    if(!dialog){if(r.dialog)flow.append(card('Диалог не найден','Проверьте ссылку роли на диалог.',r.dialog));return;}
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
  function quests(routes){
    if(!routes){drawDrafts();return;}
    for(const [id,q] of Object.entries(catalog.quests || {})){
      const box=card(text(q.titleKey),routes?routeInfo(q):text(q.objectiveKey),id);
      if(!routes){box.append(el('p',routeInfo(q)));}
      box.append(routeButton(id));flow.append(box);
    }
  }
  const questKinds=[['kill','Убить'],['obtain','Получить предмет'],['talk','Диалог с NPC']];
  const legacyQuestKind=['possess','Иметь предмет (старое условие)'];
  const itemObjective=kind=>kind==='obtain' || kind==='possess';
  const instantMode=record=>record.completionMode==='instant';
  const visibleReplica=record=>record.dialogs?.offer?.trim()?record.dialogs.offer:'';
  const questDisplayName=record=>instantMode(record)?record.authorTitle||'Без названия':record.title;
  const questCard=(record,body,meta)=>{
    const node=card(questDisplayName(record),body,meta);
    if(instantMode(record))node.querySelector('h3').classList.add('npc-quest-author-title');
    return node;
  };
  const questItemActions=[['take','Забрать','Списать у игрока.'],['give','Выдать','Выдать игроку.']];
  const questActionKeys=['require',...questItemActions.map(([key])=>key)];
  const legacyAvailability=step=>step.itemActions?.require || [];
  const terminalTalk=record=>record.objectives?.at(-1)?.endsQuest === true ? record.objectives.at(-1) : null;
  const questTalkDrafts=new WeakMap(), questObtainDrafts=new WeakMap();
  const questBadId='[a-z0-9][a-z0-9_]{0,63}';
  function focusQuest(key,fallback){
    const choices=[...flow.querySelectorAll('[data-quest-focus]')];
    (choices.find(node=>node.dataset.questFocus===key&&!node.disabled)
      || choices.find(node=>node.dataset.questFocus===fallback&&!node.disabled))?.focus();
  }
  async function loadDrafts(focus=false){
    if(busy)return;
    setBusy(true);
    try {
      questDrafts=await request('/api/quest-dialogs/drafts',{cache:'no-store'});
      render();
      tell(questDirty?'Список обновлён. Несохранённые изменения оставлены в редакторе.':'');
    }
    catch(error){tell('Не удалось загрузить черновики: '+error.message,'error');}
    finally{setBusy(false);if(focus)focusQuest('refresh');}
  }
    function syncApplyAvailability(){
      for(const node of flow.querySelectorAll('[data-apply-quest]')){
        const id=node.dataset.applyQuest;
        const state=questDrafts.questApplyStatus?.[id];
        const unsaved=questDirty && questOriginal===id;
        const action=node.querySelector('button');
        const hint=node.querySelector('small');
        action.disabled=busy||unsaved||state?.state!=='different';
        hint.textContent=unsaved?'Сначала сохраните изменения черновика.':state?.state==='different'?
          'Сохранённый черновик отличается от игровой версии.':state?.state==='same'?
          'Черновик совпадает с игровой версией.':state?.reason||'Обновите список черновиков.';
      }
    }
  function drawDrafts(){
    const tag=(node,key)=>{node.dataset.questFocus=key;return node;};
    const toolbar=el('div',undefined,'npc-quest-toolbar');
    const notes=el('div',undefined,'npc-quest-intro');
    notes.append(el('h3','Квесты'),el('p','Одна встреча и подарок или цепочка с целями.','muted'));
    const controls=el('div',undefined,'npc-quest-actions');
    const refreshDrafts=tag(button('Обновить черновики',()=>loadDrafts(true)),'refresh');
    const support=questDrafts?.authoringCapabilities || {};
    const begin=mode=>{
      if(!questDrafts || (mode==='instant' && !support.instantRewardDialogue))return;
      if(questDirty && !confirm('Отменить несохранённые изменения?'))return;
      const archivedIds=Object.keys(catalog.inactiveQuestDefinitions || {}).map(id=>({id}));
      questEdit={id:ui.nextId([...questDrafts.drafts,...Object.values(catalog.questDefinitions || {}),...archivedIds],'quest_'),description:'',giverNpcId:'',turnInNpcId:'',objectives:[],
        dialogs:{offer:'',active:'',ready:'',completed:''},rewards:{gold:0,xp:0,items:[]}};
      if(mode==='instant'){questEdit.completionMode='instant';questEdit.authorTitle='';}else questEdit.title='';
      questOriginal=null;questEditRevision=questDrafts.revision;questEditCatalogRevision=catalog.revision;questDirty=false;
      render();syncDirty();focusQuest(mode==='instant'?'instant-title':'title');
    };
    const create=tag(button('Квест с целями',()=>begin('standard')),'create');
    const createDialogue=tag(button('Диалог с выдачей',()=>begin('instant'),'primary'),'create-dialogue');
    create.disabled=!questDrafts;
    createDialogue.disabled=!support.instantRewardDialogue;
    createDialogue.title=support.instantRewardDialogue?'Один NPC, одна реплика и выдача предметов':
      'Доступно после обновления Host Agent';
    controls.append(createDialogue,create,refreshDrafts);toolbar.append(notes,controls);flow.append(toolbar);
    if(!questDrafts)return;
    if(support.questActivation)notes.append(el('p','Прогресс пока сохраняется только до выхода из обычной игровой сессии.','muted'));
    const refs={...questDrafts.references,npcs:questDrafts.references.npcs.map(row=>{
      const role=catalog.roleEditor ? catalog.presentationByDefinition?.[row.id] : catalog.assignments?.[row.id];
      const nameKey=catalog.roles?.[role]?.nameKey;
      return nameKey?{...row,name:text(nameKey)}:row;
    })};
    const selectLabel=(name,field)=>{
      field.setAttribute('aria-label',name);
      return ui.label(name,field);
    };
    let refreshInstantPreview=()=>{};
    const dirty=()=>{questDirty=true;syncDirty();refreshInstantPreview();};
    function select(rows,value,onChange,options={}){
      const field=el('select');
      const current=String(value ?? '');
      field.required=options.required===true;
      field.append(new Option(options.empty || 'Выберите…',''));
      for(const row of rows)field.append(new Option(row.name+' · '+row.id+
        (row.placed===false?' (не размещён или отключён)':''),String(row.id)));
      if(current && current!=='0' && !rows.some(row=>String(row.id)===current)){
        const unavailable=new Option('Недоступно · '+current,current);
        unavailable.disabled=true;field.append(unavailable);
        field.setCustomValidity('Выберите доступную запись.');
      }
      field.value=current==='0'?'':current;
      field.onchange=()=>{field.setCustomValidity('');onChange(field.value);dirty();};
      return field;
    }
    function field(labelText,value,onChange,options={}){
      const input=el('input');input.type='text';input.value=value || '';
      input.maxLength=options.max || 160;input.required=options.required===true;
      if(options.pattern)input.pattern=options.pattern;
      if(options.focus)tag(input,options.focus);
      input.oninput=()=>{onChange(input.value);dirty();};
      return ui.label(labelText,input);
    }
    function paragraph(labelText,value,onChange){
      const input=el('textarea');input.rows=3;input.maxLength=4000;input.value=value || '';
      input.oninput=()=>{onChange(input.value);dirty();};
      return ui.label(labelText,input);
    }
    function amount(labelText,value,onChange,min=0){
      const input=el('input',undefined,'npc-quest-number');input.type='number';input.min=String(min);input.max='2147483647';input.step='1';
      input.value=value==null?'':String(value);input.required=true;
      input.oninput=()=>{onChange(input.value===''?null:input.valueAsNumber);dirty();};
      return ui.label(labelText,input);
    }
    const layout=el('div',undefined,'npc-quest-layout'+(questEdit?' has-editor':''));
    const labels=Object.fromEntries(Object.entries(refs).map(([name,rows])=>[name,new Map(rows.map(row=>[String(row.id),row.name]))]));
    const targets={kill:'monsters',obtain:'items',possess:'items',talk:'npcs'};
    const itemText=items=>items.map(item=>(labels.items.get(String(item.itemId)) || item.itemId)+' ×'+item.count).join(', ');
    const instantPreview=(parent,draft)=>{
      const npc=labels.npcs.get(draft.giverNpcId) || 'NPC пока не выбран';
      parent.replaceChildren(el('strong',npc),el('h4',draft.authorTitle||'Диалог с выдачей','npc-quest-quote'),
        el('p',visibleReplica(draft) || 'Реплика ещё не написана.','npc-quest-quote'));
      const take=(draft.finishTakeItems || []).filter(row=>row.itemId && row.count>0);
      if(take.length)parent.append(el('p','Забрать: '+itemText(take),'npc-quest-quote'));
      const rewards=draft.rewards.items.filter(row=>row.itemId && row.count>0);
      if(rewards.length){
        const list=el('ul');
        for(const row of rewards)list.append(el('li',itemText([row])));
        parent.append(list);
      }
      const claim=button(take.length?'Подтвердить':'Забрать',()=>{},'primary');claim.disabled=true;
      parent.append(claim);
    };
    const list=el('section',undefined,'npc-quest-list');
    const listTitle=el('h3','Сохранённые черновики');listTitle.id='npc-quest-list-title';
    list.setAttribute('aria-labelledby',listTitle.id);list.append(listTitle);
    const cards=el('div',undefined,'npc-quest-cards');list.append(cards);
    if(!questDrafts.drafts.length)cards.append(el('p','Черновиков пока нет. Выберите «Диалог с выдачей» или «Квест с целями».','muted'));
    const definitions=catalog.questDefinitions || {}, archive=catalog.inactiveQuestDefinitions || {};
    const savedIds=new Set(questDrafts.drafts.map(draft=>draft.id));
    const displayVersion=(definition,presentation)=>instantMode(definition)?
      {...definition,authorTitle:presentation?.title || 'Диалог с выдачей'}:definition;
    const changedNpcAssignments=(prior,next)=>{
      const end=row=>terminalTalk(row)?.targetId || row.turnInNpcId || row.giverNpcId;
      const label=id=>labels.npcs.get(id) || id || '—';
      const changes=[];
      const note=(caption,from,to)=>{if((from||'')!==(to||''))changes.push(caption+': '+label(from)+' → '+label(to));};
      note('Кто выдаёт',prior.giverNpcId,next.giverNpcId);
      note('Кому сдавать',end(prior),end(next));
      const talks=row=>new Map((row.objectives||[]).filter(step=>step.type==='talk'&&!step.endsQuest)
        .map(step=>[step.id,step.targetId]));
      const before=talks(prior),after=talks(next);
      for(const id of new Set([...before.keys(),...after.keys()]))note('NPC цели '+id,before.get(id),after.get(id));
      return changes;
    };
    async function updateVersion(definition,draft,kind,focus){
      const id=definition.id, applying=kind==='apply';
      if(busy || (applying && (!draft || (questDirty && questOriginal===id))))return;
      const previous=catalog.questPreviousVersions?.[id];
      const next=applying?draft:previous?.definition;
      if(!next)return;
      const title=questDisplayName(displayVersion(definition,catalog.questPresentation?.[id]));
      const caption=applying?'Применить черновик к активному квесту':'Вернуть предыдущую версию';
      const info=applying
        ?'Сохранённый черновик заменит игровой сценарий; ID квеста останется прежним. Текущая версия останется доступна для возврата.'
        :'В игру вернётся предыдущая версия. Черновик останется без изменений.';
      const changes=changedNpcAssignments(definition,next);
      if(!confirm(caption+' «'+title+'»?\n\n'+info+(changes.length?'\n\nИзменения NPC:\n'+changes.join('\n'):'')))return;
      const expected=catalog.revision;
      setBusy(true);
      try{
        const result=await post(applying?'draft/apply':'catalog/rollback',{id,catalogRevision:expected,
          ...(applying?{revision:questDrafts.revision}:{})});
        if(result?.id!==id || result?.definition?.id!==id || !Number.isInteger(result.revision) ||
            result.revision<expected || result.revision>expected+1 || !Array.isArray(result.drafts?.drafts))
          throw Error('Host Agent не подтвердил игровую версию. Обновите каталог.');
        const presentations={...catalog.questPresentation};
        if(result.presentation)presentations[id]=result.presentation;else delete presentations[id];
        const preceding={...catalog.questPreviousVersions};
        if(result.previous)preceding[id]=result.previous;else delete preceding[id];
        accept({...catalog,revision:result.revision,questDefinitions:{...definitions,[id]:result.definition},
          questPresentation:presentations,questPreviousVersions:preceding});
        questDrafts={...questDrafts,...result.drafts};
        if(questOriginal===id && !questDirty)questEditCatalogRevision=result.revision;
        render();syncDirty();
        tell(result.changed? (applying?'Черновик применён к активному квесту. ':'Предыдущая версия возвращена. ')+
          'В Studio выполните Sync и запустите новую игру.':'Игровая версия уже соответствует черновику.');
      }catch(error){tell('Игровую версию не удалось обновить: '+error.message,'error');}
      finally{setBusy(false);focusQuest(focus, 'restore-version-'+id);}
    }
    function applyControl(parent,definition,draft,context){
      if(!support.questVersionApply || !draft)return;
      const id=definition.id,key='apply-'+context+'-'+id;
      const wrap=el('div',undefined,'npc-quest-actions');
      wrap.dataset.applyQuest=id;
      const action=tag(button('Применить черновик к активному квесту',()=>updateVersion(definition,draft,'apply',key),'primary'),key);
      wrap.append(el('small','','muted'),action);
      parent.append(wrap);
    }
    async function setAvailable(definition,display,available){
      if(busy)return;
      const id=definition.id, title=questDisplayName(display);
      const action=available?'Вернуть в игровой каталог':'Удалить из игрового каталога';
      const detail=available?'Точная сохранённая версия вернётся в игру, черновик не изменится.':
        (savedIds.has(id)?'Черновик останется. Игровую версию можно вернуть из архива.':
          'Черновика нет. Точная игровая версия сохранится в архиве, откуда её можно вернуть.');
      if(!confirm(action+' «'+title+'»? '+detail))return;
      setBusy(true);let changed=false;
      try{
        const result=await post('catalog/'+(available?'restore':'remove'),{id,catalogRevision:catalog.revision});
        if(!Number.isInteger(result?.revision) || result.revision!==catalog.revision+1 ||
            Boolean(result.questDefinitions?.[id])!==available || Boolean(result.inactiveQuestDefinitions?.[id])===available)
          throw Error('Host Agent не подтвердил изменение. Нажмите «Обновить», чтобы сверить каталог.');
        questArchiveOpen=true;
        const {drafts,...snapshot}=result;
        if(drafts?.drafts)questDrafts={...questDrafts,...drafts};
        accept({...catalog,...snapshot});render();syncDirty();changed=true;
        tell((available?'Квест возвращён в игровой каталог.':'Квест удалён из игрового каталога и сохранён в архиве.')+
          ' Для проверки в Studio выполните Sync и запустите новый Play.');
      }catch(error){tell('Каталог не изменён: '+error.message,'error');}
      finally{setBusy(false);focusQuest(((changed?!available:available)?'restore-':'remove-')+id);}
    }
    const activeQuests=el('section',undefined,'npc-quest-list');
    const activeTitle=el('h3','В игровом каталоге');
    activeTitle.id='npc-quest-active-title';activeQuests.setAttribute('aria-labelledby',activeTitle.id);
    activeQuests.append(activeTitle);
    for(const definition of Object.values(definitions)){
      const giver=labels.npcs.get(definition.giverNpcId) || definition.giverNpcId;
      const display=displayVersion(definition,catalog.questPresentation?.[definition.id]);
      const row=questCard(display,'NPC: '+giver+' · '+
        (instantMode(definition)?'Диалог с выдачей':'Целей: '+definition.objectives.length),definition.id+' · v'+definition.version);
      if(support.questCatalogArchive){
        const actions=el('div',undefined,'npc-quest-actions');
        const draft=questDrafts.drafts.find(candidate=>candidate.id===definition.id);
        const versions=el('div',undefined,'npc-quest-actions');
        applyControl(versions,definition,draft,'active');
        if(support.questVersionApply&&catalog.questPreviousVersions?.[definition.id]){
          const key='restore-version-'+definition.id;
          versions.append(tag(button('Вернуть предыдущую версию',()=>updateVersion(definition,null,'rollback',key)),key));
        }
        if(versions.childElementCount)row.append(versions);
        actions.append(tag(button('Удалить из игрового каталога',()=>setAvailable(definition,display,false),'quiet-danger'),'remove-'+definition.id));
        row.append(actions);
      }
      activeQuests.append(row);
    }
    if(!Object.keys(definitions).length){
      activeQuests.append(el('p',support.questActivation?'В игровом каталоге пока нет новых квестов.':
        'Этот Host Agent пока умеет только сохранять черновики.','muted'));
    }
    const inactive=Object.values(archive);
    let archivedQuests;
    if(support.questCatalogArchive && inactive.length){
      const drawer=el('details',undefined,'npc-quest-preview');drawer.open=questArchiveOpen;
      drawer.append(el('summary','Снятые с игры · '+inactive.length));
      drawer.ontoggle=()=>{questArchiveOpen=drawer.open;};
      for(const saved of inactive){
        const definition=saved.definition, display=displayVersion(definition,saved.presentation);
        const row=questCard(display,'Сохранена прежняя игровая версия',definition.id+' · v'+definition.version);
        const actions=el('div',undefined,'npc-quest-actions');
        actions.append(tag(button('Вернуть в игровой каталог',()=>setAvailable(definition,display,true)),'restore-'+definition.id));
        row.append(actions);drawer.append(row);
      }
      archivedQuests=el('section',undefined,'npc-quest-list');
      const archiveTitle=el('h3','Архив игровых квестов');archiveTitle.id='npc-quest-archive-title';
      archivedQuests.setAttribute('aria-labelledby',archiveTitle.id);
      archivedQuests.append(archiveTitle,drawer);
    }
    for(const draft of questDrafts.drafts){
      const row=questCard(draft,instantMode(draft)?'Диалог с выдачей':'Целей: '+draft.objectives.length,draft.id);
      if(questOriginal===draft.id)row.classList.add('is-editing');
      const actions=el('div',undefined,'npc-quest-actions');
      actions.append(tag(button('Редактировать',()=>{
        if(questOriginal===draft.id){focusQuest(instantMode(draft)?'instant-title':'title');return;}
        if(questDirty && !confirm('Отменить несохранённые изменения?'))return;
        questEdit=structuredClone(draft);questOriginal=draft.id;questEditRevision=questDrafts.revision;
        questEditCatalogRevision=catalog.revision;questDirty=false;
        render();syncDirty();focusQuest(draft.completionMode==='instant'?'instant-title':'title');
      }),'edit-'+draft.id));
      actions.append(tag(button('Удалить черновик',async()=>{
        if(busy || !confirm('Удалить черновик «'+questDisplayName(draft)+'»?'))return;
        if(questDirty && questOriginal===draft.id && !confirm('Несохранённые изменения этого черновика будут потеряны. Продолжить?'))return;
        setBusy(true);let removed=false;
        try{
          const saved=await post('draft/delete',{revision:questDrafts.revision,id:draft.id});
          questDrafts={...questDrafts,...saved};removed=true;
          if(questOriginal===draft.id){questEdit=null;questOriginal=null;questEditRevision=null;questDirty=false;}
          render();syncDirty();tell('Черновик удалён.');
        }catch(error){tell('Черновик не удалён: '+error.message,'error');}
        finally{setBusy(false);focusQuest(removed?'create':'delete-'+draft.id);}
      },'quiet-danger'),'delete-'+draft.id));
      if(definitions[draft.id]){
        const prefix='В игре активна версия этого квеста. ';
        row.append(el('p',prefix+(support.questVersionApply?
          'Сохранение черновика не меняет игровой сценарий.':
          'Чтобы заменить сценарий, нужен обновлённый Host Agent.'),'muted'));
        if(instantMode(definitions[draft.id]))row.append(el('p','Одно название диалога можно обновить отдельным сохранением.','muted'));
        applyControl(actions,definitions[draft.id],draft,'draft');
      }else if(archive[draft.id]){
        row.append(el('p','Прежняя игровая версия в архиве. Её можно вернуть без изменений. Для нового сценария создайте черновик с другим ID.','muted'));
      }else if(support.questActivation){
        const launch=tag(button('Активировать в игровом каталоге',async()=>{
          if(busy || (questDirty && questOriginal===draft.id))return;
          if(!confirm('Активировать сохранённый квест «'+questDisplayName(draft)+'»? Позже её можно заменить сохранённым черновиком.'))return;
          setBusy(true);let activated=false;
          try{
            const result=await post('draft/activate',{revision:questDrafts.revision,id:draft.id,
              ...(support.questCatalogArchive?{catalogRevision:catalog.revision}:{})});
            if(result?.definition?.id!==draft.id || !Number.isInteger(result.revision))
              throw Error('Host Agent не подтвердил активацию. Обновите страницу для проверки.');
            catalog={...catalog,revision:result.revision,questDefinitions:{...catalog.questDefinitions,[draft.id]:result.definition},
               ...(result.presentation?{questPresentation:{...catalog.questPresentation,[draft.id]:result.presentation}}:{})};
            get('revision').textContent='Ревизия '+result.revision;
            activated=true;render();syncDirty();
            tell('Квест в игровом каталоге. В Studio выполните Sync и запустите обычную сессию. Прогресс пока сохраняется только до выхода.');
          }catch(error){tell('Квест не активирован: '+error.message,'error');}
          finally{setBusy(false);focusQuest((activated?'edit-':'activate-')+draft.id);}
        },'primary'),'activate-'+draft.id);
        launch.disabled=questDirty && questOriginal===draft.id;
        actions.prepend(launch);
      }
      const preview=el('details',undefined,'npc-quest-preview');
      preview.append(el('summary',draft.completionMode==='instant'?'Как увидит игрок':'Посмотреть сценарий'));
      preview.ontoggle=()=>{
        if(!preview.open || preview.querySelector('.npc-quest-preview-flow'))return;
        const giver=labels.npcs.get(draft.giverNpcId) || draft.giverNpcId;
        const turnIn=labels.npcs.get(draft.turnInNpcId) || draft.turnInNpcId || giver;
        const story=el('div',undefined,'npc-quest-preview-flow');
        if(draft.completionMode==='instant'){instantPreview(story,draft);preview.append(story);return;}
        const line=(parent,key,value)=>{if(value)parent.append(el('p',key+': '+value,'npc-quest-quote'));};
        story.append(el('h4','Начало · '+giver));
        line(story,'Реплика',draft.dialogs.offer);
        if(draft.startTakeItems?.length)line(story,'Забрать при принятии',itemText(draft.startTakeItems));
        if(draft.startItems?.length)line(story,'Выдача при принятии',itemText(draft.startItems));
        if(draft.objectives.length){
          story.append(el('h4','Промежуточные этапы'));
          const steps=el('ol');
          for(const objective of draft.objectives){
            const key=String(objective.itemId ?? objective.targetId);
            const target=labels[targets[objective.type]]?.get(key) || key;
            const kind=[...questKinds,legacyQuestKind].find(([id])=>id===objective.type)?.[1] || objective.type;
            const step=el('li',objective.items?kind+': '+itemText(objective.items)+' (все)':
              kind+': '+target+(objective.type==='talk'&&objective.count===1?'':' ×'+objective.count));
            if(objective.endsQuest)step.append(el('strong',' · Завершает квест'));
            line(step,objective.endsQuest?'Финальная реплика':'Реплика',objective.dialogText);
            const legacy=legacyAvailability(objective);
            if(legacy.length)step.append(el('p','Старое условие наличия (только чтение): '+itemText(legacy)));
            for(const [action,title] of questItemActions){
              const rows=objective.itemActions?.[action] || [];
              if(rows.length)step.append(el('p',title+': '+itemText(rows)));
            }
            steps.append(step);
          }
          story.append(steps);
        }
        if(terminalTalk(draft)){
          if(draft.finishTakeItems?.length || draft.rewards.items.length)
            story.append(el('p','Перед активацией перенесите предметы отдельного финала в последний этап.','npc-quest-compat'));
          preview.append(story);return;
        }
        story.append(el('h4','Завершение · '+turnIn));
        if(draft.finishTakeItems?.length)line(story,'Забрать',itemText(draft.finishTakeItems));
        line(story,'Перед сдачей',draft.dialogs.ready);
        line(story,'После сдачи',draft.dialogs.completed);
        const rewards=draft.rewards.items.map(item=>(labels.items.get(String(item.itemId)) || item.itemId)+' ×'+item.count);
        if(draft.rewards.gold)rewards.push('Старое числовое золото ×'+draft.rewards.gold+' (не выдаётся)');
        if(draft.rewards.xp)rewards.push('Старый опыт ×'+draft.rewards.xp+' (не выдаётся)');
        if(rewards.length)story.append(el('p','Награды: '+rewards.join(', ')));
        preview.append(story);
      };
      row.append(preview,actions);cards.append(row);
    }
    flow.append(layout);
    if(!questEdit){layout.append(list);if(Object.keys(definitions).length || inactive.length || !support.questActivation)flow.append(activeQuests);if(archivedQuests)flow.append(archivedQuests);syncApplyAvailability();return;}
    const form=el('form',undefined,'npc-interaction-card npc-quest-editor');
    const instant=questEdit.completionMode==='instant';
    const terminal=terminalTalk(questEdit);
    const heading=el('h3',instant?'Диалог с выдачей':questOriginal?'Редактор черновика':'Новый квест');
    heading.id='npc-quest-editor-title';
    form.setAttribute('aria-labelledby',heading.id);form.append(heading);
    if(!instant){
    const intro=el('div',undefined,'npc-quest-fields');
    const idField=field('Идентификатор (латиница, цифры, _)',questEdit.id,v=>questEdit.id=v,{max:64,pattern:questBadId,required:true});
    idField.querySelector('input').readOnly=questOriginal!==null;
    intro.append(field('Название',questEdit.title,v=>questEdit.title=v,{required:true,focus:'title'}),idField);
    const description=paragraph('Описание для журнала',questEdit.description,v=>questEdit.description=v);
    description.classList.add('npc-quest-wide');intro.append(description);form.append(intro);
    }

    if(!support.middleDialogText || !support.middleItemActions || !support.emptyObjectives){
      const warning=el('p','Эта версия Host Agent ещё не сохраняет новые поля. Введённое не будет отброшено: после обновления Host нажмите «Обновить черновики».','npc-quest-compat');
      form.append(warning);
    }
    if(instant){
      const previous=questDrafts.drafts.find(row=>row.id===questOriginal);
      const required=!previous || !instantMode(previous) || Boolean(previous.authorTitle);
      const title=field('Название',questEdit.authorTitle,v=>questEdit.authorTitle=v,{required,focus:'instant-title'});
      form.append(title,el('p',support.runtimeInstantTitle?
        (definitions[questEdit.id]?'Игрок видит название над репликой. Для переименования активного диалога сохраните только название.':
          'Игрок увидит название над репликой после активации.'):
        'Этот Host Agent пока не передаёт название в игру.','muted'));
    }
    const group=(title,key)=>{
      const section=el('section',undefined,'npc-quest-group npc-quest-stage');section.dataset.questStage=key;
      const label=el('h4',title);label.id='npc-quest-stage-'+key;
      section.setAttribute('aria-labelledby',label.id);section.append(label);form.append(section);return section;
    };
    function itemRows(parent,rows,key,aria,record){
      const picks=[];
      const updateOptions=()=>{
        const chosen=new Set(rows.map(row=>String(row.itemId)).filter(id=>id!=='0'));
        for(const pick of picks){
          for(const option of pick.options)option.disabled=option.dataset.invalid==='yes' ||
            (!!option.value && option.value!==pick.value && chosen.has(option.value));
        }
      };
      rows.forEach((entry,n)=>{
        const line=el('div',undefined,'npc-quest-compact-row');
        const pick=tag(select(refs.items,entry.itemId,v=>{
          entry.itemId=Number(v)||0;record(rows);updateOptions();
        },{required:true}),key+'-'+n);
        for(const option of pick.options)if(option.disabled)option.dataset.invalid='yes';
        pick.setAttribute('aria-label',aria+': предмет '+(n+1));picks.push(pick);
        const count=amount('Количество',entry.count,v=>{entry.count=v;record(rows);},1).querySelector('input');
        count.setAttribute('aria-label',aria+': количество '+(n+1));
        const remove=button('×',()=>{
          rows.splice(n,1);record(rows);dirty();render();
          focusQuest(rows.length?key+'-'+Math.min(n,rows.length-1):'add-'+key);
        },'quiet-danger npc-quest-delete-row');
        const label='Удалить предмет '+(n+1)+' · '+aria;
        remove.setAttribute('aria-label',label);remove.title=label;
        line.append(pick,count,remove);parent.append(line);
      });
      updateOptions();
    }
    function addRow(rows,key,text,record){
      const add=tag(button(text,()=>{
        const n=rows.length;rows.push({itemId:0,count:1});record(rows);
        dirty();render();focusQuest(key+'-'+n);
      }),'add-'+key);
      add.disabled=rows.length>=50;
      return add;
    }
    function takeGroup(parent,key,label){
      const rows=questEdit[key] || [];
      if(!support.questItemExchanges && !rows.length)return;
      const section=el('div',undefined,'npc-quest-group');
      const record=next=>{if(next.length)questEdit[key]=next;else delete questEdit[key];};
      section.append(el('strong',label),
        el('small','Забирать пока можно только складываемые предметы. Инструменты и оружие можно выдавать.','muted'));
      itemRows(section,rows,key,label,record);
      if(support.questItemExchanges)section.append(addRow(rows,key,'+ Забрать',record));
      parent.append(section);
    }
    const first=group(instant?'Диалог':'Начало','start');
    const npc=tag(select(refs.npcs,questEdit.giverNpcId,v=>questEdit.giverNpcId=v,{required:true}),'quest-npc');
    first.append(selectLabel('Выдающий NPC',npc),paragraph(instant?'Реплика NPC':'Начальная реплика NPC',
      questEdit.dialogs.offer,v=>questEdit.dialogs.offer=v));
    if(support.instantRewardDialogue){
      const mode=tag(el('input'),'quest-terminal');mode.type='checkbox';mode.checked=instant;
      mode.onchange=()=>{
        if(mode.checked){
          const previous=questEdit;
          const advanced=previous.objectives.length || previous.turnInNpcId && previous.turnInNpcId!==previous.giverNpcId ||
            previous.description || previous.rewards.items.length || previous.rewards.gold || previous.rewards.xp || previous.finishTakeItems?.length ||
            ['active','ready','completed'].some(key=>previous.dialogs[key]);
          if(advanced && !confirm('При сохранении конечной реплики этапы и прежнее завершение не войдут в новый сценарий. Снимите отметку до сохранения, чтобы вернуть их.')){
            mode.checked=false;return;
          }
          questEdit={id:previous.id,authorTitle:previous.title,description:'',giverNpcId:previous.giverNpcId,
            turnInNpcId:previous.giverNpcId,completionMode:'instant',objectives:[],
            dialogs:{offer:previous.dialogs.offer,active:'',ready:'',completed:''},
             rewards:{gold:0,xp:0,items:previous.startItems || []},
             ...(previous.startTakeItems?.length?{finishTakeItems:previous.startTakeItems}:{})};
          standardByInstant.set(questEdit,previous);
        }else{
          const previous=standardByInstant.get(questEdit);
          const base=previous || {id:questEdit.id,title:questEdit.authorTitle||'',description:'',objectives:[],
            dialogs:{active:'',ready:'',completed:''},rewards:{gold:0,xp:0,items:[]}};
          questEdit={...base,giverNpcId:questEdit.giverNpcId,turnInNpcId:previous?.turnInNpcId || '',
             dialogs:{...base.dialogs,offer:questEdit.dialogs.offer},startItems:questEdit.rewards.items};
           if(questEdit.finishTakeItems?.length)questEdit.startTakeItems=questEdit.finishTakeItems;
           else delete questEdit.startTakeItems;
        }
        dirty();render();focusQuest('quest-terminal');
      };
      first.append(ui.label('Завершить на этой реплике',mode));
    }
    let finish;
    if(!instant){
    takeGroup(first,'startTakeItems','Забрать при принятии');
    if(support.startItems || questEdit.startItems?.length){
      const startGroup=el('div',undefined,'npc-quest-group');
      const rows=questEdit.startItems || [];
      const record=next=>{if(next.length)questEdit.startItems=next;else delete questEdit.startItems;};
       startGroup.append(el('strong','Выдать при принятии'),el('p','Предметы меняются только после «Принять». Если обмен не проходит, квест не начнётся.','muted'));
      itemRows(startGroup,rows,'starter','Выдача при принятии',record);
      if(support.startItems)startGroup.append(addRow(rows,'starter','Добавить предмет при принятии',record));
      first.append(startGroup);
    }
    const optional=el('details',undefined,'npc-quest-optional');
    optional.append(el('summary','Повторный разговор (необязательно)'),
      paragraph('Квест выполняется',questEdit.dialogs.active,v=>questEdit.dialogs.active=v));
    first.append(optional);
    const goals=group('Промежуточные этапы','middle');
    if(!questEdit.objectives.length)goals.append(el('p','Можно оставить только начало и завершение: добавьте реплику или обмен в финале.','muted'));
    else goals.append(el('p','Этапы идут сверху вниз. «Получить» считает новые предметы, когда этот этап активен.','muted'));

    function talkDetails(objective,index){
      const details=el('div',undefined,'npc-quest-talk');
      if(support.terminalTalk || objective.endsQuest){
        const id='terminal-'+index;
        const final=tag(el('input'),id);final.type='checkbox';final.checked=Boolean(objective.endsQuest);
        final.disabled=!support.terminalTalk || index!==questEdit.objectives.length-1;
        final.onchange=()=>{
          if(final.checked)objective.endsQuest=true;else delete objective.endsQuest;
          dirty();render();focusQuest(id);
        };
        details.append(ui.label('Завершить квест здесь',final));
        if(final.disabled && !final.checked)details.append(el('small','Завершить квест может только последний этап.','muted'));
      }
      details.append(paragraph(objective.endsQuest?'Финальная реплика NPC':'Реплика NPC',objective.dialogText,v=>{
        if(v==='')delete objective.dialogText;
        else objective.dialogText=v;
      }));
      const panel=el('div',undefined,'npc-quest-talk-items');
      if(!support.questItemExchanges)panel.append(el('p','Для активации обменов нужен обновлённый Host Agent. Эти строки пока сохраняются в черновике.','npc-quest-compat'));
      if(objective.endsQuest){
        panel.append(el('p','Эта реплика и обмен завершают квест одной кнопкой. NPC и реплики отдельного финала сохранены в черновике и вернутся при снятии отметки.','muted'));
        const pendingTake=questEdit.finishTakeItems || [], pendingGive=questEdit.rewards.items;
        if(pendingTake.length || pendingGive.length){
          panel.append(el('p','Перед активацией перенесите предметы отдельного финала в этот этап.','npc-quest-compat'));
          if(pendingTake.length)panel.append(el('p','Забрать: '+itemText(pendingTake)));
          if(pendingGive.length)panel.append(el('p','Выдать: '+itemText(pendingGive)));
          panel.append(button('Перенести предметы в этап',()=>{
            const merge=(a,b)=>{
              const counts=new Map();
              for(const row of [...a,...b])counts.set(row.itemId,(counts.get(row.itemId)||0)+row.count);
              return [...counts].map(([itemId,count])=>({itemId,count}));
            };
            const take=merge(objective.itemActions?.take||[],pendingTake),give=merge(objective.itemActions?.give||[],pendingGive);
            if([take,give].some(side=>side.length>50 || side.some(row=>!row.itemId || !Number.isInteger(row.count) || row.count>1000000))){
              tell('Не удалось перенести предметы: проверьте позиции и суммарные количества.','error');return;
            }
            if(!confirm('Перенести предметы из отдельного финала в этот этап? Количества одинаковых предметов сложатся.'))return;
            objective.itemActions={...objective.itemActions,...(take.length?{take}:{}),...(give.length?{give}:{})};
            delete questEdit.finishTakeItems;questEdit.rewards.items=[];
            dirty();render();focusQuest('terminal-'+index);
          }));
        }
        if(questEdit.rewards.gold || questEdit.rewards.xp)panel.append(el('p','В отдельном финале есть старые числовые награды. Чтобы удалить их, снимите отметку, поправьте финал и снова отметьте этап.','npc-quest-compat'));
      }
      panel.append(el('strong','Действия с предметами'),el('p','Можно забрать и выдать предметы в одном диалоге.','muted'));
      const buttons=el('div',undefined,'npc-quest-actions');
      panel.append(buttons);
      const legacy=legacyAvailability(objective);
      if(legacy.length){
        panel.append(el('p','Старое условие наличия (только чтение): '+itemText(legacy)+
          '. Для активации его нужно удалить.','npc-quest-compat'),
          button('Удалить старое условие',()=>{
            if(!confirm('Удалить старое условие «Попросить» из черновика?'))return;
            delete objective.itemActions.require;
            if(!Object.keys(objective.itemActions).length)delete objective.itemActions;
            dirty();render();focusQuest('step-'+index);
          },'quiet-danger'));
      }
      for(const [key,title,meaning] of questItemActions){
        const rows=objective.itemActions?.[key] || [];
        const keyBase='action-'+index+'-'+key;
        const record=next=>{
          if(next.length)(objective.itemActions ||= {})[key]=next;
          else if(objective.itemActions){
            delete objective.itemActions[key];
            if(!Object.keys(objective.itemActions).length)delete objective.itemActions;
          }
        };
        const add=addRow(rows,keyBase,'+ '+title,record);
        add.title=meaning;buttons.append(add);
        if(!rows.length)continue;
        const box=el('fieldset',undefined,'npc-quest-step npc-quest-action-group');
        box.append(el('legend',title));
        itemRows(box,rows,keyBase,title,record);
        panel.append(box);
      }
      details.append(panel);
      return details;
    }
    questEdit.objectives.forEach((objective,index)=>{
      const row=el('fieldset',undefined,'npc-quest-step');row.append(el('legend','Цель '+(index+1)));
      const fields=el('div',undefined,'npc-quest-fields'), stepKey='step-'+index;
      const kind=tag(el('select'),stepKey);
      const kinds=questKinds.filter(([id])=>id!=='obtain' || support.obtainObjective || objective.type==='obtain');
      if(objective.type==='possess')kinds.push(legacyQuestKind);
      for(const [id,title] of kinds)kind.append(new Option(title,id));
      kind.value=objective.type;
      kind.onchange=()=>{
        if(legacyAvailability(objective).length && !confirm('При смене типа цели старое условие наличия не сохранится. Продолжить?')){
          kind.value=objective.type;return;
        }
        if(objective.type==='talk'){
          questTalkDrafts.set(objective,{targetId:objective.targetId,dialogText:objective.dialogText,itemActions:objective.itemActions,endsQuest:objective.endsQuest});
          delete objective.dialogText;delete objective.itemActions;delete objective.endsQuest;
        }
        if(objective.type==='obtain')questObtainDrafts.set(objective,objective.items?{items:objective.items}:{itemId:objective.itemId,count:objective.count});
        objective.type=kind.value;delete objective.itemId;delete objective.targetId;delete objective.items;
        if(!objective.count || kind.value==='talk')objective.count=1;
        if(kind.value==='obtain' && support.multipleObtainItems){
          const saved=questObtainDrafts.get(objective);
          if(saved?.itemId!==undefined){objective.itemId=saved.itemId;objective.count=saved.count;}
          else {objective.items=saved?.items || [{itemId:0,count:1}];delete objective.count;}
        }else if(itemObjective(kind.value))objective.itemId=0;
        else {
          const previous=kind.value==='talk'?questTalkDrafts.get(objective):null;
          objective.targetId=previous?.targetId || '';
          if(previous?.dialogText!==undefined)objective.dialogText=previous.dialogText;
          if(previous?.itemActions!==undefined)objective.itemActions=previous.itemActions;
          if(previous?.endsQuest && index===questEdit.objectives.length-1)objective.endsQuest=true;
        }
        dirty();render();focusQuest(stepKey);
      };
      fields.append(selectLabel('Тип',kind));
      let itemGroup;
      if(objective.type==='obtain' && (support.multipleObtainItems || objective.items)){
        const rows=objective.items || [{itemId:objective.itemId,count:objective.count}];
        const record=next=>{
          if(objective.items || next.length!==1){
            objective.items=next;delete objective.itemId;delete objective.count;
          }else ({itemId:objective.itemId,count:objective.count}=next[0]);
        };
        itemGroup=el('div',undefined,'npc-quest-group');
        itemGroup.append(el('p','Нужно получить все предметы из списка, пока эта цель активна.','muted'));
        itemRows(itemGroup,rows,stepKey,'Получить',record);
        if(support.multipleObtainItems)itemGroup.append(addRow(rows,stepKey,'Добавить предмет в цель',record));
      }else{
        const items=itemObjective(objective.type), choices=items?refs.items:objective.type==='talk'?refs.npcs:refs.monsters;
        const target=select(choices,items?objective.itemId:objective.targetId,v=>{
          if(items)objective.itemId=v?Number(v):0;else objective.targetId=v;
        },{required:true});
        fields.append(selectLabel(items?'Предмет':objective.type==='talk'?'NPC':'Существо',target));
        if(objective.type!=='talk' || objective.count!==1)
          fields.append(amount('Количество',objective.count,v=>objective.count=v,1));
      }
      const actions=el('div',undefined,'npc-quest-actions');
      const move=(delta,title)=>{
        const target=index+delta;
        const b=button(title,()=>{
          [questEdit.objectives[target],questEdit.objectives[index]]=[questEdit.objectives[index],questEdit.objectives[target]];
          dirty();render();focusQuest('step-'+target);
        });
        b.disabled=target<0 || target>=questEdit.objectives.length || Boolean(objective.endsQuest || questEdit.objectives[target]?.endsQuest);
        return b;
      };
      actions.append(move(-1,'Выше'),move(1,'Ниже'));
      actions.append(button('Удалить цель',()=>{
        if(legacyAvailability(objective).length && !confirm('Удалить цель вместе со старым условием наличия?'))return;
        questEdit.objectives.splice(index,1);dirty();render();
        focusQuest(questEdit.objectives.length?'step-'+Math.min(index,questEdit.objectives.length-1):'add-step');
      },'quiet-danger'));
      row.append(fields);if(itemGroup)row.append(itemGroup);if(objective.type==='talk')row.append(talkDetails(objective,index));
      row.append(actions);goals.append(row);
    });
    const add=tag(button('Добавить цель',()=>{
      const index=questEdit.objectives.length-(terminal?1:0);
      questEdit.objectives.splice(index,0,{id:ui.nextId(questEdit.objectives,'step_'),type:'kill',targetId:'',count:1});
      dirty();render();focusQuest('step-'+index);
    }),'add-step');
    add.disabled=questEdit.objectives.length>=100;goals.append(add);

    if(!terminal){
    finish=group('Завершение','finish');
    finish.append(selectLabel('NPC сдачи',select(refs.npcs,questEdit.turnInNpcId,v=>questEdit.turnInNpcId=v,{empty:'Тот же, что выдаёт'})));
    const dialogueFields=el('div',undefined,'npc-quest-fields');
    dialogueFields.append(paragraph('Реплика перед сдачей',questEdit.dialogs.ready,v=>questEdit.dialogs.ready=v),
      paragraph('Финальная реплика NPC',questEdit.dialogs.completed,v=>questEdit.dialogs.completed=v));
    finish.append(dialogueFields);
    }
    }else finish=first;
    if(finish){
    takeGroup(finish,'finishTakeItems',instant?'Забрать в диалоге':'Забрать в финале');
    const rewardGroup=el('div',undefined,'npc-quest-group');
    rewardGroup.append(el('h5',instant?'Выдать и завершить':'Награды'));finish.append(rewardGroup);
    if(!instant)rewardGroup.append(el('p','Золото выбирается как обычный предмет. Награды игрок увидит перед сдачей.','muted'));
    if(questEdit.rewards.gold || questEdit.rewards.xp){
      rewardGroup.append(el('p','Старые числовые награды: золото '+questEdit.rewards.gold+
        ', опыт '+questEdit.rewards.xp+'. Для активации удалите их, при необходимости добавьте Gold как предмет.','npc-quest-compat'),
        button('Убрать старые числовые награды',()=>{
          if(!confirm('Удалить старые числовые награды из этого черновика?'))return;
          questEdit.rewards.gold=0;questEdit.rewards.xp=0;dirty();render();focusQuest('add-reward');
        },'quiet-danger'));
    }
    itemRows(rewardGroup,questEdit.rewards.items,'reward','Награда',()=>{});
    rewardGroup.append(addRow(questEdit.rewards.items,'reward','Добавить предмет',()=>{}));
    }
    if(instant){
      const preview=el('div',undefined,'npc-quest-preview-flow');
      const section=group('Как увидит игрок','preview');
      section.append(preview);
      refreshInstantPreview=()=>instantPreview(preview,questEdit);
      refreshInstantPreview();
    }
    const footer=el('div',undefined,'npc-quest-actions npc-quest-footer');
    footer.append(button('Закрыть редактор',()=>{
      if(questDirty && !confirm('Отменить несохранённые изменения?'))return;
      const previous=questOriginal;
      questEdit=null;questOriginal=null;questEditRevision=null;questDirty=false;
      render();syncDirty();focusQuest(previous?'edit-'+previous:'create');
    }));
    const save=tag(el('button','Сохранить черновик','primary'),'save');save.type='submit';footer.append(save);
    form.append(footer);layout.append(form,list);syncApplyAvailability();
    form.onsubmit=async event=>{
      event.preventDefault();
      if(busy)return;
      if(instant && !support.instantAuthorTitle){
        tell('Текущий Host Agent не сохраняет отдельное название диалога. Изменения остались в редакторе.','error');return;
      }
      if(instant && !support.instantRewardDialogue || !support.startItems && questEdit.startItems?.length ||
          !support.multipleObtainItems && questEdit.objectives.some(step=>step.items)){
        tell('Текущий Host Agent не сохраняет этот формат. Изменения оставлены в редакторе.','error');return;
      }
      if(questEdit.objectives.some(step=>step.items && !step.items.length)){
        tell('Добавьте хотя бы один предмет в каждую цель «Получить предмет».','error');return;
      }
      if(questEdit.objectives.some(step=>step.type==='obtain') && !support.obtainObjective){
        tell('Текущий Host Agent не сохраняет цель «Получить предмет». Изменения оставлены в редакторе.','error');return;
      }
      if(!questEdit.objectives.length && !support.emptyObjectives){
        tell('Текущий Host Agent пока не сохраняет квест без промежуточных этапов. Черновик оставлен в редакторе.','error');return;
      }
      if(!support.questItemExchanges && (questEdit.startTakeItems?.length || questEdit.finishTakeItems?.length) ||
          !support.terminalTalk && terminal){
        tell('Обновите Host Agent: текущая версия не сохранит новый обмен или завершение.','error');return;
      }
      if(questEdit.objectives.some(step=>step.dialogText!==undefined && !support.middleDialogText ||
          step.itemActions!==undefined && !support.middleItemActions)){
        tell('Текущий Host Agent не сохраняет реплики или действия промежуточного диалога. Черновик оставлен в редакторе.','error');return;
      }
      setBusy(true);let savedSuccessfully=false;
      try{
        const draft={...questEdit,turnInNpcId:questEdit.turnInNpcId || questEdit.giverNpcId};
        if(instant){delete draft.title;draft.turnInNpcId=draft.giverNpcId;}
        const req={revision:questEditRevision,originalId:questOriginal,draft};
        if(support.runtimeInstantTitle)req.catalogRevision=questEditCatalogRevision;
        const saved=await post('draft/save',req);
        const retained=saved.drafts?.find(candidate=>candidate.id===draft.id);
        const sameRows=(expected=[],actual=[])=>actual.length===expected.length &&
          expected.every((item,n)=>actual[n].itemId===item.itemId&&actual[n].count===item.count);
        const concordant=retained?.completionMode===draft.completionMode &&
          (instant?(retained?.authorTitle||'')===(draft.authorTitle||'').trim() && !Object.hasOwn(retained||{},'title'):
            retained?.title===draft.title.trim()) &&
          retained?.dialogs.offer===draft.dialogs.offer && sameRows(draft.rewards.items,retained?.rewards.items) &&
          sameRows(draft.startItems,retained?.startItems) &&
          sameRows(draft.startTakeItems,retained?.startTakeItems) && sameRows(draft.finishTakeItems,retained?.finishTakeItems) &&
          retained?.objectives.length===draft.objectives.length && draft.objectives.every((step,i)=>{
          const current=retained.objectives[i];
          if(current.id!==step.id || current.type!==step.type || current.count!==step.count ||
              current.itemId!==step.itemId || current.targetId!==step.targetId || !sameRows(step.items,current.items) ||
              current.endsQuest!==step.endsQuest || step.dialogText!==undefined && current.dialogText!==step.dialogText)return false;
          return questActionKeys.every(key=>{
            const expected=step.itemActions?.[key] || [], actual=current.itemActions?.[key] || [];
            return actual.length===expected.length && expected.every((item,n)=>actual[n].itemId===item.itemId&&actual[n].count===item.count);
          });
        });
        if(!concordant)throw Error('Host Agent не подтвердил сохранение всех этапов и действий.');
        const changed=saved.updatedPresentation;
        if(changed){
          if(changed.id!==draft.id || typeof changed.title!=='string' || !Number.isInteger(saved.catalogRevision))
            throw Error('Host Agent не подтвердил название. Обновите страницу для проверки.');
          catalog={...catalog,revision:saved.catalogRevision,questPresentation:{...catalog.questPresentation,[draft.id]:{title:changed.title}}};
          get('revision').textContent='Ревизия '+saved.catalogRevision;
        }
        questDrafts={...questDrafts,...saved};questDirty=false;questEdit=null;questOriginal=null;questEditRevision=null;questEditCatalogRevision=null;
        savedSuccessfully=true;render();syncDirty();
        tell(changed?'Название обновлено в игровом каталоге. В Studio выполните Sync и запустите новую сессию.':'Черновик сохранён.');
      }catch(error){tell('Черновик не сохранён: '+error.message,'error');}
      finally{setBusy(false);focusQuest(savedSuccessfully?(instant?'create-dialogue':'create'):'save');}
    };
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
    picker.parentElement.hidden=active!=='roles';assignment.hidden=active==='quests';assignment.textContent=descriptions[active];
    flow.replaceChildren();flow.className=active==='shop'?'npc-shop-workspace':active==='quests'?'npc-quest-workspace':'npc-interaction-flow';
    if(!catalog)return;
    ({roles,dialogs,quests:()=>quests(false),routes:()=>quests(true),capabilities,shop:()=>shop.draw(flow)})[active]();
    if(!flow.children.length)flow.append(card('Нет записей','В сохранённом каталоге для этого раздела пока нет данных.'));
  }
  function activate(key,focus){
    active=key;tell('');render();if(key==='quests' && !questDrafts)loadDrafts();if(focus)tabs.find(t=>t.dataset.npcTab===key).focus();
  }
  tabs.forEach((t,index)=>{
    t.onclick=()=>activate(t.dataset.npcTab,false);
    t.onkeydown=e=>{
      const dest={ArrowRight:(index+1)%tabs.length,ArrowLeft:(index-1+tabs.length)%tabs.length,Home:0,End:tabs.length-1}[e.key];
      if(dest===undefined)return;e.preventDefault();activate(tabs[dest].dataset.npcTab,true);
    };
  });
  picker.onchange=()=>{
    if(!roleEditor.choose(()=>{previousRole=picker.value;render();},picker.value,previousRole))picker.value=previousRole;
  };
  get('reload').onclick=()=>refresh();
  const guard=e=>{if(shop.dirty() || questDirty || roleEditor.dirty()){e.preventDefault();e.returnValue='';}};
  window.addEventListener('beforeunload',guard);
  window.game1QuestDialogsLoad=()=>{
    if(matchMedia('(max-width: 1050px)').matches && root.getBoundingClientRect().top>innerHeight)
      root.scrollIntoView({block:'start'});
    return refresh();
  };
  render();
})();
