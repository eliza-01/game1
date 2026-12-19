/* Options: the author's explicit settings are independent from Character Creation. */
(() => {
  const panel=document.getElementById('option-start-plot');
  if(!panel)return;
  const get=id=>document.getElementById('option-start-plot-'+id);
  const selection=get('enabled'),debug=get('debug'),house=get('house'),preferred=get('preferred');
  const help=get('preferred-help'),houseHelp=get('house-help'),state=get('state'),save=get('save');
  let ready=false,saving=false,choices={},pendingPreferred=0,pendingHouse='',savedHouse='';
  const plotLabel=index=>'Участок '+String(index).padStart(2,'0');
  function show(){
    const available=choices.houses||[];
    const model=available.find(row=>row.slug===pendingHouse);
    house.replaceChildren(...available.map(row=>new Option(
      row.level?'Дом · ур. '+row.level+(row.variant?' · вариант '+row.variant:'')+' · '+row.slug:row.slug,row.slug)));
    if(pendingHouse&&!model){
      const option=new Option(pendingHouse+' · недоступен',pendingHouse);
      option.disabled=true;house.append(option);
    }
    house.value=pendingHouse;
    house.disabled=!ready||saving||!debug.checked||!available.length;
    houseHelp.textContent=(!debug.checked
      ? 'Выбранный дом сохранится. В Studio будет обычное начало без тестового дома.'
      : !model ? 'Для этого дома нет доступной модели или подходящих участков. В Studio будет обычное начало.'
      : 'Тестовый дом используется только в Studio, когда включён выбор участка. Синхронизируйте модели Real Estate при необходимости.')+
      ' В опубликованной игре эта настройка ничего не меняет.';
    const candidates=debug.checked?(model?.plots||[]):(choices.starter||[]);
    preferred.replaceChildren(new Option('Авто · обычный порядок','0'),
      ...candidates.map(index=>new Option(plotLabel(index),String(index))));
    const stale=pendingPreferred!==0 && !candidates.includes(pendingPreferred);
    if(stale){
      const option=new Option(plotLabel(pendingPreferred)+' · недоступен',String(pendingPreferred));
      option.disabled=true;preferred.append(option);
    }
    preferred.value=String(pendingPreferred);
    const changedHouseConflict=debug.checked && pendingHouse!==savedHouse && stale;
    preferred.disabled=!ready||saving||(!selection.checked&&!changedHouseConflict)||!candidates.length;
    save.disabled=!ready||saving||changedHouseConflict;
    help.textContent=changedHouseConflict
      ? 'Этот участок не подходит выбранному дому. Выберите другой участок или «Авто», чтобы сохранить.'
      : !selection.checked
      ? 'Выбор участка выключен. Предпочтение сохранится, но не будет применяться.'
      : (stale?'Этот участок несовместим с текущим режимом. ':
        !candidates.length?'Нет участков с подходящей привязкой Real Estate. ':'')+
        'В Studio этот участок открывается первым, если свободен. Это только предпросмотр: участок не резервируется и игрок не телепортируется.';
  }
  window.game1StartPlotOptionsRender=(data,isSaving)=>{
    const settings=data?.startPlot;
    ready=Boolean(settings&&Array.isArray(data.startPlotChoices?.houses));saving=isSaving===true;
    choices=data?.startPlotChoices||{};
    selection.checked=ready?settings.selectionEnabled===true:data?.characterCreation?.enabled===true;
    debug.checked=ready?settings.debugEnabled===true:true;
    pendingPreferred=ready?(settings.debugPlotIndex??0):0;
    savedHouse=pendingHouse=ready?(settings.debugHouseSlug??''):'';
    selection.disabled=debug.disabled=!ready||saving;
    show();
    state.textContent=!ready?'Для выбора дома нужен обновлённый Host Agent.':
      data.startPlotInherited?'До первого сохранения выбор участка следует настройке Character Creation. После сохранения он независим.':
      'Выбор участка настроен отдельно от Character Creation. Изменения вступят в силу в новой сессии после Sync.';
  };
  selection.onchange=debug.onchange=show;
  house.onchange=()=>{pendingHouse=house.value;show();};
  preferred.onchange=()=>{pendingPreferred=Number(preferred.value);show();};
  save.onclick=()=>{
    if(!ready||saving||save.disabled)return;
    game1OptionsSave({startPlot:{selectionEnabled:selection.checked,debugEnabled:debug.checked,
      debugHouseSlug:pendingHouse,debugPlotIndex:pendingPreferred}},'Start Plot сохранён · Sync и новая сессия');
  };
})();
