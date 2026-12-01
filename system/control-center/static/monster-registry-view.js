/* Stable, view-only registry sorting and search, independent of authoring state. */
(() => {
  const collator = new Intl.Collator(undefined, {numeric:true, sensitivity:'base'});
  let sortKey = 'name', descending = false;
  function entries(models, speciesList) {
    const bySlug = new Map(models.map(row => [row.slug,row])), used = new Set(), result = [];
    for (const species of speciesList) {
      const groups = new Map();
      for (const level of species.levels) {
        const slug = bySlug.has(level.modelSlug) ? level.modelSlug : '';
        if (!groups.has(slug)) groups.set(slug, []);
        groups.get(slug).push(level);
      }
      for (const [slug, levels] of groups) {
        if (slug) used.add(slug);
        result.push({species:{...species,levels},row:bySlug.get(slug)||null});
      }
    }
    for (const row of models) if (!used.has(row.slug)) result.push({species:null,row});
    return result;
  }
  function name(entry) { return entry.species?.nameEn || entry.row?.name_en || entry.species?.key || entry.row?.slug || ''; }
  function key(entry, column) {
    const row=entry.row, levels=entry.species?.levels||[];
    if (column==='hp') return levels.length ? Math.min(...levels.map(l=>l.hp)) : row?.stats?.MaxHP;
    if (column==='skeleton') return row?.bone_count;
    if (column==='assets') return row?.model_asset_id;
    if (column==='status') return row?.status || 'UNREGISTERED';
    return name(entry);
  }
  function rows(source, query='', column=sortKey, desc=descending) {
    const q=query.trim().toLocaleLowerCase();
    return source.filter(entry=>!q || [name(entry),entry.species?.nameRu,entry.row?.name_ru,entry.row?.slug,
      entry.row?.status||'UNREGISTERED',entry.row?.model_asset_id,JSON.stringify(entry.row?.stats||{}),
      JSON.stringify(entry.row?.behavior||{}),JSON.stringify(entry.species?.levels||[])].join(' ').toLocaleLowerCase().includes(q))
      .sort((a,b)=>{
        const x=key(a,column),y=key(b,column);
        if ((x==null||x==='')!==(y==null||y==='')) return x==null||x===''?1:-1;
        const cmp=typeof x==='number'&&typeof y==='number'?x-y:collator.compare(String(x??''),String(y??''));
        return (desc?-cmp:cmp)||collator.compare(name(a),name(b))||collator.compare(a.row?.slug||'',b.row?.slug||'');
      });
  }
  function bind(refresh) {
    const search=document.getElementById('monster-registry-search');
    if (search) search.oninput=refresh;
    for (const button of document.querySelectorAll('#monster-registry-table [data-sort]')) {
      button.onclick=()=>{const key=button.dataset.sort;descending=sortKey===key?!descending:false;sortKey=key;refresh()};
    }
  }
  function decorate() {
    for (const button of document.querySelectorAll('#monster-registry-table [data-sort]')) {
      const active=button.dataset.sort===sortKey;
      button.textContent=button.dataset.label+(active?(descending?' ↓':' ↑'):'');
      button.closest('th').setAttribute('aria-sort',active?(descending?'descending':'ascending'):'none');
    }
  }
  window.game1MonsterRegistryView={entries,rows,bind,decorate};
})();
