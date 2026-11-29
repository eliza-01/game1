// Single Sockets view; Studio owns all geometry edits, AM owns catalog/records.
(() => {
  let data=null, tab='settings', busy=false;
  const saved={real_estate:'',location_assets:''};
  const select=$('socket-asset-select');
  const host=$('socket-asset-records');
  const status=$('socket-asset-status');
  const element=(tag,text,cls)=>{const node=document.createElement(tag);if(text!==undefined)node.textContent=text;if(cls)node.className=cls;return node};
  function render(){
    $('socket-settings-panel').hidden=tab!=='settings';
    $('socket-assets-panel').hidden=tab==='settings';
    for(const key of ['settings','real_estate','location_assets'])$('socket-nav-'+key).classList.toggle('primary',tab===key);
    if(tab==='settings')return;
    select.replaceChildren();host.replaceChildren();
    if(!data){status.textContent='Загрузка…';return;}
    for(const asset of data.assets[tab]||[]){const option=element('option',asset.slug);option.value=asset.slug;select.append(option);}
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
    function card(title,meta){
      const panel=element('section',undefined,'socket-card');
      const heading=element('div',undefined,'socket-card-head');heading.append(element('h3',title));
      if(meta)heading.append(element('span',meta,'muted'));panel.append(heading);host.append(panel);return panel;
    }
    function state(text,kind){return element('span',text,`socket-state ${kind}`)}
    const dimensions=v=>v.size.map(x=>Number(x.toFixed(2))).join(' × ');
    function removeButton(kind,id,label){
      const button=element('button','Remove');button.type='button';button.disabled=busy;
      button.onclick=async()=>{
        if(!confirm(`Remove ${label} from ${slug}?`))return;
        if(kind==='groups'&&Object.values(record.sockets).some(s=>s.group===id)){toast('Remove dependent sockets first',true);return;}
        busy=true;button.disabled=true;
        try{
          const candidate=JSON.parse(JSON.stringify(record));delete candidate[kind][id];
          const result=await request('/api/socket-volumes',{method:'POST',body:JSON.stringify({domain,slug,revision:data.revision,record:candidate})});
          data.revision=result.revision;data.records=result.records;toast('Socket data saved · sync Rojo / rebuild DEV');
        }catch(error){toast(error.message,true)}finally{busy=false;render()}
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
    const activation=card('Activation volumes',`${Object.keys(record.groups).length} local`);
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
    if(!allowed.length)sockets.append(element('p','No registered interaction types for this asset.','socket-note'));
    if(unavailable.length||asset?.issues.length||!asset?.sourceKnown){
      const diagnostics=element('details',undefined,'socket-diagnostics');
      diagnostics.append(element('summary','Authoring coverage · diagnostics'));
      if(!asset?.sourceKnown)diagnostics.append(element('p','Source inventory unavailable; validate in Studio.','muted'));
      if(unavailable.length)diagnostics.append(element('p','Not in source inventory: '+unavailable.join(' · '),'muted'));
      for(const issue of asset?.issues||[])diagnostics.append(element('p',issue,'muted'));
      host.append(diagnostics);
    }
  }
  async function load(){
    try{data=await request('/api/socket-volumes');render()}catch(error){toast(error.message,true);status.textContent=error.message;}
  }
  for(const key of ['settings','real_estate','location_assets'])$('socket-nav-'+key).onclick=()=>{tab=key;render();if(key==='settings')game1OptionsLoad();else void load()};
  $('socket-refresh').onclick=()=>{void load();if(tab==='settings')game1OptionsLoad()};
  select.onchange=renderRecord;
  window.game1SocketsLoad=()=>{render();void load();if(tab==='settings')game1OptionsLoad()};
})();
