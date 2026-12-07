/* Database visual selectors; the draft owns assignments, the catalog owns availability. */
(() => {
  const name = m => m.name || m.slug;
  const modelLabel = m => m.modelSlug ? `${name(m)} · ${m.modelSlug}` : name(m);
  const ref = m => `${m.kind}:${m.slug}`;
  function direct(snapshot, row) {
    const explicit = snapshot.balance.monsterModels[row.id];
    if (explicit !== undefined) return snapshot.monsterModels.find(m => m.slug === explicit);
    const key = row.nameEn.toLowerCase();
    const matches = snapshot.monsterModels.filter(m => key && name(m).toLowerCase() === key);
    if(matches.length === 1)return matches[0];
    if(matches.length && matches[0].speciesSlug && matches.every(m=>m.speciesSlug===matches[0].speciesSlug)){
      const first=matches.filter(m=>m.modelVariant===1);if(first.length===1)return first[0];
    }
    return undefined;
  }
  function label(snapshot, row) {
    const model = direct(snapshot, row);
    return model && model.ready !== false ? modelLabel(model) : 'stub';
  }
  function picker(options, value, onChange, title) {
    const select = document.createElement('select');
    select.setAttribute('aria-label', title);
    for (const [id, text] of options) {
      const option = document.createElement('option'); option.value = id; option.textContent = text;
      select.append(option);
    }
    select.value = value;
    select.onchange = () => onChange(select.value);
    return select;
  }
  function renderStub(snapshot, update) {
    const d = snapshot.balance, options = snapshot.stubModels.map(m => [ref(m), `${modelLabel(m)} · ${m.kind}${m.ready === false ? ' · pending' : ''}`]);
    if (!options.some(([id]) => id === d.monsterStub)) options.push([d.monsterStub, `${d.monsterStub} · missing`]);
    const root = document.createElement('div'); root.className = 'db-monster-stub';
    const text = document.createElement('label'); text.textContent = 'Stub model';
    text.append(picker(options, d.monsterStub, value => { d.monsterStub = value; update(); }, 'Stub model'));
    const info = document.createElement('small');
    const model = snapshot.stubModels.find(m => ref(m) === d.monsterStub);
    info.textContent = !model || model.ready === false ? 'Selected stub is not ready. Missing model rows cannot spawn.' : 'Visual only · missing/unready models use this rig and its animations.';
    root.append(text, info); return root;
  }
  function renderModel(snapshot, row, update) {
    const d = snapshot.balance, assigned = d.monsterModels[row.id] || '';
    const automatic = direct({...snapshot, balance:{...d, monsterModels:{}}}, row);
    const autoLabel = automatic && automatic.ready !== false ? `${modelLabel(automatic)} · auto` : 'stub';
    const options = [['', autoLabel], ...snapshot.monsterModels.map(m => [m.slug, modelLabel(m) + (m.ready === false ? ' · stub until ready' : '')])];
    if (assigned && !options.some(([id]) => id === assigned)) options.push([assigned, `stub · ${assigned} missing`]);
    const select = picker(options, assigned, value => {
      if (value) d.monsterModels[row.id] = value; else delete d.monsterModels[row.id];
      update();
    }, `Model · ${row.id}`);
    select.dataset.modelRow = row.id;
    select.title = `${label(snapshot, row)} · ${assigned ? 'explicit assignment' : 'species default _01 / stub'}`;
    return select;
  }
  window.game1MonsterModelEditor = {direct, label, renderStub, renderModel};
})();
