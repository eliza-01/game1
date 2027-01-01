/* Same visual contract and compact mesh rows as Real Estate. The monster's
 * registered texture slots remain the owners of its image assets. */
window.game1MonsterMeshAppearance = (() => {
  const defaults = () => ({appearanceMode:'material',visualMaterial:'Plastic',visualColor:'#FFFFFF',alphaEnabled:false,textureSlot:''});
  function render(host,row,materials,draft,texturePaths,replacing=false,onChange=()=>{},catalog=[],monsters=[],catalogError="",options={}){
    if(!host)return;
    if(replacing || !row){host.innerHTML='<small class="muted">Choose an FBX to inspect and configure its MeshParts.</small>';return;}
    const names=row.meshParts||[];
    const inheritLabel=options.inheritLabel||"Imported appearance";
    const initial=name=>{const values={...defaults(),...(options.inheritedSettings?.[name]||{})};delete values.doubleSided;return values;};
    if(!names.length){host.innerHTML='<small class="muted">No named visual meshes in the registered FBX report. Register the FBX again to inspect it.</small>';return;}
    const opened=new Set(Array.from(host.querySelectorAll('details[open]'),el=>el.dataset.monsterMesh));
    const favorite=v=>window.game1AtlasFavorites?.favorite(v)??Boolean(v.favorite);
    const favorites=new Map();
    const activeSlots=new Set(row.activeTextureSlots||[]);
    const slots=new Map((row.textures||[]).map(t=>[t.slot,`${activeSlots.has(t.slot)?'Active · ':''}${t.filename||t.slot} · ${t.asset_id||'not published'}${t.sharedAtlasVariantId&&t.synced_revision<t.revision?' · Sync required':''}`]));
    const selectedFiles=new Set();
    for(const path of texturePaths||[]){
      const slot=path.split(/[\\/]/).pop().replace(/\.[^.]+$/,'').toLowerCase().replace(/[^a-z0-9]+/g,'_').replace(/^_+|_+$/g,'').slice(0,64)||'texture';
      selectedFiles.add(slot);
      slots.set(slot,`${slot} · selected file`);
    }
    const shared=new Map(),legacy=new Map();
    const ownIds=new Set((row.textures||[]).map(t=>String(t.asset_id||'')));
    const indexedIds=new Set();
    for(const family of catalog)for(const v of family.variants||[]){
      if(!v.current||!v.published_id||v.retired)continue;
      indexedIds.add(String(v.published_id));
      if(ownIds.has(String(v.published_id))){
        if(favorite(v))for(const t of row.textures||[]){
          if(String(t.asset_id)===String(v.published_id)&&t.sha256&&t.sha256===t.published_sha256&&!selectedFiles.has(t.slot))favorites.set(t.slot,`★ ${slots.get(t.slot)}`);
        }
      }else{
        const key=`shared:${v.id}:${v.published_id}`,label=`${v.filename} · ${v.published_id}`;
        if(favorite(v))favorites.set(key,`★ ${label}`);else shared.set(key,label);
      }
    }
    for(const model of monsters)for(const t of model.textures||[]){
      if(!t.asset_id||!t.sha256||t.sha256!==t.published_sha256||ownIds.has(String(t.asset_id))||indexedIds.has(String(t.asset_id)))continue;
      legacy.set(`legacy:${model.slug}:${t.slot}:${t.asset_id}`,`${model.name_en} · ${t.filename||t.slot} · ${t.asset_id}`);
    }
    const choices=new Map([...slots,...shared,...legacy,...favorites]);
    const regularSlots=new Map([...slots].filter(([key])=>!favorites.has(key)));
    const group=(label,items,selected)=>items.size?`<optgroup label="${esc(label)}">${Array.from(items,([slot,label])=>`<option value="${esc(slot)}" ${slot===selected?'selected':''}>${esc(label)}</option>`).join('')}</optgroup>`:'';
    host.innerHTML=`<div class="deco-fbx-report-header"><strong>FBX · ${names.length} visual MeshPart(s)</strong><small>Independent appearance · original rig preserved</small></div>`+names.map(name=>{
      const count=names.filter(n=>n===name).length;
      if(count!==1)return `<small class="muted">${esc(name)} · ambiguous name; rename in FBX before editing</small>`;
      const saved=Object.hasOwn(draft,name)?draft[name]:null;
      const settings={...initial(name),...saved};
      const mode=saved&&saved.appearanceMode!=='imported'?(settings.appearanceMode==='atlas'?'material_atlas':settings.appearanceMode):'';
      const sided=typeof settings.doubleSided==='boolean'?String(settings.doubleSided):'';
      const atlas=mode==='material_atlas';
      return `<details class="real-estate-texture-row" data-monster-mesh="${esc(name)}" ${opened.has(name)?'open':''}>
        <summary class="real-estate-texture-heading"><strong class="real-estate-mesh-name">${esc(name)}</strong><span class="real-estate-mesh-kind">${mode?esc(settings.visualMaterial+' · '+settings.visualColor+(atlas?' · Atlas':'')):esc(inheritLabel)}</span></summary>
        <div class="real-estate-texture-body"><div class="real-estate-mesh-switches" role="group" aria-label="${esc(name)} mesh appearance">
        <label>Appearance <select data-field="appearanceMode"><option value="" ${!mode?'selected':''}>${esc(inheritLabel)}</option><option value="material" ${mode==='material'?'selected':''}>Material + Color</option><option value="material_atlas" ${atlas?'selected':''}>Material + Color + Atlas</option></select></label>
        <span ${mode?'':'hidden'}><select data-field="visualMaterial" aria-label="${esc(name)} Roblox material">${materials.map(m=>`<option value="${esc(m.id)}" ${settings.visualMaterial===m.id?'selected':''} ${m.requiresTexture&&mode==='material'?'disabled':''}>${esc(m.label)}${m.requiresTexture?' · requires texture':''}</option>`).join('')}</select>
        <input type="color" data-field="visualColor" aria-label="${esc(name)} color" value="${esc(settings.visualColor)}"></span>
        <label>DoubleSided <select data-field="doubleSided" aria-label="${esc(name)} DoubleSided"><option value="" ${!sided?'selected':''}>${esc(options.inheritLabel?"Base":"Imported")}</option><option value="true" ${sided==='true'?'selected':''}>On</option><option value="false" ${sided==='false'?'selected':''}>Off</option></select></label>
        <label ${atlas?'':'hidden'}><input type="checkbox" data-field="alphaEnabled" ${settings.alphaEnabled?'checked':''}> Alpha transparency</label></div>
        <div class="real-estate-texture-owned monster-atlas-choice" ${atlas?'':'hidden'}><label>Atlas <select data-field="textureSlot" aria-label="${esc(name)} atlas"><option value="">Choose registered atlas…</option>${settings.textureSlot&&!choices.has(settings.textureSlot)?`<option selected value="${esc(settings.textureSlot)}">Unavailable · ${esc(settings.textureSlot)}</option>`:''}${group('★ Favorites',favorites,settings.textureSlot)}${group('This model / selected files',regularSlots,settings.textureSlot)}${group('Shared Atlas Registry',shared,settings.textureSlot)}${group('Published monster atlases',legacy,settings.textureSlot)}</select></label><small class="muted">${catalogError?`Atlas Registry unavailable: ${esc(catalogError)}`:choices.size?'Select an existing Image ID without republishing.':'No published atlases or selected local files.'}</small></div>
        </div></details>`;
    }).join('');
    for(const el of host.querySelectorAll('[data-monster-mesh]')){
      const name=el.dataset.monsterMesh;
      window.game1MaterialPicker?.mount(el.querySelector('[data-field="visualMaterial"]'));
      for(const field of el.querySelectorAll('[data-field]')){
        const update=()=>{
          const key=field.dataset.field;
          const value=field.type==='checkbox'?field.checked:field.value;
          const prior=Object.hasOwn(draft,name)?draft[name]:{appearanceMode:'imported'};
          const next={...initial(name),...prior};
          if(key==='appearanceMode')next.appearanceMode=value||'imported';
          else if(key==='doubleSided'){
            if(value==='')delete next.doubleSided;else next.doubleSided=value==='true';
          }else next[key]=value;
          if(next.appearanceMode==='imported'){
            if(typeof next.doubleSided==='boolean')Object.defineProperty(draft,name,{value:{appearanceMode:'imported',doubleSided:next.doubleSided},writable:true,configurable:true,enumerable:true});
            else delete draft[name];
          }else{
            if(next.appearanceMode==='material'){next.alphaEnabled=false;next.textureSlot='';if(next.visualMaterial==='ForceField')next.visualMaterial='Plastic';}
            if(key==='appearanceMode'&&next.appearanceMode==='material_atlas'&&!next.textureSlot&&slots.size===1)next.textureSlot=slots.keys().next().value;
            Object.defineProperty(draft,name,{value:next,writable:true,configurable:true,enumerable:true});
          }
          if(key==='visualColor'||key==='visualMaterial'){
            const current=draft[name];el.querySelector('.real-estate-mesh-kind').textContent=current.visualMaterial+' · '+current.visualColor+(current.appearanceMode==='material_atlas'?' · Atlas':'');
          }else render(host,row,materials,draft,texturePaths,replacing,onChange,catalog,monsters,catalogError,options);
          onChange();
        };
        if(field.type==='color')field.oninput=update;else field.onchange=update;
      }
    }
  }
  return Object.freeze({render});
})();
