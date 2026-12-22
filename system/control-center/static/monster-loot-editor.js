(() => {
 const el=(t,s)=>{let n=document.createElement(t);if(s!==undefined)n.textContent=s;return n};
 let items,art;
 async function catalog(){const [data,images]=await Promise.all([request('/api/items'),window.Game1GameplayItemIcon.library().catch(()=>null)]);if(!Array.isArray(data.items))throw Error('Item catalog unavailable');items=data.items.filter(x=>x.retired!==true&&(x.slug!=='gold'||(x.id===61&&x.kind==='currency'&&x.subtype==='stack'))&&!(x.kind==='currency'&&x.subtype==='wallet'));art=images}
 function icon(owner,item){return window.Game1GameplayItemIcon.sprite(owner,item?.iconKey,art,24)}
 window.game1LootOpen=async(row,balance,changed)=>{
 if(document.querySelector('dialog.monster-loot-dialog'))return;const dialog=el('dialog');dialog.className='monster-loot-dialog';
 const title=el('h3','Loot · '+(row.nameEn||row.id)+' · '+row.id),note=el('p','Apply to the shared Database draft, then use Save. XP is separate. Gold is configured like any other item. Loot applies to the base monster profile.');
 const status=el('p','Loading catalog...'),list=el('div'),select=el('select'),add=el('button','Add item'),cancel=el('button','Cancel'),apply=el('button','Apply to draft');
 for(const b of [add,cancel,apply])b.type='button';select.setAttribute('aria-label','Item');add.disabled=apply.disabled=true;
 const bar=el('div');bar.className='monster-loot-actions';bar.append(cancel,apply);
 const pick=el('div');pick.className='monster-loot-pick';pick.append(select,add);
 dialog.append(title,note,status,list,pick,bar);document.body.append(dialog);dialog.showModal();
 const draft=(balance.monsterLoot?.[row.id]||[]).map(x=>({...x})),before=JSON.stringify(draft);
 const close=()=>{dialog.close();dialog.remove()};cancel.onclick=close;dialog.oncancel=e=>{e.preventDefault();close()};
 function validate(){let msg='',seen=new Set();for(const x of draft){if(!items.find(i=>i.id===x.itemId))msg='Remove unavailable items.';else if(seen.has(x.itemId))msg='Duplicate item.';else if(!Number.isInteger(x.min)||x.min<1||x.min>9999||!Number.isInteger(x.max)||x.max<x.min||x.max>9999)msg='Quantities must be whole numbers: 1–9999, max ≥ min.';else if(typeof x.chancePct!=='number'||!Number.isFinite(x.chancePct)||x.chancePct<0||x.chancePct>100)msg='Chance must be 0–100%.';seen.add(x.itemId)}status.textContent=msg||(!draft.length?'No items configured.':'');apply.disabled=!!msg||before===JSON.stringify(draft)}
 function draw(){
  const used=new Set(draft.map(x=>x.itemId));select.replaceChildren(...items.filter(i=>!used.has(i.id)).map(i=>{let o=el('option',i.name+' · #'+i.id);o.value=i.id;return o}));add.disabled=!select.options.length;list.replaceChildren();
  draft.forEach((x,index)=>{const item=items.find(i=>i.id===x.itemId),line=el('div');line.className='monster-loot-row';const label=el('span',item?.name||('Unavailable #'+x.itemId));label.className='monster-loot-name';if(item)label.prepend(icon(dialog,item));line.append(label);
  for(const [key,name,min,max,step] of [['min','Min',1,9999,1],['max','Max',1,9999,1],['chancePct','Chance %',0,100,'any']]){const wrap=el('label',name),input=el('input');input.type='number';input.min=min;input.max=max;input.step=step;input.value=x[key]??'';input.setAttribute('aria-label',name+' '+(item?.name||x.itemId));input.oninput=()=>{x[key]=input.value===''?null:Number(input.value);validate()};wrap.append(input);line.append(wrap)}
  const del=el('button','×');del.type='button';del.setAttribute('aria-label','Remove '+(item?.name||x.itemId));del.onclick=()=>{draft.splice(index,1);draw()};line.append(del);list.append(line)});validate()
 }
 add.onclick=()=>{let id=Number(select.value);if(items.some(i=>i.id===id)&&!draft.some(x=>x.itemId===id)){draft.push({itemId:id,min:1,max:1,chancePct:100});draw()}};
 apply.onclick=()=>{if(!apply.disabled){balance.monsterLoot ||= {};if(draft.length)balance.monsterLoot[row.id]=draft.map(x=>({...x}));else delete balance.monsterLoot[row.id];changed();close()}};
 try{await catalog();if(dialog.isConnected)draw()}catch(e){if(dialog.isConnected)status.textContent=e.message}
 };
 let comparisonGeneration=0;
 window.game1LootComparison=async(container,balance,changed,search)=>{
  const generation=++comparisonGeneration;const current=()=>container.isConnected&&container.dataset.tab==='lootTables'&&generation===comparisonGeneration;
  container.replaceChildren(el('p','Loading catalog...'));try{await catalog()}catch(e){if(current())container.replaceChildren(el('p',e.message));return}
  if(!current())return;container.replaceChildren();
  const table=el('table'),head=el('thead'),hr=el('tr'),body=el('tbody');['Loot','Level','Monster','Items · chance · quantity'].forEach(x=>hr.append(el('th',x)));head.append(hr);table.append(head,body);container.append(table);
  for(const row of [...balance.monsters].sort((a,b)=>a.level-b.level||a.id.localeCompare(b.id))){const tr=el('tr');tr.dataset.identity=row.id;const td=el('td'),button=el('button');button.type='button';button.className='monster-loot-button';const image=el('img');image.src='section-icons/ios/png/1f381.png';image.alt='';image.onerror=()=>{image.remove();button.textContent='🎁'};button.append(image);button.title='Edit loot '+row.id;button.onclick=()=>window.game1LootOpen(row,balance,changed);td.append(button);tr.append(td,el('td',String(row.level)),el('td',(row.nameEn||row.id)+' · '+row.type));const drops=el('td'),wrap=el('div');wrap.className='monster-loot-blocks';for(const drop of balance.monsterLoot?.[row.id]||[]){const item=items.find(i=>i.id===drop.itemId),block=el('span',(item?.name||'#'+drop.itemId)+' · '+drop.chancePct+'% · '+drop.min+'–'+drop.max);block.className='monster-loot-block';if(item)block.prepend(icon(container,item));wrap.append(block)}if(!wrap.childNodes.length)wrap.textContent='—';drops.append(wrap);tr.append(drops);body.append(tr)}
  window.game1DatabaseTable.attach(body,'lootTables',['loot','level','name','items']);search();
 };
})();