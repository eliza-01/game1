(() => {
  const panels = ['gameplay', 'monsters', 'buffs'];
  const key = 'game1.interface.section.v1';
  const loaded = new Set();
  const cardFor = (name, icon) => {
    const card = document.createElement('div');
    card.style.cssText = 'border:1px solid var(--line,#48505a);border-radius:8px;padding:8px;display:grid;justify-items:center;gap:6px';
    const caption = document.createElement('small');
    caption.textContent = name;
    card.append(icon, caption);
    return card;
  };
  // The atlas is shared with the model registry; no second icon catalog.
  window.game1MonsterPortrait = (data, name, size=32) => {
    const icon = document.createElement('span');
    const tile=data?.tiles?.find(t=>t.name===name)||data?.tiles?.find(t=>t.name==='Unknown');
    icon.style.cssText=`display:block;width:${size}px;height:${size}px;flex:none;image-rendering:pixelated`;
    if(tile){const scale=size/data.tileSize;icon.style.cssText+=`;background-image:url(monster-icons/atlas.png);background-size:${data.width*scale}px ${data.height*scale}px;background-position:-${tile.x*scale}px -${tile.y*scale}px`}
    else icon.textContent='—';
    icon.title=name||'Unknown';return icon;
  };
  const monsterTile = (data, tile) => cardFor(tile.name,window.game1MonsterPortrait(data,tile.name,64));
  const buffTile = (data, tile) => {
    const icon = document.createElement('span');
    icon.style.cssText = `display:grid;place-items:center;box-sizing:border-box;width:64px;height:64px;border-radius:4px;background:#1a1d25;border:2px solid ${tile.color}`;
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = data.tileSize;
    canvas.style.cssText = 'width:72%;height:72%;image-rendering:pixelated';
    const ctx = canvas.getContext('2d');
    if (!ctx) throw Error('Canvas unavailable');
    ctx.fillStyle = tile.color;
    tile.mask.forEach((line, y) => [...line].forEach((pixel, x) => {
      if (pixel === '#') ctx.fillRect(x, y, 1, 1);
    }));
    icon.append(canvas);
    return cardFor(`${tile.name} · ${tile.grade}`, icon);
  };
  const node = id => document.getElementById(`gameplay-atlas-${id}`);
  let gameplayBusy = false;
  let gameplayData = null;
  const controls = () => {
    node('publish').disabled = gameplayBusy || !gameplayData || gameplayData.conflict || gameplayData.review.replacementRequired || Boolean(gameplayData.publication?.current);
    node('refresh').disabled = gameplayBusy;
  };
  const drawGameplay = (data) => {
    gameplayData = data;
    const {atlas, review, publication} = data;
    node('filename').textContent = review.filename;
    node('meta').textContent = `${atlas.width} × ${atlas.height} px · ${Object.keys(atlas.sprites).length} icons · ${atlas.cell} px / cell`;
    node('id').value = publication?.assetId || '';
    node('moderation').textContent = publication?.assetId ? `Moderation: ${publication.moderationState || 'not reported'}` : '';
    node('state').textContent = data.conflict ? 'Source conflict' : publication?.current ? (publication.moderationState === 'Approved' ? 'Approved · check DEV access' : 'Published · moderation not confirmed') : 'Not published';
    node('preview').src = data.preview;
    node('preview').hidden = false;
    node('tiles').style.setProperty('--gameplay-atlas-image', `url("${data.preview}")`);
    node('tiles').replaceChildren(...Object.entries(atlas.sprites).map(([name, rect]) => {
      const icon = document.createElement('span');
      const [x,y] = rect.offset, [w,h] = rect.size;
      const scale = 64 / Math.max(w,h);
      icon.style.cssText = `display:block;width:${w*scale}px;height:${h*scale}px;background-size:${atlas.width*scale}px ${atlas.height*scale}px;background-position:-${x*scale}px -${y*scale}px;background-repeat:no-repeat`;
      icon.style.backgroundImage = 'var(--gameplay-atlas-image)';
      return cardFor(name, icon);
    }));
    controls();
  };
  async function refreshGameplay(message = '') {
    drawGameplay(await request('/api/interface-icons/gameplay', {cache:'no-store'}));
    node('status').textContent = message || (gameplayData.conflict ? 'Source differs from the registered variant. Use a new atlas version; no automatic replacement.' : '');
  }
  async function runGameplay(task) {
    if (gameplayBusy) return;
    gameplayBusy = true; controls();
    try { await task(); }
    catch (error) { gameplayData = null; node('status').textContent = error.message + ' · Refresh to check the recorded publication before retrying.'; }
    finally { gameplayBusy = false; controls(); }
  }
  node('refresh').onclick = () => runGameplay(async () => {
    await refreshGameplay();
    if (!gameplayData.publication?.current) return;
    node('status').textContent = 'Checking existing Image in Roblox (no upload)…';
    const result = await request('/api/texture-atlases/gameplay-moderation', {
      method:'POST', headers:{'Content-Type':'application/json'}, body:'{}',
    });
    drawGameplay(result);
    node('status').textContent = result.publication.moderationState === 'Approved'
      ? 'Roblox Approved. If missing in DEV, verify this Image is permitted for the DEV experience in Creator Dashboard. No new upload required.'
      : `Roblox moderation: ${result.publication.moderationState}. Published players may not see this image yet. Do not republish the same atlas.`;
  });
  node('publish').onclick = () => runGameplay(async () => {
    const plan = gameplayData?.review;
    if (!plan || gameplayData.conflict || plan.replacementRequired || gameplayData.publication?.current) return;
    node('status').textContent = 'Publishing via Atlas Registry…';
    const result = await request('/api/texture-atlases/publish-reviewed', {
      method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({
        sourcePath:plan.sourcePath,sha256:plan.sha256,
        expectedVariantId:plan.existing?.id || 0,expectedPublishedId:plan.existing?.publishedId || '',
        approveReplacement:false,
      }),
    });
    node('id').value = result.publishedAssetId || '';
    await refreshGameplay([result.exportWarnings?.length ? 'Image ID recorded. Check export warnings.' : 'Image ID recorded. Runtime registry exported; sync Rojo and restart Play.', ...(result.exportWarnings || [])].join(' · '));
  });
  const load = (section) => {
    if (section === 'gameplay') { runGameplay(() => refreshGameplay()); return; }
    if (loaded.has(section)) return;
    const monsters = section === 'monsters';
    const host = document.getElementById(monsters ? 'monster-icon-atlas-preview' : 'buff-icon-preview');
    if (!host) return;
    loaded.add(section);
    fetch(monsters ? 'monster-icons/catalog.json' : 'buff-icons/catalog.json?v=547', {cache:'no-store'})
      .then(r => { if (!r.ok) throw Error(r.status); return r.json(); })
      .then(data => host.replaceChildren(...data.tiles.map(tile => monsters ? monsterTile(data, tile) : buffTile(data, tile))))
      .catch(err => { loaded.delete(section); host.textContent = 'Icon catalog unavailable: ' + err.message; });
  };
  const open = (section) => {
    for (const id of panels) {
      const active = id === section;
      const button = document.getElementById(`interface-nav-${id}`);
      document.getElementById(`interface-${id}-panel`).hidden = !active;
      button.classList.toggle('primary', active);
      button.setAttribute('aria-pressed', String(active));
    }
    try { localStorage.setItem(key, section); } catch {}
    load(section);
  };
  if (!document.getElementById('interface-nav-monsters')) return;
  for (const id of panels) document.getElementById(`interface-nav-${id}`).addEventListener('click', () => open(id));
  let initial = 'gameplay';
  try { const saved = localStorage.getItem(key); if (panels.includes(saved)) initial = saved; } catch {}
  open(initial);
})();
