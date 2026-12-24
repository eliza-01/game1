/* Shared Sound Library group, variant, preview and gain controls. */
(() => {
  'use strict';
  const node=(name,text)=>{const el=document.createElement(name);if(text!==undefined)el.textContent=text;return el;};
  const option=(value,text)=>{const el=node('option',text);el.value=value;return el;};
  const field=(title,input)=>{const el=node('label',title);el.className='sound-field';el.append(input);return el;};
  const same=(a,b)=>a?.group===b?.group&&a?.variant===b?.variant&&a?.volume===b?.volume&&a?.distance===b?.distance;
  window.game1SoundBindingEditor = ({root,approved,isPending,preview,stopPreview,onChange=()=>{},onError})=>{
    const draft=new Map();
    let saved={}, groups=new Map(), sections=[], catalog={};
    const effective=row=>approved(row)?row:row.previousApproved;
    const value=key=>draft.has(key)?draft.get(key):saved[key];
    function write(key,slot) {
      if(same(slot,saved[key]))draft.delete(key);
      else draft.set(key,slot);
      onChange(draft.size>0);
    }
    function renderRow(action){
      const {id,label,loop}=action, slot=value(id);
      const group=slot?.group||'', selected=slot?.variant;
      const variants=groups.get(group)||[];
      const row=node('div');row.className='sound-interaction-row';row.dataset.soundInteraction=id;
      const name=node('div');name.append(node('b',label));
      if(loop){const mode=node('small','Петля');mode.className='sound-hint';name.append(mode);}
      const select=node('select');
      select.setAttribute('aria-label',label+': группа');
      select.append(option('','Без звука'));
      const banks={};
      for(const [key, list] of groups){
        const sound=list[0], bank=sound.owner?'unique':'common';
        const owner=catalog.owners?.find(x=>x.slug===sound.owner)?.name??sound.owner;
        if(!banks[bank]){const optgroup=node('optgroup');optgroup.label=bank==='common'?'Общие':'Именные';banks[bank]=optgroup;select.append(optgroup);}
        const title=(owner?owner+' · ':'')+(sound.name||sound.event)+' · '+sound.event;
        banks[bank].append(option(key,title));
      }
      if(group&&!groups.has(group))select.append(option(group,'Недоступная группа · '+group));
      select.value=group;
      const variant=node('select');
      variant.setAttribute('aria-label',label+': вариант');
      variant.append(option('','Случайный из группы'));
      for(const sound of variants)variant.append(option(sound.id,String(sound.variant).padStart(2,'0')+' · '+sound.filename+
        (approved(effective(sound)??{})?'':' (не одобрен)')));
      if(selected&&!variants.some(sound=>sound.id===selected))variant.append(option(selected,'Недоступный вариант'));
      variant.value=selected??'';variant.disabled=!group||!variants.length;
      const gain=node('input');gain.type='number';gain.min='0';gain.max='100';gain.step='any';gain.required=true;
      gain.value=(slot?.volume??1)*100;gain.disabled=!group;gain.setAttribute('aria-label',label+': громкость, %');
      const actionSide=node('div');actionSide.className='sound-interaction-status';
      const detail=node('small');detail.className='sound-hint';
      const play=node('button','▶');play.type='button';play.setAttribute('aria-label',label+': прослушать исходник');
      const applicable=selected?variants.filter(sound=>sound.id===selected):variants;
      const active=applicable.map(effective).filter(sound=>sound&&approved(sound));
      const sample=applicable.find(sound=>approved(sound)&&sound.sourceAvailable)||applicable.find(sound=>sound.sourceAvailable);
      play.disabled=!sample;
      if(sample)play.title='Локальный исходник: '+sample.filename;
      play.onclick=()=>preview(sample.id).catch(error=>onError(error.message));
      function showStatus(){
        const access=catalog.permissions;
        const unverified=access?.universe&&active.some(sound=>access.entries?.[sound.asset_id]?.state!=='granted');
        const checking=applicable.some(isPending);
        detail.textContent=!group?'Без звука':slotVolume()===0?'Выключен громкостью':!applicable.length?'Источник недоступен':
          active.length?('Одобрено '+active.length+' из '+applicable.length+(unverified?' · доступ не подтверждён':'')):
          checking?'На модерации · пока без звука':'Нет одобренного Audio · пока без звука';
      }
      const slotVolume=()=>value(id)?.volume??1;
      showStatus();
      select.onchange=()=>{
        stopPreview();
        write(id,select.value?{group:select.value,...(slot?.volume===undefined?{}:{volume:slot.volume}),...(slot?.distance===undefined?{}:{distance:slot.distance})}:undefined);
        const replacement=renderRow(action);row.replaceWith(replacement);replacement.querySelector('select').focus();
      };
      variant.onchange=()=>{
        stopPreview();
        const next={...value(id)};
        if(variant.value)next.variant=Number(variant.value);else delete next.variant;
        write(id,next);
        const replacement=renderRow(action);row.replaceWith(replacement);replacement.querySelectorAll('select')[1].focus();
      };
      gain.oninput=()=>{
        if(!gain.validity.valid)return;
        const next={...value(id)};
        if(gain.valueAsNumber===100)delete next.volume;else next.volume=gain.valueAsNumber/100;
        write(id,next);showStatus();
      };
      if(action.distance){
        const distance=node('input');distance.type='number';distance.min='1';distance.max='300';distance.step='any';
        distance.placeholder='Library';distance.value=slot?.distance??'';distance.disabled=!group;
        distance.setAttribute('aria-label',label+': distance, studs');
        distance.oninput=()=>{
          if(!distance.validity.valid)return;
          const next={...value(id)};
          if(distance.value==='')delete next.distance;else next.distance=distance.valueAsNumber;
          write(id,next);
        };
        actionSide.append(field('Distance · studs',distance));
      }
      actionSide.append(play,detail);
      row.append(name,field('Группа',select),field('Вариант',variant),field('Громкость, %',gain),actionSide);
      return row;
    }
    function render(profile,definitions,library){
      saved=profile;sections=definitions;catalog=library;
      const bank=new Map();
      for(const item of library.items){if(!bank.has(item.group))bank.set(item.group,[]);bank.get(item.group).push(item);}
      groups=new Map([...bank].sort((a,b)=>a[0].localeCompare(b[0])));
      const hint=node('p','Любая группа из Sounds → Library. Можно выбрать один вариант или оставить случайный. Громкость умножает уровень WAV в игре; ▶ играет локальный исходник.');
      hint.className='sound-hint sound-wide';
      root.replaceChildren(hint,...sections.map(section=>{
        const element=node('section');element.className='sound-interaction-section sound-wide';
        element.setAttribute('aria-label',section.label);
        element.append(node('h4',section.label),...section.actions.map(renderRow));
        return element;
      }));
      onChange(draft.size>0);
    }
    return {
      dirty:()=>draft.size>0,
      clear:()=>draft.clear(),
      profile:()=>{const out={...saved};for(const [id,slot] of draft){if(slot)out[id]=slot;else delete out[id];}return out;},
      render,
    };
  };
})();
