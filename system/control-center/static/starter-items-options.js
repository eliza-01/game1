/* Options owns only the initial session policy. Item identity stays in the catalog. */
(() => {
  const panel=document.getElementById('option-starter-items');
  if (!panel) return;
  const get=id=>document.getElementById('starter-items-'+id);
  const list=get('list'), dialog=get('picker'), search=get('search'), choicesNode=get('choices');
  const add=get('add'), save=get('save'), state=get('state'), mode=get('mode');
  const icon=window.Game1GameplayItemIcon;
  const make=(tag,label)=>{const node=document.createElement(tag); if (label!==undefined) node.textContent=label; return node;};
  const action=(label,fn)=>{const button=make('button',label); button.type='button'; button.onclick=fn; return button;};
  const int=(value)=>typeof value==='number' && Number.isInteger(value) && value>=1 && value<=2147483647;
  const wire=rows=>rows.map(row=>({itemId:row.itemId,quantity:row.quantity,...(row.equip?{equip:true}:{})}));
  const signature=rows=>JSON.stringify(wire(rows));
  let shown=false, art, choices=new Map(), slots=0, baseline, draft=[], saving=false, catalog, loading=false, roster=false, loaded=false;
  let selectIndex=-1, initiator;

  const ready=()=>loaded&&catalog?.available===true;
  function status() {
    let used=0, problem='';
    for (const row of draft) {
      const item=choices.get(row.itemId);
      if (!item) { problem='Недоступный предмет нужно заменить или удалить.'; continue; }
      if (!int(row.quantity)) { problem='Введите целое положительное количество.'; continue; }
      if (row.equip && !item.canEquip) problem='Проверьте модель и профиль экипируемого предмета или снимите флажок.';
      used+=Math.ceil(row.quantity/item.maxStack);
    }
    const changed=baseline!==signature(draft);
    state.textContent=(!loaded||loading)?'Загрузка…':(!ready() && draft.length>0)?'Игровой каталог недоступен.':problem||
      (!draft.length?'Набор пуст. При входе ничего не выдаётся.':''+used+' из '+slots+' ячеек');
    if (!problem && used>slots) state.textContent+=' · Не помещается';
    add.disabled=!ready()||loading||saving||draft.length>=slots||choices.size<=draft.length;
    save.disabled=!loaded||loading||saving||!changed||!!problem||used>slots||(!ready()&&draft.length>0);
    mode.textContent=loaded&&roster
      ? 'Character Creation включён. Набор сохранится, но сейчас не выдаётся: сохранённый профиль не владеет сессионной сумкой.'
      : (catalog&&!ready()?'Каталог предметов не загрузился. Сверните и снова откройте раздел.':'');
  }

  function iconFor(item) { return icon.sprite(panel,item?.iconKey,art); }
  function draw() {
    list.replaceChildren(...draft.map((row,index)=>{
      const item=choices.get(row.itemId);
      const entry=make('div'); entry.className='starter-item-row'; entry.setAttribute('role','listitem');
      const select=action('',()=>openPicker(index,select));
      select.className='starter-item-name'; select.disabled=!ready()||loading||saving;
      select.dataset.itemId=String(row.itemId);
      select.append(iconFor(item),make('span',item ? item.name : 'Недоступный предмет #'+row.itemId),make('small','#'+row.itemId));
      select.setAttribute('aria-label','Заменить предмет '+(item?.name||'#'+row.itemId));
      const qty=make('input'); qty.type='number'; qty.min='1'; qty.step='1';
      qty.inputMode='numeric'; qty.value=Number.isFinite(row.quantity)?String(row.quantity):'';
      qty.setAttribute('aria-label','Количество '+(item?.name||'#'+row.itemId));
      qty.setAttribute('aria-invalid',String(!int(row.quantity))); qty.disabled=saving;
      qty.oninput=()=>{row.quantity=qty.valueAsNumber;qty.setAttribute('aria-invalid',String(!int(row.quantity)));status();};
      const equip=make('label'), flag=make('input');
      flag.type='checkbox'; flag.checked=row.equip===true; flag.disabled=saving||(!item?.canEquip&&!flag.checked);
      flag.setAttribute('aria-label','Экипировать '+(item?.name||'#'+row.itemId));
      flag.onchange=()=>{
        for (const [otherIndex,other] of draft.entries()) if (index===otherIndex || flag.checked) other.equip=(index===otherIndex && flag.checked);
        for (const [i,label] of list.querySelectorAll('input[type=checkbox]').entries()) label.checked=draft[i].equip===true;
        status();
      };
      equip.className='starter-item-equip'; equip.append(flag,make('span','Экипировать'));
      if (!item?.canEquip) equip.title='Нужны оружие или инструмент с опубликованной моделью и профилем баланса';
      const remove=action('×',()=>{draft.splice(index,1);draw();add.focus();});
      remove.setAttribute('aria-label','Удалить '+(item?.name||'#'+row.itemId)); remove.disabled=saving;
      entry.append(select,qty,equip,remove);
      return entry;
    }));
    status();
  }

  function drawChoices() {
    const query=search.value.trim().toLocaleLowerCase().replace(/^#/,'');
    const used=new Set(draft.filter((_,i)=>i!==selectIndex).map(row=>row.itemId));
    const shown=[...choices.values()].filter(item=>!used.has(item.itemId) &&
      (!query || String(item.itemId).includes(query) || item.name.toLocaleLowerCase().includes(query)));
    choicesNode.replaceChildren(...shown.map(item=>{
      const button=action('',()=>{
        if (selectIndex<0) draft.push({itemId:item.itemId,quantity:1});
        else draft[selectIndex]={itemId:item.itemId,quantity:draft[selectIndex].quantity,equip:item.canEquip&&draft[selectIndex].equip};
        dialog.close();
        draw();
      });
      button.className='starter-item-choice';
      button.dataset.itemId=String(item.itemId);
      button.append(iconFor(item),make('span',item.name),make('small','#'+item.itemId));
      return button;
    }));
    if (!shown.length) choicesNode.append(make('p','Ничего не найдено.'));
  }

  function openPicker(index,button) {
    if (!ready()||loading||saving) return;
    selectIndex=index;
    initiator=button;
    search.value='';
    drawChoices();
    dialog.showModal();
    search.focus();
  }

  function loadArt() {
    if (shown) return;
    shown=true;
    icon.library().then(value=>{
      art=value;
      // Preserve current edits while artwork loads.
      for (const node of panel.querySelectorAll('.starter-item-name, .starter-item-choice')) {
        const id=Number(node.dataset.itemId);
        node.firstChild.replaceWith(iconFor(choices.get(id)));
      }
    }).catch(()=>{shown=false;});
  }
  dialog.onclose=()=>{
    if (initiator?.isConnected) initiator.focus();
    else (list.children[selectIndex]?.querySelector('button')||add).focus();
  };
  search.oninput=drawChoices;
  function loadChoices() {
    if (loading) return;
    loading=true;
    status();
    request('/api/options/starter-items',{cache:'no-store'}).then(view=>{
      catalog=view;
      slots=view.slots||0;
      choices=new Map((view.items||[]).map(row=>[row.itemId,row]));
    }).catch(()=>{catalog={available:false};slots=0;choices.clear();}).finally(()=>{
      loading=false;
      draw();
    });
  }
  panel.addEventListener('toggle',()=>{if (panel.open) {loadArt();loadChoices();}});
  add.onclick=()=>openPicker(-1,add);
  save.onclick=()=>{
    if (!save.disabled) game1OptionsSave({starterItems:wire(draft),starterItemsExpected:JSON.parse(baseline)},'Стартовый набор сохранён');
  };

  window.game1StarterItemsRender=(data,isSaving)=>{
    loaded=Array.isArray(data?.starterItems);
    roster=data?.characterCreation?.enabled===true;
    saving=isSaving===true;
    const next=signature(loaded?data.starterItems:[]);
    if (next!==baseline) { baseline=next;draft=loaded?wire(data.starterItems):[]; }
    if (panel.open&&loaded) {loadArt();if (!catalog) loadChoices();}
    draw();
  };
})();
