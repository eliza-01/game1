/* Database view preferences. Reorder existing DOM cells/rows, never the saved draft. */
(() => {
  const collator = new Intl.Collator(undefined, {numeric:true, sensitivity:'base'});
  const empty = v => v == null || v === '' || v === '—';
  function compare(a,b,descending){
    if(empty(a)||empty(b))return empty(a)===empty(b)?0:empty(a)?1:-1;
    const n=typeof a==='number'&&typeof b==='number'?a-b:
      typeof a==='boolean'&&typeof b==='boolean'?Number(a)-Number(b):collator.compare(String(a),String(b));
    return descending?-n:n;
  }
  function value(cell){
    if(cell.dataset.sortValue!==undefined){const v=cell.dataset.sortValue;return v!==''&&Number.isFinite(Number(v))?Number(v):v;}
    const input=cell.querySelector('input:not([hidden]),select:not([hidden])');
    if(input){
      if(input.type==='checkbox')return input.checked;
      if(input.type==='number')return input.value===''||!Number.isFinite(input.valueAsNumber)?null:input.valueAsNumber;
      if(input.tagName==='SELECT')return input.selectedOptions[0]?.textContent??'';
      return input.value;
    }
    const text=cell.textContent.trim();
    return text!==''&&Number.isFinite(Number(text))?Number(text):text;
  }
  function attach(body,scope,keys){
    const table=body.parentElement,header=table.tHead.rows[0];
    const columns=Array.from(header.cells), originalRows=Array.from(body.rows);
    if(keys.length!==columns.length||new Set(keys).size!==keys.length||originalRows.some(r=>r.cells.length!==keys.length))throw Error('Database table column mismatch: '+scope);
    const storageKey=`game1.database.${scope}.columns.v1`;
    let pref={};try{pref=JSON.parse(localStorage.getItem(storageKey)||'{}')||{}}catch(_){}
    const movable=keys.filter(k=>k!=='actions');
    let order=[...new Set((Array.isArray(pref.order)?pref.order:[]).filter(k=>movable.includes(k)))];
    order.push(...movable.filter(k=>!order.includes(k)));
    let sortKey=movable.includes(pref.sortKey)?pref.sortKey:null, descending=pref.descending===true;
    const persist=()=>{try{localStorage.setItem(storageKey,JSON.stringify({order,sortKey,descending}))}catch(_){}};
    const headers=new Map(keys.map((k,i)=>[k,columns[i]]));
    const cells=new Map(originalRows.map(row=>[row,new Map(keys.map((k,i)=>[k,row.cells[i]]))]));
    const buttons=new Map();let dragging=null;
    const clear=()=>{delete table.dataset.columnDragging;for(const th of columns)th.classList.remove('db-col-before','db-col-after','db-col-dragging')};
    function applyOrder(){
      const layout=[...order,...keys.filter(k=>!movable.includes(k))];
      const reorder=(parent,lookup)=>{for(const [i,key] of layout.entries()){const child=lookup.get(key);if(parent.children[i]!==child)parent.insertBefore(child,parent.children[i]||null)}};
      reorder(header,headers);for(const row of originalRows)reorder(row,cells.get(row));
    }
    function applySort(){
      const rows=originalRows.map((row,i)=>({row,i,v:sortKey?value(cells.get(row).get(sortKey)):null}));
      if(sortKey)rows.sort((a,b)=>compare(a.v,b.v,descending)||a.i-b.i);
      for(const [i,{row}] of rows.entries())if(body.children[i]!==row)body.insertBefore(row,body.children[i]||null);
      for(const [key,{button,label}] of buttons){headers.get(key).setAttribute('aria-sort',sortKey===key?(descending?'descending':'ascending'):'none');button.textContent=label+(sortKey===key?(descending?' ↓':' ↑'):'')}
    }
    function move(from,to,after){
      if(from===to||!order.includes(from)||!order.includes(to))return;
      order=order.filter(k=>k!==from);order.splice(order.indexOf(to)+(after?1:0),0,from);persist();applyOrder();
    }
    for(const key of movable){
      const th=headers.get(key),label=th.textContent;th.dataset.column=key;th.textContent='';
      const wrap=document.createElement('div');wrap.className='db-col-header';
      const grip=document.createElement('button');grip.type='button';grip.className='db-col-grip';grip.textContent='⠿';grip.draggable=true;grip.title='Drag column · Alt + ←/→ to move';grip.setAttribute('aria-label',`Move ${label} column`);
      grip.addEventListener('dragstart',e=>{dragging=key;table.dataset.columnDragging='true';th.classList.add('db-col-dragging');e.dataTransfer.effectAllowed='move';e.dataTransfer.setData('text/plain',key)});
      grip.addEventListener('dragend',()=>{dragging=null;clear()});
      grip.addEventListener('keydown',e=>{if(!e.altKey||!['ArrowLeft','ArrowRight'].includes(e.key))return;e.preventDefault();const right=e.key==='ArrowRight',next=order[order.indexOf(key)+(right?1:-1)];if(next){move(key,next,right);grip.focus()}});
      const button=document.createElement('button');button.type='button';button.className='db-col-sort';button.title=`Sort by ${label}`;
      button.addEventListener('click',()=>{descending=sortKey===key?!descending:false;sortKey=key;persist();applySort()});
      const after=e=>{const b=th.getBoundingClientRect();return e.clientX>b.left+b.width/2};
      th.addEventListener('dragover',e=>{if(!dragging||dragging===key)return;e.preventDefault();e.dataTransfer.dropEffect='move';for(const h of columns)h.classList.remove('db-col-before','db-col-after');th.classList.add(after(e)?'db-col-after':'db-col-before')});
      th.addEventListener('dragleave',e=>{if(!th.contains(e.relatedTarget))th.classList.remove('db-col-before','db-col-after')});
      th.addEventListener('drop',e=>{if(!dragging)return;e.preventDefault();const from=dragging;dragging=null;clear();move(from,key,after(e))});
      buttons.set(key,{button,label});wrap.append(grip,button);th.append(wrap);
    }
    applyOrder();applySort();
  }
  window.game1DatabaseTable={attach};
})();
