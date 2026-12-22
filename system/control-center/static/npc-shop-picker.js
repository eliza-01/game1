(() => {
  const ui = window.Game1NpcUi;
  const {el, label, button, chosen} = ui;
  const catalogs = new WeakMap();
  let artRequest;
  const extraItems = catalog => {
    if (!catalogs.has(catalog)) {
      const feed = {rows: [], pending: true};
      feed.ready = request('/api/items', {cache:'no-store'}).then(data => {
        feed.rows = Array.isArray(data.items) ? data.items : [];
      }).catch(() => { feed.failed = true; }).finally(() => { feed.pending = false; });
      catalogs.set(catalog, feed);
    }
    return catalogs.get(catalog);
  };
  // The full library applies custom assignments. Older Host Agents can reject
  // its newly registered consumers while the canonical atlas endpoints still work.
  async function legacyArt() {
    const standard=request('/api/interface-icons/gameplay').catch(()=>null);
    const itemData=request('/api/texture-atlases?search=interface_items').then(({families})=>{
      const itemFamilies=families.filter(row=>row.baseKey==='interface_items')
        .sort((a,b)=>Number(b.version)-Number(a.version));
      const filename=itemFamilies.flatMap(row=>row.variants)
        .find(row=>row.current && !row.retired)?.filename;
      if (!/^interface_items_\d+_\d+x\d+_atlas\.png$/.test(filename || '')) return null;
      return request('/api/interface-icons/gameplay?atlas='+encodeURIComponent(filename.slice(0,-4)));
    }).catch(()=>null);
    const [base,items]=await Promise.all([standard,itemData]);
    const entry=data=>data?.atlas?.image && data.preview
      ? {name:data.atlas.image,atlas:data.atlas,preview:data.preview} : null;
    const standardAtlas=entry(base), itemAtlas=entry(items);
    const atlases=[standardAtlas,itemAtlas].filter(Boolean);
    const assignments=Object.fromEntries(Object.keys(itemAtlas?.atlas?.sprites || {})
      .filter(name=>name.startsWith('item.'))
      .map(name=>[name.slice(5),{atlas:itemAtlas.name,sprite:name}]));
    if (standardAtlas?.atlas.sprites?.['badge.coins'])
      assignments.Coins={atlas:standardAtlas.name,sprite:'badge.coins'};
    return atlases.length ? {atlases,assignments} : null;
  }

  const assets = () => artRequest ||= window.Game1GameplayItemIcon.library().catch(legacyArt).then(art=>{
    if (!art) artRequest=null;
    return art;
  });

  function recipeEntries(publication, rows) {
    const metadata = new Map(rows.map(row => [row.slug,row]));
    const all = new Map((publication?.items || []).map(row => {
      const item = metadata.get(row.slug);
      return [row.slug,{...row, kind:row.kind || item?.kind, iconKey:row.iconKey ?? item?.iconKey, registered:true}];
    }));
    for (const row of rows) {
      if (!all.has(row.slug) && !row.retired && row.draftRevision != null &&
          ['material','tool','weapon','currency'].includes(row.kind)) {
        all.set(row.slug,{...row,registered:false,pending:true});
      }
    }
    return all;
  }

  function sprite(owner,key,library,size=34) {
    return window.Game1GameplayItemIcon.sprite(owner,key,library,size,'npc-recipe-icon');
  }

  function matchesGroup(item, group) {
    if (group==='tools') return item.kind==='tool' || item.kind==='weapon';
    return item.kind==='material' || item.kind==='currency';
  }

  function openPicker({editor, initiator, ingredient, selected, excluded, entries, artwork, choose}) {
    const modal=el('dialog',undefined,'npc-item-picker');
    const title=el('h3',ingredient?'Выбор ингредиента':'Выбор результата');
    const close=button('Закрыть',()=>modal.close());
    const header=el('header'); header.append(title,close); modal.append(header);
    modal.setAttribute('aria-label',title.textContent);
    const groups=[['resources','Предметы'],['tools','Экипировка']];
    const current=entries().get(selected);
    let active=groups.find(([group])=>current && matchesGroup(current,group))?.[0]
      || (ingredient?'resources':groups.some(([group])=>[...entries().values()].some(item=>matchesGroup(item,group))&&group==='tools')?'tools':'resources');
    const tabs=el('nav',undefined,'npc-interaction-tabs');
    tabs.setAttribute('aria-label','Тип предмета');
    const search=el('input'); search.type='search'; search.placeholder='Название или ID';
    const note=el('p',undefined,'muted');
    const tiles=el('div',undefined,'npc-item-tiles');
    tiles.setAttribute('aria-label','Предметы');
    function draw() {
      const query=search.value.trim().toLowerCase();
      for (const [k,b] of buttons) chosen(b,k===active);
      tiles.replaceChildren();
      note.textContent=active==='tools' && ingredient
        ? 'Для оплаты нужен свободный, не экипированный экземпляр.'
        : '';
    const shown=[...entries().values()].filter(item=>matchesGroup(item,active) &&
        (!query || ((item.name || '')+' '+item.slug+' '+(item.id ?? '')).toLowerCase().includes(query)));
      for (const item of shown) {
        const used=excluded?.has(item.slug);
        const allowed=!used;
        const tile=button('',()=>{
          if (!allowed) return;
          modal.close(); choose(item.slug);
        },'npc-item-tile');
        tile.append(sprite(editor,item.iconKey,artwork()),el('b',item.name || item.slug),el('small',item.pending?'№'+item.id+' · Черновик':item.slug));
        if (used) tile.append(el('small','Уже добавлен'));
        tile.disabled=!allowed; tile.dataset.itemSlug=item.slug;
        chosen(tile,item.slug===selected);
        tiles.append(tile);
      }
      if (!shown.length) tiles.append(el('p',query?'Ничего не найдено':'Нет доступных позиций.','muted'));
    }
    const buttons=new Map(groups.map(([key,name])=>{
      const b=button(name,()=>{active=key;draw();});
      tabs.append(b); return [key,b];
    }));
    search.oninput=draw;
    modal.addEventListener('close',()=>{
      modal.remove();
      if(initiator.isConnected) initiator.focus({preventScroll:true});
    },{once:true});
    modal.append(tabs,label('Поиск предметов',search),note,tiles);
    editor.append(modal);
    modal.showModal();
    draw();
    (buttons.get(active)||close).focus();
    return ()=>{if(modal.open)draw();};
  }

  Object.assign(ui,{recipeEntries,recipeExtraItems:extraItems,recipeAssets:assets,recipeSprite:sprite,openRecipePicker:openPicker});
})();
