/* Fish species and their canonical item links; mounted only in Database/Main. */
(() => {
  const title=s=>s[0].toUpperCase()+s.slice(1);
  const el=(tag,text)=>{const node=document.createElement(tag);if(text!=null)node.textContent=text;return node;};
  window.game1RenderFish=async (host,applySearch)=>{
    const panel=el('section'),toolbar=el('div'),select=el('select'),status=el('p'),table=el('table'),head=el('thead'),body=el('tbody'),header=el('tr');
    toolbar.className='items-toolbar';select.setAttribute('aria-label','Filter fish rarity');
    select.append(new Option('All rarities',''));status.setAttribute('role','status');
    toolbar.append(select,status);panel.append(toolbar);
    for(const text of ['Species ID','Item ID','EN','RU','Rarity','Model','Actions'])header.append(el('th',text));
    head.append(header);table.append(head,body);panel.append(table);host.append(panel);
    status.textContent='Loading…';
    try{
      const [species,items]=await Promise.all([request('/api/fish-species'),request('/api/items')]);
      if(!panel.isConnected)return;
      const bySlug=new Map(items.items.map(row=>[row.slug,row]));
      const tiers=[...new Set(species.species.map(row=>row.rarity))];
      select.append(...tiers.map(t=>new Option(title(t),t)));
      function render(){
        const rows=species.species.filter(row=>!select.value||row.rarity===select.value);
        body.replaceChildren();
        for(const row of rows){
          const tr=el('tr');tr.dataset.rarityTier=row.rarity;tr.dataset.identity=row.id;
          const item=bySlug.get(row.id);
          for(const value of [row.id,item?String(item.id):'Unregistered',row.name['en-us'],row.name['ru-ru'],title(row.rarity),'Stub · Part'])tr.append(el('td',value));
          tr.cells[4].style.cssText='color:var(--tier);font-weight:600';
          const swatch=el('span');swatch.style.cssText='display:inline-block;width:22px;height:12px;background:var(--tier);border-radius:2px;margin-right:8px;vertical-align:middle';
          tr.cells[5].prepend(swatch);
          const action=el('td'),button=el('button','Item');button.type='button';button.disabled=!item||item.retired;
          button.onclick=()=>window.game1ItemsOpen(item.id);action.append(button);tr.append(action);body.append(tr);
        }
        status.textContent=rows.length+' / '+species.species.length+' species';
        applySearch();
      }
      select.onchange=render;render();
    }catch(error){if(panel.isConnected)status.textContent=error.message;}
  };
})();
