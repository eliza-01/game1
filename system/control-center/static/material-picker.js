/* Roblox visual material picker. Native select remains the only form value;
 * favorites are a shared authoring UI preference, never an asset setting. */
window.game1MaterialPicker = (() => {
  const key='game1.material.favorites';
  const read=value=>{try{const rows=JSON.parse(value||'[]');return new Set(Array.isArray(rows)?rows.filter(x=>typeof x==='string'):[]);}catch{return new Set();}};
  let favorites=new Set();
  try{favorites=read(localStorage.getItem(key));}catch(error){console.warn('Material favorites storage unavailable',error);}
  const collator=new Intl.Collator('en',{sensitivity:'base'});
  const states=new WeakMap();
  let active=null;
  function ordered(select){
    return [...select.options].sort((a,b)=>Number(favorites.has(b.value))-Number(favorites.has(a.value))||collator.compare(a.label,b.label)||collator.compare(a.value,b.value));
  }
  function close(state,focus=false){
    if(state.popup.matches(':popover-open'))state.popup.hidePopover();
    state.trigger.setAttribute('aria-expanded','false');
    if(active===state)active=null;
    if(focus&&state.trigger.isConnected)state.trigger.focus();
  }
  function refresh(select){
    if(!select)return;
    const options=ordered(select),previous=select.selectedOptions[0];
    if(options.some((o,i)=>o!==select.options[i])){
      select.append(...options);
      select.selectedIndex=previous?options.indexOf(previous):-1;
    }
    const state=states.get(select);if(!state)return;
    const current=select.selectedOptions[0];
    state.caption.textContent=current?.label||'Choose material…';
    state.trigger.setAttribute('aria-label',`${state.label}: ${state.caption.textContent}`);
    state.trigger.disabled=select.disabled||!options.length;
    if(state.trigger.disabled&&active===state)close(state);
  }
  function refreshAll(){document.querySelectorAll('select.game1-material-native').forEach(refresh);}
  function render(state,focusValue=null){
    const {select,popup}=state;
    popup.replaceChildren();
    let last=null,focus=null;
    for(const option of ordered(select)){
      const favorite=favorites.has(option.value);
      if(last!==favorite){const heading=document.createElement('div');heading.className='game1-material-heading';heading.textContent=favorite?'Favorites':'Materials · A–Z';popup.append(heading);last=favorite;}
      const row=document.createElement('div');row.className='game1-material-row';
      const choice=document.createElement('button');choice.type='button';choice.className='game1-material-choice';choice.textContent=option.label;
      choice.disabled=select.disabled||option.disabled||Boolean(option.parentElement?.disabled);
      choice.setAttribute('aria-pressed',String(option.selected));
      choice.onclick=event=>{
        event.preventDefault();
        if(choice.disabled)return;
        const changed=select.value!==option.value;
        select.value=option.value;close(state,true);refresh(select);
        if(changed)select.dispatchEvent(new Event('change',{bubbles:true}));
      };
      const star=document.createElement('button');star.type='button';star.className='game1-material-star';star.textContent=favorite?'★':'☆';
      star.setAttribute('aria-pressed',String(favorite));star.setAttribute('aria-label',`${favorite?'Remove':'Add'} ${option.value} ${favorite?'from':'to'} favorites`);star.title=star.getAttribute('aria-label');
      star.onclick=event=>{
        event.preventDefault();
        if(favorites.has(option.value))favorites.delete(option.value);else favorites.add(option.value);
        try{localStorage.setItem(key,JSON.stringify([...favorites]));}catch(error){console.warn('Material favorites could not be saved',error);}
        refreshAll();render(state,option.value);
      };
      if(focusValue===option.value)focus=star;
      row.append(choice,star);popup.append(row);
    }
    if(focus){focus.focus({preventScroll:true});focus.scrollIntoView({block:'nearest'});}
  }
  function open(state){
    if(active&&active!==state)close(active);
    refresh(state.select);if(state.trigger.disabled)return;
    render(state);
    const rect=state.trigger.getBoundingClientRect();
    state.popup.style.minWidth=Math.min(Math.max(rect.width,190),window.innerWidth-24)+'px';
    state.popup.showPopover();active=state;
    const width=state.popup.offsetWidth,height=state.popup.offsetHeight;
    state.popup.style.left=Math.max(12,Math.min(rect.left,window.innerWidth-width-12))+'px';
    const y=rect.bottom+height+6<=window.innerHeight-12?rect.bottom+6:rect.top-height-6;
    state.popup.style.top=Math.max(12,Math.min(y,window.innerHeight-height-12))+'px';
    state.trigger.setAttribute('aria-expanded','true');
    // Open at the top even if the currently selected material sorts near the end.
    state.popup.scrollTop=0;
    state.popup.querySelector('button:not(:disabled)')?.focus({preventScroll:true});
  }
  function mount(select){
    if(!select||!select.parentNode)return;
    if(states.has(select)){refresh(select);return;}
    refresh(select);
    if(typeof HTMLElement.prototype.showPopover!=='function')return;
    const wrap=document.createElement('span');wrap.className='game1-material-control';
    const trigger=document.createElement('button');trigger.type='button';trigger.className='game1-material-trigger';
    trigger.setAttribute('aria-haspopup','dialog');trigger.setAttribute('aria-expanded','false');
    const label=select.getAttribute('aria-label')||select.labels?.[0]?.childNodes[0]?.textContent?.trim()||'Roblox material';
    trigger.setAttribute('aria-label',label);
    const caption=document.createElement('span');const arrow=document.createElement('span');arrow.textContent='▾';arrow.setAttribute('aria-hidden','true');trigger.append(caption,arrow);
    const popup=document.createElement('div');popup.className='game1-material-popup';popup.setAttribute('popover','auto');popup.setAttribute('role','dialog');popup.setAttribute('aria-label',label+' choices');
    select.parentNode.insertBefore(wrap,select);wrap.append(select,trigger,popup);select.classList.add('game1-material-native');
    const state={select,trigger,caption,popup,label};states.set(select,state);
    trigger.onclick=event=>{event.preventDefault();if(popup.matches(':popover-open'))close(state,true);else open(state);};
    popup.addEventListener('keydown',event=>{
      if(event.key==='Escape'){event.preventDefault();event.stopPropagation();close(state,true);return;}
      if(!['ArrowDown','ArrowUp','Home','End'].includes(event.key))return;
      const selector=event.target.classList.contains('game1-material-star')?'.game1-material-star':'.game1-material-choice:not(:disabled)';
      const buttons=[...popup.querySelectorAll(selector)];if(!buttons.length)return;
      const index=buttons.indexOf(event.target);
      const next=event.key==='Home'?0:event.key==='End'?buttons.length-1:Math.max(0,Math.min(buttons.length-1,index+(event.key==='ArrowDown'?1:-1)));
      event.preventDefault();buttons[next]?.focus();
    });
    popup.addEventListener('toggle',event=>{if(event.newState==='closed'&&!popup.matches(':popover-open')){trigger.setAttribute('aria-expanded','false');if(active===state)active=null;}});
    select.addEventListener('change',()=>refresh(select));refresh(select);
  }
  window.addEventListener('storage',event=>{if(event.key!==key&&event.key!==null)return;favorites=read(event.newValue);refreshAll();if(active?.popup.matches(':popover-open'))render(active);});
  window.addEventListener('resize',()=>{if(active)close(active);});
  return Object.freeze({mount,refresh});
})();
