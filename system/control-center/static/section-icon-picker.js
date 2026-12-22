/* Personal sidebar icon preferences; gameplay atlas assignments remain untouched. */
(() => {
  const section = document.querySelector('.asset-sections');
  if (!section) return;
  const KEY = 'game1.assetManager.sectionIcons.v1';
  const base = 'section-icons/ios/';
  const buttons = [...section.querySelectorAll('button.asset-section,button.database-subnav-item')].filter(el => el.id && el.querySelector('.game1-section-icon'));
  const originals = new Map(buttons.map(b => [b.id, b.querySelector('.game1-section-icon').textContent]));
  const byId = new Map(buttons.map(b => [b.id, b]));
  let prefs = {};
  try { const p=JSON.parse(localStorage.getItem(KEY) || '{}'); if (p && typeof p==='object' && !Array.isArray(p)) prefs=p; } catch {}
  const save = () => { try { localStorage.setItem(KEY, JSON.stringify(prefs)); } catch {} };
  const emojiKey = value => String(value||'').replace(/[\uFE0E\uFE0F]/g,'');
  let iosPromise, gamePromise, ios = null, games = [], gameLookup = new Map();
  const safeFile = file => typeof file==='string' && /^(?:png|svg)\/[a-z0-9._-]+\.(?:png|svg)$/i.test(file);
  const loadIos = () => iosPromise ||= fetch(base+'index.json',{cache:'no-cache'}).then(r => {if(!r.ok)throw Error('iOS catalog unavailable');return r.json();}).then(data => {
    ios=(data.icons||[]).filter(x=>x && typeof x.id==='string' && safeFile(x.file)).map(x=>({...x,source:'ios',label:x.name||x.id,url:base+x.file,keywords:Array.isArray(x.keywords)?x.keywords.join(' '):String(x.keywords||'')}));
    for(const b of buttons) paint(b);
    return ios;
  }).catch(err => {iosPromise=null; throw err;});
  const loadGame = () => gamePromise ||= fetch('/api/interface-icons/library',{cache:'no-store'}).then(r=>{if(!r.ok)throw Error('Game catalog unavailable');return r.json();}).then(data=>{
    const active=new Set(Object.values(data.assignments||{}).map(v=>v && v.atlas+'\0'+v.sprite));
    games=[];gameLookup=new Map();
    for(const a of data.atlases||[]){
      if(!a.preview || !a.atlas?.sprites || !a.atlas.width || !a.atlas.height)continue;
      for(const [sprite,rect] of Object.entries(a.atlas.sprites)){
        if(!Array.isArray(rect.offset)||!Array.isArray(rect.size)||rect.size[0]<=0||rect.size[1]<=0)continue;
        const id=a.name+'\0'+sprite, row={source:'game',id,atlas:a.name,sprite,label:sprite,preview:a.preview,rect,width:a.atlas.width,height:a.atlas.height,active:active.has(id)};
        games.push(row);gameLookup.set(id,row);
      }
    }
    games.sort((a,b)=>Number(b.active)-Number(a.active)||a.label.localeCompare(b.label)||a.atlas.localeCompare(b.atlas));
    for(const b of buttons) if(prefs[b.id]?.source==='game')paint(b);
    return games;
  }).catch(err=>{gamePromise=null;throw err;});
  function emojiDefault(b) {
    if(!ios)return null;
    const substitutes={'nav-skills':'✨','nav-quest-dialogs':'💬','nav-sounds':'🎵'};
    const c=emojiKey(substitutes[b.id]||originals.get(b.id));
    return ios.find(x=>x.char && emojiKey(x.char)===c) || null;
  }
  function chosen(b) {
    const p=prefs[b.id];
    if(p?.source==='ios') return ios?.find(x=>x.id===p.id)||null;
    if(p?.source==='game') return gameLookup.get(p.id)||null;
    return emojiDefault(b);
  }
  function art(item,size) {
    const node=document.createElement('span');node.className='section-icon-art';
    node.style.width=size+'px';node.style.height=size+'px';
    if(item.source==='ios') {
      const img=document.createElement('img');img.src=item.url;img.alt='';img.loading='lazy';img.draggable=false;node.append(img);
    } else {
      const [x,y]=item.rect.offset,[w,h]=item.rect.size,scale=size/Math.max(w,h);
      const sprite=document.createElement('span');
      sprite.style.cssText='display:block;width:'+w*scale+'px;height:'+h*scale+'px;background-image:url("'+item.preview+'");background-size:'+item.width*scale+'px '+item.height*scale+'px;background-position:-'+x*scale+'px -'+y*scale+'px;background-repeat:no-repeat';
      node.append(sprite);
    }
    return node;
  }
  function paint(b) {
    const icon=b.querySelector('.game1-section-icon'), item=chosen(b);
    icon.replaceChildren(item?art(item,22):document.createTextNode(originals.get(b.id)||''));
  }
  const dialog=document.createElement('dialog');dialog.className='section-icon-dialog';
  dialog.innerHTML='<form method="dialog" class="section-icon-shell"><div class="section-icon-header"><strong class="section-icon-title"></strong><button type="button" class="section-icon-close" aria-label="Закрыть">✕</button></div><div class="section-icon-tabs" role="tablist"><button type="button" data-tab="ios" role="tab">iOS</button><button type="button" data-tab="game" role="tab">Game</button></div><input class="section-icon-search" type="search" placeholder="Поиск иконки" aria-label="Поиск иконки"><div class="section-icon-status" role="status"></div><div class="section-icon-grid"></div><div class="section-icon-bottom"><button type="button" class="section-icon-more" hidden>Показать ещё</button><button type="button" class="section-icon-reset">Вернуть исходную</button></div></form>';
  document.body.append(dialog);
  const title=dialog.querySelector('.section-icon-title'), search=dialog.querySelector('.section-icon-search'), grid=dialog.querySelector('.section-icon-grid'), status=dialog.querySelector('.section-icon-status'), more=dialog.querySelector('.section-icon-more');
  let target=null, tab='ios', limit=96, generation=0, results=[];
  function close(){if(dialog.open)dialog.close();target?.focus();}
  dialog.querySelector('.section-icon-close').addEventListener('click',close);
  dialog.addEventListener('click',e=>{if(e.target===dialog)close();});
  dialog.addEventListener('close',()=>{generation++;});
  dialog.querySelector('.section-icon-reset').addEventListener('click',()=>{if(!target)return;delete prefs[target.id];save();paint(target);close();});
  const normalized = value => String(value||'').toLocaleLowerCase().replace(/[-_.]/g,' ').trim();
  function draw(){
    const tokens=normalized(search.value).split(/\s+/).filter(Boolean);
    const list=tab==='ios'?ios:games;
    const selected=prefs[target?.id] || (tab==='ios' && target ? emojiDefault(target) : null);
    results=(list||[]).filter(x=>tokens.every(t=>normalized([x.label,x.id,x.char,x.category,x.keywords,x.atlas].join(' ')).includes(t)));
    if(selected?.source===tab) results.sort((a,b)=>Number(b.id===selected.id)-Number(a.id===selected.id));
    grid.replaceChildren();
    for(const item of results.slice(0,limit)){
      const b=document.createElement('button');b.type='button';b.className='section-icon-choice';b.title=item.label+(item.atlas?' · '+item.atlas:'');b.setAttribute('aria-label',b.title);b.dataset.id=item.id;
      const isSelected=selected?.source===tab&&selected.id===item.id;
      b.setAttribute('aria-pressed',String(isSelected));b.append(art(item,36));
      b.addEventListener('click',()=>{prefs[target.id]={source:tab,id:item.id};save();paint(target);close();});
      grid.append(b);
    }
    status.textContent=results.length ? 'Показано '+Math.min(limit,results.length)+' из '+results.length : 'Ничего не найдено';
    more.hidden=limit>=results.length;
  }
  async function selectTab(value) {
    tab=value; limit=96; const request=++generation;
    dialog.querySelectorAll('[data-tab]').forEach(x=>x.setAttribute('aria-selected',String(x.dataset.tab===tab)));
    grid.replaceChildren();more.hidden=true;status.textContent='Загрузка…';
    try { await (tab==='ios'?loadIos():loadGame()); if(request===generation&&dialog.open)draw(); }
    catch {if(request===generation&&dialog.open)status.textContent=tab==='ios'?'Каталог iOS недоступен локально':'Не удалось загрузить игровой атлас';}
  }
  dialog.querySelectorAll('[data-tab]').forEach(b=>b.addEventListener('click',()=>selectTab(b.dataset.tab)));
  search.addEventListener('input',()=>{limit=96;draw();});
  more.addEventListener('click',()=>{limit+=96;draw();});
  function open(b){
    target=b;title.textContent='Иконка: '+(b.querySelector('b')?.textContent||b.textContent.trim());
    search.value='';if(!dialog.open)dialog.showModal();
    selectTab(prefs[b.id]?.source==='game'?'game':'ios'); search.focus();
  }
  for(const b of buttons){
    b.addEventListener('contextmenu',e=>{e.preventDefault();open(b);});
    b.addEventListener('keydown',e=>{if(e.key==='ContextMenu'||(e.shiftKey&&e.key==='F10')){e.preventDefault();open(b);}});
    b.title=[b.title,'ПКМ: выбрать иконку'].filter(Boolean).join(' · ');
  }
  loadIos().catch(()=>{});
  if(Object.values(prefs).some(p=>p?.source==='game'))loadGame().catch(()=>{});
})();
