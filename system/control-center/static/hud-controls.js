/* Interface / HUD Controls: edit one device's sparse overrides at a time. */
(() => {
  const panel=document.getElementById('interface-hud-controls-panel');
  if(!panel)return;
  const get=id=>document.getElementById('hud-controls-'+id);
  const form=get('form'), rows=get('rows'), status=get('status'), save=get('save');
  const reload=get('reload'), reset=get('reset'), reference=get('reference'), saveHelp=get('save-help');
  const tabs=[...panel.querySelectorAll('[data-hud-device]')];
  const deviceStorageKey='game1.interface.hud-device.v1';
  let selected='desktop', options=null, expected={}, draft={}, busy=false;
  try {
    const saved=localStorage.getItem(deviceStorageKey);
    if(tabs.some(tab=>tab.dataset.hudDevice===saved))selected=saved;
  } catch (_) {}
  const deviceName=()=>tabs.find(tab=>tab.dataset.hudDevice===selected).dataset.label;
  const endpoint='/api/options/hud-controls';
  const el=(tag,text)=>{const node=document.createElement(tag);if(text!==undefined)node.textContent=text;return node;};
  const copy=value=>structuredClone(value||{});
  function same(a,b){
    return Object.keys(a||{}).length===Object.keys(b||{}).length&&Object.entries(a||{}).every(([key,row])=>{
      const other=b?.[key];
      return other&&Object.keys(row).length===Object.keys(other).length&&
        Object.entries(row).every(([field,value])=>Object.is(value,other[field]));
    });
  }
  const dirty=device=>!same(draft[device],expected[device]);
  function say(message,error=false){status.textContent=message;status.dataset.error=String(error);}
  async function request(args){
    const response=await fetch(endpoint,args);
    const data=await response.json().catch(()=>({}));
    if(!response.ok)throw Error(data.error||`HTTP ${response.status}`);
    if(!data.devices||!data.hudControls||!data.limits||!data.mobileAutoReferenceViewport)
      throw Error('HUD controls need an updated Host Agent.');
    return data;
  }
  function remember(key,field,value){
    const row=(draft[selected][key]||={});
    if(value===undefined)delete row[field];
    else row[field]=value;
    if(!Object.keys(row).length)delete draft[selected][key];
  }
  const firstInvalid=()=>[...form.elements].find(input=>input.willValidate&&!input.validity.valid);
  const issue=input=>`${input.getAttribute('aria-label')}. ${input.validationMessage}`;
  function controls(){
    for(const tab of tabs){
      const device=tab.dataset.hudDevice, active=device===selected;
      tab.setAttribute('aria-pressed',String(active));tab.classList.toggle('primary',active);
      tab.disabled=busy||!options;
      tab.textContent=tab.dataset.label+(dirty(device)?' *':'');
    }
    save.disabled=busy||!options;
    const invalid=firstInvalid();
    const message=busy||!options?'':invalid?issue(invalid):dirty(selected)?
      `Unsaved changes for ${deviceName()}.`:`No unsaved changes for ${deviceName()}.`;
    if(saveHelp.textContent!==message)saveHelp.textContent=message;
    saveHelp.dataset.error=String(Boolean(invalid));
    reset.disabled=busy||!options||(!invalid&&!Object.keys(draft[selected]||{}).length);
    reload.disabled=busy;
  }
  function numeric(key,field,label,lo,hi,placeholder,value,meta){
    const wrap=el('label');wrap.append(el('span',label));
    const input=el('input');input.type='number'; input.min='0'; input.max=String(hi); input.step='1';
    let autoPx=field==='framePx'?meta.frameAutoPx:undefined;
    let fixedState;
    input.placeholder=placeholder; input.value=value??autoPx??''; input.disabled=busy;
    input.setAttribute('aria-label',`${meta.label}: ${label}`);
    const hint=el('small');hint.id=`hud-${key}-${field}-help`;
    input.setAttribute('aria-describedby',hint.id);
    function hintFor(custom){
      const reference=meta.frameAutoSource==='topbar'?' example (from Roblox top bar height)':
        meta.frameResponsive?' (scales with screen)':'';
      const range=`${lo}–${hi}`;
      hint.textContent=autoPx===undefined ? `${range} · blank/0 = Auto` :
        custom===undefined ? `Auto · ${autoPx} px${reference}` :
        `Custom · ${range} px · clear or 0 for Auto`;
    }
    function validated(){
      const n=input.valueAsNumber;
      const invalid=input.validity.badInput||Boolean(input.value&&n!==0&&(!Number.isInteger(n)||n<lo||n>hi));
      input.setCustomValidity(invalid?`Use 0 (Auto), or an integer from ${lo} to ${hi}.`:'');
      if(invalid)input.setAttribute('aria-invalid','true');
      else input.removeAttribute('aria-invalid');
      return input.value&&n!==0?n:undefined;
    }
    input.oninput=()=>{
      if(input.disabled)return;
      const custom=validated();
      if(input.validity.valid){remember(key,field,custom);hintFor(custom);say('');}
      controls();
    };
    if(autoPx!==undefined)input.onblur=()=>{
      if(input.validity.valid&&draft[selected]?.[key]?.[field]===undefined)input.value=String(autoPx);
    };
    validated();
    hintFor(value);
    wrap.append(input,hint);
    return {
      element:wrap,
      setFramePresentation(presentation){
        meta=presentation;
        autoPx=presentation.frameAutoPx;
        const configured=draft[selected]?.[key]?.[field];
        if(configured===undefined&&input.validity.valid)input.value=String(autoPx);
        hintFor(configured);
      },
      setIconFixed(fixed,presentation){
        const configured=draft[selected]?.[key]?.[field];
        meta=presentation;
        input.disabled=busy||fixed;
        if(fixedState!==fixed){
          input.value=fixed?100:configured??'';
          validated();
          fixedState=fixed;
        }
        if(fixed){
          const backing=presentation.frameLabel?.toLowerCase()||'frame';
          hint.textContent=configured===undefined?`100% with the ${backing} off.`:
            `100% with the ${backing} off. ${configured}% retained for when it is on.`;
        }else hintFor(configured);
      },
    };
  }
  function draw(){
    form.hidden=!options;
    const viewport=options?.mobileAutoReferenceViewport;
    reference.hidden=selected!=='mobile'||!viewport;
    reference.textContent=viewport?
      `Mobile combat and journal Auto sizes shown for a ${viewport.width} × ${viewport.height} px usable HUD area. Responsive buttons may be larger or smaller on another screen.`:'';
    const profile=draft[selected]||{};
    rows.replaceChildren(...(options?.devices[selected]||[]).map(meta=>{
      const row=el('div');row.className='hud-controls-row';row.setAttribute('role','group');
      row.setAttribute('aria-label',meta.label);
      const key=meta.id, settings=profile[key]||{};
      const title=el('div');title.className='hud-controls-name';title.append(el('strong',meta.label));
      const choosePresentation=()=>meta.classicStyle&&draft[selected]?.[key]?.robloxStyle===false?
        {...meta,...meta.classicStyle}:meta;
      let presentation=choosePresentation();
      const scalable=meta.frameDefault!==null;
      const frame=el('label');frame.className='hud-controls-toggle';
      const box=el('input');box.type='checkbox';box.disabled=busy||!scalable;
      const frameCaption=el('span'), note=el('small');
      note.id=`hud-${key}-frame-help`;box.setAttribute('aria-describedby',note.id);
      if(!scalable)box.title='Frame is baked into the icon.';
      const size=numeric(key,'framePx',meta.frameAffectsHitArea?'Button size (px)':scalable?'Frame size (px)':'Artwork size (px)',
        options.limits.minFramePx,meta.maxFramePx,'Auto',settings.framePx,presentation);
      // Added rims use the same inset as controls with a native removable backdrop.
      const framedAutoPct=()=>presentation.frameDefault===false?61:presentation.iconDefaultPct;
      const icon=numeric(key,'iconPct','Icon size (%)',options.limits.minIconPct,options.limits.maxIconPct,
        `Auto (${framedAutoPct()}%)`,settings.iconPct,presentation);
      function updateFrame(){
        box.checked=scalable&&(draft[selected]?.[key]?.frameEnabled??presentation.frameDefault);
        frameCaption.textContent=presentation.frameLabel||'Show frame';
        box.setAttribute('aria-label',`${meta.label}: ${frameCaption.textContent}`);
        note.textContent=scalable?`Auto: ${presentation.frameDefault?'on':'off'}`:'Frame is baked into the icon.';
        if(scalable)icon.setIconFixed(!box.checked,presentation);
      }
      updateFrame();
      if(scalable){
        box.onchange=()=>{
          const saved=expected[selected]?.[key]?.frameEnabled;
          // Restoring the saved appearance also restores an explicit value equal to Auto.
          const value=box.checked===(saved??presentation.frameDefault)?saved:
            box.checked===presentation.frameDefault?undefined:box.checked;
          remember(key,'frameEnabled',value);
          updateFrame();say('');controls();
        };
      }
      if(meta.classicStyle){
        const styleLabel=el('label');styleLabel.className='hud-controls-toggle';
        const style=el('input');style.type='checkbox';style.disabled=busy;
        style.checked=settings.robloxStyle??true;
        style.setAttribute('aria-label','Settings: Roblox style');
        const styleHelp=el('small','Off uses the classic look.');
        styleHelp.id='hud-Settings-style-help';style.setAttribute('aria-describedby',styleHelp.id);
        style.onchange=()=>{
          const saved=expected[selected]?.[key]?.robloxStyle;
          remember(key,'robloxStyle',style.checked===(saved??true)?saved:style.checked?undefined:false);
          presentation=choosePresentation();
          size.setFramePresentation(presentation);
          updateFrame();say('');controls();
        };
        styleLabel.append(style,el('span','Roblox style'),styleHelp);
        title.append(styleLabel);
      }
      frame.append(box,frameCaption,note);
      row.append(title,size.element,icon.element,frame);
      return row;
    }));
    controls();
  }
  function accept(data,device){
    options=data;
    for(const tab of tabs){
      const name=tab.dataset.hudDevice;
      if(name===device||!device||!dirty(name)){
        expected[name]=copy(data.hudControls[name]);
        draft[name]=copy(expected[name]);
      }
    }
  }
  async function load(){
    if(busy)return;
    busy=true;draw();say('Loading HUD controls…');
    try{accept(await request());say('');}
    catch(error){say(error.message,true);}
    finally{busy=false;draw();}
  }
  for(const tab of tabs)tab.onclick=()=>{
    if(selected===tab.dataset.hudDevice)return;
    const invalid=firstInvalid();
    const previous=deviceName();
    selected=tab.dataset.hudDevice;
    try{localStorage.setItem(deviceStorageKey,selected);}catch(_){}
    draw();say(invalid?`Invalid input for ${previous} was not kept.`:'',Boolean(invalid));
  };
  reload.onclick=()=>{
    if((firstInvalid()||tabs.some(tab=>dirty(tab.dataset.hudDevice)))&&!confirm('Discard unsaved HUD settings?'))return;
    load();
  };
  reset.onclick=()=>{
    draft[selected]={};draw();
    say(dirty(selected)?'Defaults selected. Save to apply to this device.':`Defaults are already saved for ${deviceName()}.`);
  };
  form.onsubmit=async event=>{
    event.preventDefault();
    if(busy||!options)return;
    const invalid=firstInvalid();
    if(invalid){say(issue(invalid),true);invalid.reportValidity();return;}
    if(!dirty(selected)){say(`No changes to save for ${deviceName()}.`);return;}
    const device=selected, settings=draft[device];
    busy=true;draw();say('Saving this device…');
    try{
      accept(await request({method:'POST',headers:{'Content-Type':'application/json'},
        body:JSON.stringify({device,expected:expected[device],settings})}),device);
      say('Saved. Sync Rojo and start a new Play session to see the change.');
    }catch(error){say(error.message,true);}
    finally{busy=false;draw();}
  };
  window.game1HudControlsOpen=()=>{if(!options&&!busy)load();};
  controls();
})();
