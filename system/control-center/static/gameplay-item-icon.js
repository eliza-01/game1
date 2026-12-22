/* Shared cropped inventory asset preview for authored gameplay item pickers. */
(() => {
  let load;
  const ownerAtlases=new WeakMap();
  function library() {
    return load ||= request('/api/interface-icons/library').then(data => {
      if (!Array.isArray(data?.atlases) || !data.atlases.length) throw Error('Image atlas not available');
      return data;
    }).catch(error => { load=null; throw error; });
  }

  function sprite(owner,key,source,size=28,className='gameplay-item-icon') {
    const icon=document.createElement('span');
    icon.className=className;
    icon.setAttribute('aria-hidden','true');
    icon.style.width=icon.style.height=size+'px';
    icon.style.backgroundColor='#000';
    const base=source?.atlases?.[0], fallback=source?.defaults?.[key];
    const ref=key && (source?.assignments?.[key] || (base && fallback ? {atlas:base.name,sprite:fallback} : null));
    const atlas=ref && source.atlases.find(row=>row.name===ref.atlas);
    const rect=atlas?.atlas?.sprites?.[ref?.sprite];
    if (!rect || !/^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(atlas.preview || '')) return icon;
    const [x,y]=rect.offset, [w,h]=rect.size, aw=atlas.atlas.width, ah=atlas.atlas.height;
    if (![x,y,w,h,aw,ah].every(Number.isFinite) || Math.min(w,h,aw,ah)<=0 || Math.min(x,y)<0) return icon;
    const name=atlas.name;
    if (!/^[a-zA-Z0-9_.-]+$/.test(name)) return icon;
    const keyName='--gameplay-item-atlas-'+name.replaceAll('.','-');
    let cached=ownerAtlases.get(owner);
    if (!cached) { cached=new Map(); ownerAtlases.set(owner,cached); }
    if (cached.get(name)!==atlas.preview) {
      owner.style.setProperty(keyName,'url("'+atlas.preview+'")');
      cached.set(name,atlas.preview);
    }
    const scale=size/Math.max(w,h);
    icon.style.width=w*scale+'px'; icon.style.height=h*scale+'px';
    icon.style.backgroundImage='var('+keyName+')';
    icon.style.backgroundSize=aw*scale+'px '+ah*scale+'px';
    icon.style.backgroundPosition=-x*scale+'px '+-y*scale+'px';
    icon.style.backgroundColor='';
    return icon;
  }

  window.Game1GameplayItemIcon=Object.freeze({library,sprite});
})();
