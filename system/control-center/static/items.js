/* One catalog owner. The editor never writes inventory or gameplay state. */
(() => {
  const el = id => document.getElementById('items-' + id);
  let snapshot = null, selected = null, busy = false, dirty = false, fishSpecies = new Map();
  const form = el('form');
  const field = name => form.elements.namedItem(name);
  const current = () => snapshot?.items.find(row => row.id === selected);
  const isWallet = item => item?.kind === 'currency' && item.subtype !== 'stack';
  const registeredView = () => snapshot?.options?.runtimeCatalogVersion === 2;
  const registeredReady = () => registeredView() && snapshot?.options?.runtimeProjectionReady === true;
  const statuses = {
    unpublished: 'Unpublished', changes: 'Published · draft changes',
    published: 'Published', retired: 'Retired',
  };
  const publicationOf = item => item.retired ? 'retired'
    : item.publishedRevision == null ? 'unpublished' : item.draftRevision == null ? 'published' : 'changes';

  const headers = new Map([...el('head').cells].map(cell => [cell.dataset.column, cell]));
  const defaultOrder = [...headers.keys()];
  const columnsKey = 'game1.items.columns.v1';
  const columnControls = new Map();
  let columnOrder = loadColumnOrder();

  function loadColumnOrder() {
    try {
      const saved = JSON.parse(localStorage.getItem(columnsKey));
      if (Array.isArray(saved)) {
        return [...new Set([...saved.filter(id => headers.has(id)), ...defaultOrder])];
      }
    } catch { /* Use the default when storage is unavailable or malformed. */ }
    return [...defaultOrder];
  }

  function applyColumnOrder(persist = false) {
    for (const [index, id] of columnOrder.entries()) {
      el('head').append(headers.get(id));
      const {row, up, down} = columnControls.get(id);
      up.setAttribute('aria-disabled', String(index === 0));
      down.setAttribute('aria-disabled', String(index === columnOrder.length - 1));
      el('column-order').append(row);
    }
    if (persist) {
      try { localStorage.setItem(columnsKey, JSON.stringify(columnOrder)); }
      catch { /* The new order still applies until the page closes. */ }
    }
    if (snapshot) render();
  }

  function initColumns() {
    for (const [id, header] of headers) {
      const row = document.createElement('li');
      const controls = document.createElement('div');
      const name = document.createElement('span');
      name.textContent = header.textContent;
      const move = (offset, direction, glyph) => {
        const button = document.createElement('button');
        button.type = 'button';
        button.textContent = glyph;
        button.setAttribute('aria-label', 'Move ' + name.textContent + ' ' + direction);
        button.onclick = () => {
          const index = columnOrder.indexOf(id);
          const target = index + offset;
          if (target < 0 || target >= columnOrder.length) return;
          [columnOrder[index], columnOrder[target]] = [columnOrder[target], columnOrder[index]];
          applyColumnOrder(true);
          button.focus();
        };
        return button;
      };
      const up = move(-1, 'up', '↑');
      const down = move(1, 'down', '↓');
      controls.append(name, up, down);
      row.append(controls);
      columnControls.set(id, {row, up, down});
    }
    el('columns-reset').onclick = () => {
      columnOrder = [...defaultOrder];
      applyColumnOrder(true);
    };
    applyColumnOrder();
  }

  function ensureWeaponTypeUi() {
    const toolbar = el('filter-kind').parentElement;
    if (!el('filter-combat-type')) {
      const select = document.createElement('select');
      select.id = 'items-filter-combat-type';
      select.setAttribute('aria-label', 'Filter by equipment type');
      select.innerHTML = '<option value="">All equipment types</option>';
      select.onchange = () => { if (snapshot) render(); };
      toolbar.insertBefore(select, el('filter-status'));
    }
    if (!document.getElementById('items-combat-type')) {
      const balance = document.getElementById('items-balance');
      if (balance) {
        const label = document.createElement('label'); label.id = 'items-combat-type';
        label.hidden = true; label.textContent = 'Profile type';
        const input = document.createElement('input'); input.name = 'combatType';
        input.readOnly = true; input.tabIndex = -1; input.placeholder = 'from balance profile';
        label.append(input); balance.after(label);
      }
    }
  }
  function profileType(row) {
    return snapshot?.options?.profileTypes?.[row?.balanceId] || row?.balance?.type || '';
  }
  function showFields() {
    const kind = field('kind').value;
    const equipment = kind === 'weapon' || kind === 'tool' || kind === 'armor';
    const currency = kind === 'currency';
    if (equipment) {
      const previous = field('balanceId').value;
      const avail = (snapshot?.options?.profiles || []).filter(id => kind === 'armor' ? snapshot?.options?.profileKinds?.[id] === 'armor' : snapshot?.options?.profileKinds?.[id] !== 'armor' && (kind === 'tool' || snapshot?.options?.profileKinds?.[id] !== 'tool'));
      const previousModel=field('modelSlug').value;
      const modelChoices=kind==='armor'?Object.keys(snapshot?.options?.armorSets||{}):snapshot?.options?.models||[];
      options('modelSlug',['',...modelChoices],id=>id?(kind==='armor'?(snapshot.options.armorSets[id].name+' / '+Object.keys(snapshot.options.armorSets[id].archetypes).join(', ')):id):kind==='armor'?'Choose armor set':'No model selected');
      field('modelSlug').value=modelChoices.includes(previousModel)?previousModel:'';
      options('balanceId', ['', ...avail], id => id ? [id, snapshot.options.profileTypes?.[id], snapshot.options.profileGrades?.[id]].filter(Boolean).join(' / ') : 'No balance profile selected');
      field('balanceId').value = avail.includes(previous) ? previous : '';
    }
    el('subtype').hidden = equipment || currency;
    el('model').hidden = !equipment;
    if(el('model').firstChild?.nodeType===3)el('model').firstChild.textContent=kind==='armor'?'Armor set':'Model';
    el('balance').hidden = !equipment;
    el('usable').hidden = equipment || currency;
    el('use-hp').hidden = equipment || currency || !field('usable').checked;
    const typeField = document.getElementById('items-combat-type');
    if (typeField) {
      typeField.hidden = !equipment;
      const id = field('balanceId').value;
      const row = current();
      typeField.querySelector('input').value = id
        ? snapshot?.options?.profileTypes?.[id] || (row?.balanceId === id ? row?.balance?.type : '') || 'profile not found'
        : 'No balance profile selected';
    }
    field('maxStack').readOnly = equipment;
    if (equipment) field('maxStack').value = 1;
  }
  const status = (message, error = false) => {
    el('status').textContent = message;
    el('status').classList.toggle('danger', error);
  };
  function locked(value) {
    busy = value;
    el('refresh').disabled = value;
    el('unpublished').disabled = value || !snapshot;
    el('new').disabled = value || !snapshot;
    const row = current();
    const wallet = isWallet(row);
    el('save').disabled = value || !snapshot || !!row?.retired || wallet;
    el('publish').disabled = value || dirty || !row?.draftRevision || row?.use?.effect === 'pending' || row?.kind === 'currency';
    el('publish').title = wallet ? 'Historical wallet reference; not in the inventory'
      : row?.kind === 'currency' ? 'Registered stack; no publish step required'
      : row?.use?.effect === 'pending' ? 'Set a use effect before publishing' : '';
    el('retire').disabled = value || dirty || !row || (!registeredReady() && !row.publishedRevision) || !!row.retired;
    form.querySelectorAll('input,select,textarea').forEach(node => { node.disabled = value || !!row?.retired || wallet; });
    field('kind').disabled ||= !!row;
    field('slug').readOnly = selected !== null;
    field('restoreHp').disabled ||= field('kind').value !== 'material' || !field('usable').checked;
    el('rows').querySelectorAll('button').forEach(node => { node.disabled = value; });
  }
  function reset(row) {
    selected = row?.id ?? null;
    el('editor-title').textContent = row ? `Edit · ${row.sku}` : 'Register item';
    field('slug').readOnly = !!row;
    options('modelSlug',['',...(snapshot.options.models||[]),...Object.keys(snapshot.options.armorSets||{})]);
    options('balanceId',['',...(snapshot.options.profiles||[])]);
    for (const name of ['slug','name','description','kind','subtype','modelSlug','balanceId','iconKey','weightGrams','referencePrice','maxStack']) {
      const defaults = {kind:'material',subtype:'raw',iconKey:'',weightGrams:100,referencePrice:1,maxStack:200};
      field(name).value = row?.[name] ?? defaults[name] ?? '';
    }
    if (row?.kind !== 'material') field('subtype').value = 'raw';
    field('usable').checked = !!row?.use;
    field('restoreHp').value = row?.use?.amount ?? '';
    field('restoreHp').max = snapshot.options.maxRestoreHp;
    for (const key of snapshot.options.permissions) field(key).checked = row?.permissions[key] ?? true;
    form.hidden = false;
    dirty = false;
    showFields();
    locked(false);
  }
  function render() {
    const query = el('search').value.trim().toLowerCase();
    const kind = el('filter-kind').value;
    const publication = el('filter-status').value;
    const combatType = el('filter-combat-type')?.value || '';
    const rows = document.createDocumentFragment();
    let unpublished = 0;
    el('count').textContent = snapshot.items.length;
    for (const item of [...snapshot.items].sort((a, b) => a.sku.localeCompare(b.sku, undefined, {numeric:true}))) {
      const state = publicationOf(item);
      if (state === 'unpublished') unpublished++;
      const fish = fishSpecies.get(item.slug);
      if ((kind && (kind === 'fish' ? !fish : kind !== item.kind)) || (publication && publication !== state)) continue;
      if (combatType && profileType(item) !== combatType) continue;
      if (query && !`${item.sku} ${item.id} ${item.name} ${item.slug} ${item.subtype}`.toLowerCase().includes(query)) continue;
      const tr = document.createElement('tr');
      tr.classList.toggle('active', item.id === selected);
      const values = {
        sku: item.sku, kind: item.kind === 'currency' ? (isWallet(item) ? 'Currency / Wallet' : 'Currency / Stack')
          : fish ? 'Fish' : item.kind === 'material' ? `Material / ${item.subtype}` : item.kind,
        weaponType: profileType(item) || '- ', grade: item.balance?.grade?.code || '-', status: state !== 'retired' && registeredView()
          ? (isWallet(item) ? 'Historical reference' : registeredReady() ? 'Registered' : 'Export pending') : statuses[state], weight: `${item.weightGrams} g`,
        value: isWallet(item) ? '-' : item.referencePrice,
        stack: isWallet(item) ? '-' : item.maxStack, icon: item.iconKey || '-',
        use: isWallet(item) ? 'Wallet only' : item.use?.effect === 'pending' ? 'Effect pending' : item.use ? 'Restore HP' : '-',
      };
      for (const id of columnOrder) {
        const td = document.createElement('td');
        td.dataset.column = id;
        if (id === 'item') {
          const name = document.createElement('span'); name.textContent = item.name;
          const slug = document.createElement('small'); slug.className = 'muted'; slug.textContent = item.slug;
          td.append(name, slug);
        } else if (id === 'actions') {
          const button = document.createElement('button');
          button.type = 'button'; button.textContent = 'Edit'; button.disabled = busy;
          button.onclick = () => { if (!busy && (!dirty || confirm('Discard unsaved item changes?'))) { reset(item); render(); } };
          td.append(button);
        } else {
          td.textContent = values[id];
          if (id === 'sku') td.title = `Item ID: ${item.id}`;
        }
        tr.append(td);
      }
      rows.append(tr);
    }
    if (!rows.childElementCount) {
      const tr = document.createElement('tr');
      const td = document.createElement('td');
      td.textContent = 'No matching items';
      td.colSpan = columnOrder.length;
      tr.append(td);
      rows.append(tr);
    }
    el('rows').replaceChildren(rows);
    const quick = el('unpublished');
    quick.textContent = `${registeredView() ? 'Without optional approvals' : 'Unpublished'} (${unpublished})`;
    const draftChoice = el('filter-status').querySelector('option[value="unpublished"]');
    if (draftChoice) draftChoice.textContent = registeredView() ? 'Without optional approvals' : 'Unpublished';
    quick.setAttribute('aria-pressed', String(publication === 'unpublished'));
    quick.classList.toggle('primary', publication === 'unpublished');
  }

  function options(name, values, format = x => x) {
    field(name).replaceChildren(...values.map(value => {
      const option = document.createElement('option'); option.value = value; option.textContent = format(value); return option;
    }));
  }
  function iconOptions() {
    const select = field('iconKey');
    const groups = snapshot.options.iconGroups || {};
    const nodes = [new Option('Unassigned', '')];
    for (const [group, keys] of Object.entries(groups)) {
      const optgroup = document.createElement('optgroup');
      optgroup.label = group;
      for (const key of keys) optgroup.append(new Option(key, key));
      nodes.push(optgroup);
    }
    if (!groups.Currency && snapshot.items.some(row => row.kind === 'currency' && row.iconKey === 'Coins')) {
      nodes.push(new Option('Coins', 'Coins'));
    }
    select.replaceChildren(...nodes);
  }
  async function load(force = false) {
    if (busy || (dirty && !force)) return;
    locked(true);
    try {
      ensureWeaponTypeUi();
      const [catalog, species] = await Promise.all([request('/api/items'), request('/api/fish-species').catch(()=>null)]);
      snapshot = catalog;
      if (species) fishSpecies = new Map(species.species.map(row=>[row.id,row]));
      const types = [...new Set(snapshot.items.map(profileType).filter(Boolean))].sort();
      const typeFilter = el('filter-combat-type');
      const activeType = typeFilter.value;
      typeFilter.replaceChildren(new Option('All equipment types', ''), ...types.map(type => new Option(type, type)));
      if (types.includes(activeType)) typeFilter.value = activeType;
      const kinds = new Set(snapshot.options.kinds);
      if (snapshot.items.some(row => row.kind === 'currency')) kinds.add('currency');
      options('kind', [...kinds]);
      const reference = field('kind').querySelector('option[value="currency"]');
      if (reference) reference.disabled = true;
      options('subtype', snapshot.options.subtypes);
      options('modelSlug', ['', ...snapshot.options.models], key => key
        ? [key, snapshot.options.modelTypes?.[key]].filter(Boolean).join(' / ') : 'No model selected');
      options('balanceId', ['', ...snapshot.options.profiles], key => key
        ? [key, snapshot.options.profileTypes?.[key]].filter(Boolean).join(' / ') : 'No balance profile selected');
      iconOptions();
      reset(snapshot.items.find(x => x.id === selected) || snapshot.items[0]);
      render(); status('Catalog revision ' + snapshot.revision);
    } catch (error) { status(error.message, true); }
    finally { locked(false); }
  }
  form.addEventListener('input', () => { dirty = true; showFields(); locked(false); });
  form.addEventListener('submit', async event => {
    event.preventDefault();
    if (!snapshot || busy || isWallet(current()) || !form.reportValidity()) return;
    const item = {kind:field('kind').value, permissions:{}};
    for (const key of ['slug','name','description','subtype','iconKey']) item[key] = field(key).value;
    if (item.kind === 'currency') {
      if (current()?.subtype !== 'stack') return;
      item.subtype = 'stack';
    } else if (item.kind !== 'material') {
      item.subtype = 'equipment';
      item.modelSlug = field('modelSlug').value;
      item.balanceId = field('balanceId').value;
    } else if (field('usable').checked) {
      item.use = field('restoreHp').value === '' ? {effect:'pending'}
        : {effect:'restore_hp', amount:field('restoreHp').valueAsNumber};
    }
    for (const key of ['weightGrams','referencePrice','maxStack']) item[key] = field(key).valueAsNumber;
    for (const key of snapshot.options.permissions) item.permissions[key] = field(key).checked;
    locked(true);
    try {
      snapshot = await request('/api/items', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({revision:snapshot.revision,id:selected,item})});
      reset(snapshot.items.find(x => x.id === snapshot.savedId));
      render();
      status(snapshot.exportWarning || (registeredView()
        ? registeredReady() ? 'Saved. Available after Sync / Play.' : 'Saved. Runtime export pending.'
        : 'Draft saved'), !!snapshot.exportWarning);
    } catch (error) { status(error.message, true); }
    finally { locked(false); }
  });
  async function changePublication(action, message) {
    if (busy || dirty || !current() || !confirm(message)) return;
    locked(true);
    try {
      snapshot = await request('/api/items/' + action, {method:'POST',
        headers:{'Content-Type':'application/json'},
        body:JSON.stringify({revision:snapshot.revision,id:selected})});
      reset(current());
      render();
      status(snapshot.exportWarning || (action === 'publish' ? 'Published' : 'Retired'),
        !!snapshot.exportWarning);
    } catch (error) { status(error.message, true); }
    finally { locked(false); }
  }
  el('publish').onclick = () => changePublication('publish', 'Publish this item revision?');
  el('retire').onclick = () => changePublication('retire', 'Retire this item from future grants?');
  el('new').onclick = () => { if (!busy && snapshot && (!dirty || confirm('Discard unsaved item changes?'))) { reset(null); render(); field('slug').focus(); } };
  el('refresh').onclick = () => { if (!dirty || confirm('Discard unsaved item changes?')) load(true); };
  el('unpublished').onclick = () => {
    if (!snapshot) return;
    const filter = el('filter-status');
    filter.value = filter.value === 'unpublished' ? '' : 'unpublished';
    render();
  };
  el('search').oninput = () => { if (snapshot) render(); };
  for (const id of ['filter-kind', 'filter-status']) {
    el(id).onchange = () => { if (snapshot) render(); };
  }
  ensureWeaponTypeUi();
  initColumns();
  window.game1ItemsLoad = load;
  window.game1ItemsOpen = id => {
    if (busy || (dirty && !confirm('Discard unsaved item changes?'))) return;
    selected = id;
    dirty = false;
    el('search').value = '';
    el('filter-kind').value = '';
    el('filter-combat-type').value = '';
    el('filter-status').value = '';
    document.getElementById('nav-items').click();
  };
})();
