/* Same visual contract and compact mesh rows as Real Estate. The monster's
 * registered texture slots remain the owners of its image assets. */
window.game1MonsterMeshAppearance = (() => {
  const defaults = () => ({appearanceMode:'material',visualMaterial:'Plastic',visualColor:'#FFFFFF',alphaEnabled:false,textureSlot:''});
  function render(host,row,materials,draft,texturePaths,replacing=false,onChange=()=>{}){
    if(!host)return;
    if(replacing || !row){host.innerHTML='<small class="muted">Choose an FBX to inspect and configure its MeshParts.</small>';return;}
    const names=row.meshParts||[];
    if(!names.length){host.innerHTML='<small class="muted">No named visual meshes in the registered FBX report. Register the FBX again to inspect it.</small>';return;}
    const opened=new Set(Array.from(host.querySelectorAll('details[open]'),el=>el.dataset.monsterMesh));
    const slots=new Map((row.textures||[]).map(t=>[t.slot,t.asset_id?`${t.slot} · ${t.asset_id}`:`${t.slot} · not published`]));
    for(const path of texturePaths||[]){
      const slot=path.split(/[\\/]/).pop().replace(/\.[^.]+$/,'').toLowerCase().replace(/[^a-z0-9]+/g,'_').replace(/^_+|_+$/g,'').slice(0,64)||'texture';
      slots.set(slot,`${slot} · selected file`);
    }
    host.innerHTML=`<div class="deco-fbx-report-header"><strong>FBX · ${names.length} visual MeshPart(s)</strong><small>Independent appearance · original rig preserved</small></div>`+names.map(name=>{
      const count=names.filter(n=>n===name).length;
      if(count!==1)return `<small class="muted">${esc(name)} · ambiguous name; rename in FBX before editing</small>`;
      const saved=Object.hasOwn(draft,name)?draft[name]:null;
      const settings=saved||defaults();
      const mode=saved?(settings.appearanceMode==='atlas'?'material_atlas':settings.appearanceMode):'';
      const atlas=mode==='material_atlas';
      return `<details class="real-estate-texture-row" data-monster-mesh="${esc(name)}" ${opened.has(name)?'open':''}>
        <summary class="real-estate-texture-heading"><strong class="real-estate-mesh-name">${esc(name)}</strong><span class="real-estate-mesh-kind">${mode?esc(settings.visualMaterial+' · '+settings.visualColor+(atlas?' · Atlas':'')):'Imported appearance'}</span></summary>
        <div class="real-estate-texture-body"><div class="real-estate-mesh-switches" role="group" aria-label="${esc(name)} mesh appearance">
        <label>Appearance <select data-field="appearanceMode"><option value="" ${!mode?'selected':''}>Imported appearance</option><option value="material" ${mode==='material'?'selected':''}>Material + Color</option><option value="material_atlas" ${atlas?'selected':''}>Material + Color + Atlas</option></select></label>
        <span ${mode?'':'hidden'}><select data-field="visualMaterial" aria-label="${esc(name)} Roblox material">${materials.map(m=>`<option value="${esc(m.id)}" ${settings.visualMaterial===m.id?'selected':''} ${m.requiresTexture&&mode==='material'?'disabled':''}>${esc(m.label)}${m.requiresTexture?' · requires texture':''}</option>`).join('')}</select>
        <input type="color" data-field="visualColor" aria-label="${esc(name)} color" value="${esc(settings.visualColor)}"></span>
        <label ${atlas?'':'hidden'}><input type="checkbox" data-field="alphaEnabled" ${settings.alphaEnabled?'checked':''}> Alpha transparency</label></div>
        <div class="real-estate-texture-owned" ${atlas?'':'hidden'}><label>Atlas <select data-field="textureSlot"><option value="">Choose registered texture…</option>${Array.from(slots,([slot,label])=>`<option value="${esc(slot)}" ${slot===settings.textureSlot?'selected':''}>${esc(label)}</option>`).join('')}</select></label><small class="muted">Atlas takes precedence over the Roblox material texture on a single MeshPart. Use separate meshes for separately visible surfaces.</small></div>
        </div></details>`;
    }).join('');
    for(const el of host.querySelectorAll('[data-monster-mesh]')){
      const name=el.dataset.monsterMesh;
      for(const field of el.querySelectorAll('[data-field]')){
        const update=()=>{
          const key=field.dataset.field;
          const value=field.type==='checkbox'?field.checked:field.value;
          if(key==='appearanceMode'&&!value)delete draft[name];
          else{
            const next={...(Object.hasOwn(draft,name)?draft[name]:defaults()),[key]:value};
            if(next.appearanceMode==='material'){next.alphaEnabled=false;next.textureSlot='';if(next.visualMaterial==='ForceField')next.visualMaterial='Plastic';}
            if(next.appearanceMode==='material_atlas'&&!next.textureSlot&&slots.size===1)next.textureSlot=slots.keys().next().value;
            Object.defineProperty(draft,name,{value:next,writable:true,configurable:true,enumerable:true});
          }
          if(key==='visualColor'||key==='visualMaterial'){
            const current=draft[name];el.querySelector('.real-estate-mesh-kind').textContent=current.visualMaterial+' · '+current.visualColor+(current.appearanceMode==='material_atlas'?' · Atlas':'');
          }else render(host,row,materials,draft,texturePaths,replacing,onChange);
          onChange();
        };
        if(field.type==='color')field.oninput=update;else field.onchange=update;
      }
    }
  }
  return Object.freeze({render});
})();
