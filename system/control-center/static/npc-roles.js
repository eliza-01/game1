
(() => {
  const {el, button, label, post, text:translate} = window.Game1NpcUi;
  const labels = [['nameEn','Имя · EN'], ['nameRu','Имя · RU'], ['titleEn','Титул · EN'], ['titleRu','Титул · RU']];
  const read = (catalog, key, locale) => catalog.texts?.[key]?.translations?.[locale] || '';
  const localeOf = field => field.endsWith('En') ? 'en-us' : 'ru-ru';
  const keyOf = field => field.startsWith('name') ? 'nameKey' : 'titleKey';
  const n = new Intl.NumberFormat('ru', {maximumFractionDigits: 1});
  const roleTitle = (catalog, role) => {
    const name=translate(catalog, role.nameKey);
    return role.titleKey ? name + ' · ' + translate(catalog, role.titleKey) : name;
  };
  const placementLabel = (catalog,row) => {
    const name=row.nameOverride || (row.assetNameKey && translate(catalog,row.assetNameKey)) || row.assetSlug || row.spawnId;
    const pos=['x','y','z'].map(axis=>row.position?.[axis]);
    return [name, row.mapKey, pos.every(Number.isFinite) ? pos.map(v=>n.format(v)).join(' / ') : '',
      '#' + row.spawnId.slice(6,14), row.enabled ? '' : 'отключён'].filter(Boolean).join(' · ');
  };
  function workspace({catalog, render, complete, tell, setBusy, dirtyChanged}) {
    let draft=null;
    const keep=(id,data) => {
      const row=data.roles?.[id] || {};
      draft={id,revision:data.revision,dirty:false,fields:Object.fromEntries(labels.map(([field])=>
        [field,read(data,row[keyOf(field)],localeOf(field))]))};
    };
    const clear=()=>{draft=null;dirtyChanged();};
    function draw(flow,id) {
      const data=catalog(), selected=data.roles?.[id];
      const create=button('Создать роль +',()=>{keep(null,catalog());render();flow.querySelector('input')?.focus();},'primary');
      const grid=el('div',undefined,'npc-role-workspace');
      const header=el('div',undefined,'npc-role-heading');
      const caption=el('strong',selected ? 'Роль: '+ roleTitle(data,selected) : 'Роли NPC');
      header.append(caption,create);
      grid.append(header);
      if(draft || selected){
        if(!draft || (!draft.dirty && draft.id!==null && (draft.id!==id || draft.revision!==data.revision)))
          keep(id,data);
        const editing=draft;
        const form=el('form',undefined,'npc-role-form');
        const title=el('h3',editing.id ? 'Имя и титул' : 'Новая роль');
        const fields=el('div',undefined,'npc-role-fields');
        for(const [field,name] of labels){
          const input=el('input'); input.type='text'; input.maxLength=80; input.value=editing.fields[field];
          input.required=field==='nameEn';
          input.oninput=()=>{editing.fields[field]=input.value;editing.dirty=true;dirtyChanged();};
          fields.append(label(name,input));
        }
        const controls=el('div',undefined,'npc-role-controls');
        const save=el('button',editing.id ? 'Сохранить роль' : 'Создать','primary');save.type='submit';
        controls.append(save);
        if(!editing.id || editing.dirty){
          controls.append(button('Отмена',()=>{clear();render();}));
        } else {
          const cancel=button('Сбросить правки',()=>{clear();render();}); controls.append(cancel);
        }
        form.append(title,fields,el('small','Если перевода нет, игра покажет EN. Титул можно оставить пустым.','muted'),controls);
        form.onsubmit=async ev=>{
          ev.preventDefault();setBusy(true);tell('Сохраняю роль…');
          try{
            const next=await post('roles/save',{revision:editing.revision,roleId:editing.id,...editing.fields});
            clear();complete(next,next.savedRoleId,'Роль сохранена.');
          }catch(error){tell(error.message,'error');}
          finally{setBusy(false);}
        };
        grid.append(form);
      }
      const section=el('section',undefined,'npc-role-placements');
      section.append(el('h3','Уже размещённые NPC'),
        el('p','Назначение меняет только имя и титул. Диалоги, квесты и магазины остаются как были.','muted'));
      if(!data.rolePlacements?.length)section.append(el('p','Нет размещённых NPC.','muted'));
      const roleOptions=Object.entries(data.roles || {}).sort(([,a],[,b])=>roleTitle(data,a).localeCompare(roleTitle(data,b),'ru'));
      for(const row of data.rolePlacements || []){
        const line=el('div',undefined,'npc-role-placement');
        const name=placementLabel(data,row), info=el('span',name,'npc-role-placement-name');
        info.title=name;
        const choice=el('select');choice.setAttribute('aria-label','Роль для '+name);
        choice.append(new Option('Без роли',''));
        for(const [roleId,role] of roleOptions)choice.append(new Option(roleTitle(data,role),roleId));
        choice.value=row.roleId || '';
        const assign=button('Применить',async()=>{
          setBusy(true);tell('Назначаю роль…');
          try{
            const next=await post('roles/assign',{revision:data.revision,spawnId:row.spawnId,
              spawnRevision:row.revision,roleId:choice.value || null});
            complete(next,id,choice.value ? 'Роль назначена.' : 'Роль снята.');
          }catch(error){tell(error.message,'error');}
          finally{setBusy(false);}
        });
        assign.disabled=true;choice.disabled=!roleOptions.length;
        assign.setAttribute('aria-label','Применить роль для '+name);
        choice.onchange=()=>{assign.disabled=choice.value===(row.roleId || '');};
        line.dataset.spawnId=row.spawnId;
        line.append(info,choice,assign);section.append(line);
      }
      grid.append(section);flow.append(grid);
    }
    function choose(action, selectedId, previousId) {
      if(draft?.dirty && selectedId!==previousId && !confirm('Отменить несохранённые правки роли?'))return false;
      clear();
      action();
      return true;
    }
    return {draw,choose,dirty:()=>Boolean(draft?.dirty)};
  }
  window.Game1NpcUi.rolesWorkspace=workspace;
})();
