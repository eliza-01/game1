// Single Sockets view; Studio owns all geometry edits, AM owns catalog/records.
(() => {
  let data=null, tuning=null, tuningError='', tab='real_estate', busy=false, loading=false, generation=0;
  const sections=['real_estate','location_assets','settings'];
  const tuningPath='/api/mechanics/fireplace-settings';
  const saved={real_estate:'',location_assets:''};
  const select=$('socket-asset-select');
  const host=$('socket-asset-records');
  const status=$('socket-asset-status');
  const element=(tag,text,cls)=>{const node=document.createElement(tag);if(text!==undefined)node.textContent=text;if(cls)node.className=cls;return node};
  function render(){
    $('socket-settings-panel').hidden=tab!=='settings';
    $('socket-assets-panel').hidden=tab==='settings';
    for(const key of sections){const button=$('socket-nav-'+key);button.classList.toggle('primary',tab===key);button.setAttribute('aria-pressed',String(tab===key));button.disabled=busy;}
    $('socket-refresh').disabled=busy;select.disabled=busy||loading;
    if(tab==='settings')return;
    select.replaceChildren();host.replaceChildren();
    if(!data){status.textContent=loading?'Загрузка…':'Нет данных · Refresh';return;}
    const assets=(data.assets[tab]||[]).filter(asset=>tab==='real_estate'||asset.allowed.length||asset.registered);
    for(const asset of assets.sort((a,b)=>a.slug.localeCompare(b.slug,undefined,{numeric:true}))){const option=element('option',asset.slug);option.value=asset.slug;select.append(option);}
    if(saved[tab])select.value=saved[tab];
    if(!select.value&&select.options.length)select.selectedIndex=0;
    saved[tab]=select.value;
    renderRecord();
  }
  function renderRecord(){
    host.replaceChildren();
    const domain=tab, slug=select.value;if(!slug||!data){status.textContent='Нет зарегистрированных ассетов';return;}
    saved[tab]=slug;
    const record=data.records[tab][slug]||{groups:{},sockets:{}};
    const asset=data.assets[tab].find(a=>a.slug===slug);
    const installed=Object.keys(record.sockets).length;
    const pending=(asset?.expected||[]).filter(key=>!record.sockets[key]).length;
    status.textContent=`${installed} installed · ${pending} need setup`;
    function card(title,meta,expanded=true){
      const panel=element('details',undefined,'socket-card');panel.open=expanded;
      const heading=element('summary',undefined,'socket-card-head');heading.append(element('strong',title));
      if(meta)heading.append(element('span',meta,'muted'));panel.append(heading);host.append(panel);
      const content=element('div',undefined,'socket-card-content');panel.append(content);return content;
    }
    function state(text,kind){return element('span',text,`socket-state ${kind}`)}
    const dimensions=v=>v.size.map(x=>Number(x.toFixed(2))).join(' × ');
    function removeButton(kind,id,label){
      const button=element('button','Remove');button.type='button';button.disabled=busy;
      button.onclick=async()=>{
        if(!confirm(`Remove ${label} from ${slug}?`))return;
        if(kind==='groups'&&Object.values(record.sockets).some(s=>s.group===id)){toast('Remove dependent sockets first',true);return;}
        setBusy(true);
        try{
          const candidate=JSON.parse(JSON.stringify(record));delete candidate[kind][id];
          const result=await request('/api/socket-volumes',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({domain,slug,revision:data.revision,record:candidate})});
          data.revision=result.revision;data.records=result.records;toast('Socket data saved · sync Rojo / rebuild DEV');
        }catch(error){toast(error.message,true)}finally{setBusy(false);render()}
      };
      return button;
    }
    function row(parent,title,subtitle,statusText,statusKind,detail,remove){
      const line=element(detail?'details':'div',undefined,'socket-record');
      const top=element(detail?'summary':'div',undefined,'socket-row');
      const identity=element('div',undefined,'socket-row-identity');identity.append(element('strong',title),element('small',subtitle,'muted'));
      top.append(identity,state(statusText,statusKind));line.append(top);
      if(detail){const body=element('div',undefined,'socket-record-details');body.append(element('p',detail,'muted'));if(remove)body.append(remove);line.append(body);}
      parent.append(line);
    }
    if(domain==='real_estate'){
      renderScales(slug,asset,record,card('Fireplace attachments','Scale · per house'));
      const shutters=Object.entries(record.sockets).filter(([name])=>/^window_\d{2}_shutter_0[12]_socket$/.test(name)).sort(([a],[b])=>a.localeCompare(b));
      if(shutters.length){
        const panel=card('Shutter opening',`${shutters.length} leaves · individual angles`);
        panel.append(element('p','Outward defaults: shutter 01 = −135°, shutter 02 = +135°. A signed angle can reverse direction. Changes apply on the next Play.','socket-note'));
        for(const [key,r] of shutters){
          const section=element('div',undefined,'socket-shutter-row');
          section.append(element('strong',key,'socket-shutter-label'));
          const form=element('form',undefined,'socket-scale-form');
          const motion=r.motion||{openDegrees:key.endsWith('_01_socket')?-135:135,seconds:.42};
          const fields={};
          for(const [id,title,min,max] of [['openDegrees','Open angle (°)',-180,180],['seconds','Duration (sec)',.1,5]]){
            const label=element('label',title),input=element('input');
            input.name=id;input.type='number';input.min=String(min);input.max=String(max);input.step='any';input.required=true;
            input.value=String(motion[id]);fields[id]=input;label.append(input);form.append(label);
          }
          const save=element('button','Save','primary');save.type='submit';save.disabled=busy;form.append(save);section.append(form);panel.append(section);
          form.onsubmit=async event=>{
            event.preventDefault();if(busy||!form.reportValidity())return;
            const candidate=JSON.parse(JSON.stringify(record));
            candidate.sockets[key].motion=Object.fromEntries(Object.entries(fields).map(([id,input])=>[id,input.valueAsNumber]));
            setBusy(true);
            try{
              const response=await request('/api/socket-volumes',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({domain,slug,revision:data.revision,record:candidate})});
              data.revision=response.revision;data.records=response.records;toast('Shutter motion saved · sync Rojo / new Play');
            }catch(error){toast(error.message,true)}finally{setBusy(false);renderRecord()}
          };
        }
      }
    }
    const activation=card('Activation volumes',`${Object.keys(record.groups).length} local`,false);
    const plotCount=Object.values(record.sockets).filter(s=>s.group===data.plotGroup).length;
    if(domain==='real_estate'||plotCount)row(activation,'Plot','World volume of placed instance · '+plotCount+' sockets','Reference','existing');
    for(const [id,g] of Object.entries(record.groups))row(activation,id,id.toLowerCase()==='plot'?'Local · not the existing world Plot':'Local volume','Registered','registered',`${g.anchor} · ${dimensions(g.volume)} studs`,removeButton('groups',id,id));
    if(!Object.keys(record.groups).length)activation.append(element('p','Add a House / Custom volume in Studio if needed.','socket-note'));
    const sockets=card('Interaction sockets',`${installed} installed`);
    const allowed=Object.entries(data.types[domain]).filter(([key])=>asset?.allowed.includes(key)).sort((a,b)=>a[1]<b[1]?-1:a[1]>b[1]?1:0);
    const unavailable=[];
    for(const [key,label] of allowed){
      const r=record.sockets[key];
      if(r){
        row(sockets,label,r.group===data.plotGroup?'Plot · existing':'Local · '+r.group,'Registered','registered',`Anchor: ${r.anchor} · USE ${dimensions(r.use)} · AIM ${dimensions(r.aim)} studs`,removeButton('sockets',key,label));

      }else if(asset?.expected.includes(key)||!asset?.sourceKnown){
        row(sockets,label,'Install in Studio',asset?.sourceKnown?'Needs setup':'Check Studio','pending');
      }else unavailable.push(label);
    }
    if(!allowed.length||unavailable.length===allowed.length)sockets.append(element('p','No interaction sockets in this source.','socket-note'));
    if(unavailable.length||asset?.issues.length||!asset?.sourceKnown){
      const diagnostics=element('details',undefined,'socket-diagnostics');
      diagnostics.append(element('summary','Authoring coverage · diagnostics'));
      if(!asset?.sourceKnown)diagnostics.append(element('p','Source inventory unavailable; validate in Studio.','muted'));
      if(unavailable.length)diagnostics.append(element('p','Not in source inventory: '+unavailable.join(' · '),'muted'));
      for(const issue of asset?.issues||[])diagnostics.append(element('p',issue,'muted'));
      host.append(diagnostics);
    }
  }
  function setBusy(value){
    busy=value;select.disabled=value||loading;$('socket-refresh').disabled=value;
    for(const key of sections)$('socket-nav-'+key).disabled=value;
    for(const control of host.querySelectorAll('button,input'))control.disabled=value;
  }
  function renderScales(slug,asset,record,panel){
    const fireplace='fireplace_01_socket';
    if(!record.sockets[fireplace]){
      const message=asset?.sourceKnown&&!asset.expected.includes(fireplace)
        ? 'Fireplace socket missing in source · scale saved for future registration.'
        : 'Fireplace not registered · configure USE/AIM in Studio.';
      panel.append(element('p',message,'socket-note socket-scale-warning'));
    }
    if(!tuning){panel.append(element('p',tuningError||'Loading attachment scales…','socket-note'));return;}
    const expected=tuning.settings;
    const factors=expected.HouseAttachmentScales[slug]||{FuelScale:1,PotScale:1};
    const form=element('form',undefined,'socket-scale-form');
    const inputs={};
    for(const [key,label] of [['FuelScale','Firewood / embers'],['PotScale','Cooking pot']]){
      const field=element('label',label),input=element('input');
      input.name=key;input.type='number';input.step='any';input.required=true;
      input.min=String(tuning.attachmentScaleLimits[0]);input.max=String(tuning.attachmentScaleLimits[1]);
      input.value=String(factors[key]);inputs[key]=input;field.append(input);form.append(field);
    }
    const save=element('button','Save','primary');save.type='submit';save.disabled=busy;form.append(save);panel.append(form);
    const result=element('small','1 = original size · applies on new Play','muted');result.setAttribute('role','status');panel.append(result);
    form.onsubmit=async event=>{
      event.preventDefault();if(busy||loading||!form.reportValidity())return;
      const next=Object.fromEntries(Object.entries(inputs).map(([key,input])=>[key,input.valueAsNumber]));
      const settings={...expected,HouseAttachmentScales:{...expected.HouseAttachmentScales,[slug]:next}};
      setBusy(true);
      try{
        const response=await request(tuningPath,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({settings,expected})});
        tuning={...tuning,settings:response.settings};
        toast('Fireplace scales saved · new Play / rebuild DEV');
        renderRecord();
      }catch(error){result.textContent=error.message;toast(error.message,true);}
      finally{setBusy(false);}
    };
  }
  async function load(){
    const current=++generation,domain=tab;
    if(domain==='settings'){loading=false;render();game1OptionsLoad();return;}
    loading=true;data=null;tuning=null;tuningError='';render();
    const volumes=request('/api/socket-volumes');
    const scales=domain==='real_estate'?request(tuningPath):Promise.resolve(null);
    const [v,t]=await Promise.allSettled([volumes,scales]);
    if(current!==generation)return;
    loading=false;
    if(v.status==='rejected'){render();status.textContent=v.reason.message;toast(v.reason.message,true);return;}
    data=v.value;
    if(t.status==='fulfilled')tuning=t.value;else tuningError=t.reason.message;
    render();
  }
  for(const key of sections)$('socket-nav-'+key).onclick=()=>{if(busy)return;tab=key;void load()};
  $('socket-refresh').onclick=()=>{if(!busy){if(tab!=='settings')void game1OptionsLoad();void load()}};
  select.onchange=renderRecord;
  window.game1SocketsLoad=()=>{if(!busy){if(tab!=='settings')void game1OptionsLoad();void load()}};
})();
