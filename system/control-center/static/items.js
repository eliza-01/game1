/* One catalog owner. The editor never writes inventory or gameplay state. */
(() => {
  const el = id => document.getElementById('items-' + id);
  let snapshot = null, selected = null, busy = false, dirty = false;
  const form = el('form');
  const field = name => form.elements.namedItem(name);
  const current = () => snapshot?.items.find(row => row.id === selected);
  function ensureWeaponTypeUi() {
    const toolbar = el('filter-kind').parentElement;
    if (!el('filter-combat-type')) {
      const select = document.createElement('select');
      select.id = 'items-filter-combat-type';
      select.setAttribute('aria-label', 'Filter by weapon type');
      select.innerHTML = '<option value="">All weapon types</option>';
      select.onchange = () => { if (snapshot) render(); };
      toolbar.insertBefore(select, el('filter-status'));
    }
    const header = el('rows').closest('table')?.tHead?.rows[0];
    if (header && header.cells.length === 9 && header.cells[2].textContent === 'Type') {
      header.cells[2].textContent = 'Catalog kind';
      const cell = document.createElement('th'); cell.textContent = 'Weapon type';
      header.insertBefore(cell, header.cells[3]);
    }
    if (!document.getElementById('items-combat-type')) {
      const balance = document.getElementById('items-balance');
      if (balance) {
        const label = document.createElement('label'); label.id = 'items-combat-type';
        label.hidden = true; label.textContent = 'Weapon type';
        const input = document.createElement('input'); input.name = 'combatType';
        input.readOnly = true; input.tabIndex = -1; input.placeholder = 'from balance profile';
        label.append(input); balance.after(label);
      }
    }
  }
  function showFields() {
    const equipment = field('kind').value !== 'material';
    el('subtype').hidden = equipment;
    el('model').hidden = !equipment;
    el('balance').hidden = !equipment;
    const typeField = document.getElementById('items-combat-type');
    if (typeField) {
      typeField.hidden = !equipment;
      typeField.querySelector('input').value = current()?.balance?.type || 'not assigned';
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
    el('new').disabled = value || !snapshot;
    const row = current();
    el('save').disabled = value || !snapshot || !!row?.retired;
    el('publish').disabled = value || dirty || !row?.draftRevision;
    el('retire').disabled = value || dirty || !row?.publishedRevision || !!row.retired;
    form.querySelectorAll('input,select,textarea').forEach(node => { node.disabled = value || !!row?.retired; });
    field('kind').disabled ||= !!row;
    field('slug').readOnly = selected !== null;
    el('rows').querySelectorAll('button').forEach(node => { node.disabled = value; });
  }
  function reset(row) {
    selected = row?.id ?? null;
    el('editor-title').textContent = row ? `Edit · ${row.sku}` : 'Register item';
    field('slug').readOnly = !!row;
    for (const name of ['slug','name','description','kind','subtype','modelSlug','balanceId','iconKey','weightGrams','referencePrice','maxStack']) {
      const defaults = {kind:'material',subtype:'raw',iconKey:'',weightGrams:100,referencePrice:1,maxStack:9999};
      field(name).value = row?.[name] ?? defaults[name] ?? '';
    }
    if (row?.kind !== 'material') field('subtype').value = 'raw';
    for (const key of snapshot.options.permissions) field(key).checked = row?.permissions[key] ?? true;
    form.hidden = false;
    dirty = false;
    showFields();
    locked(false);
  }
  function appendCell(tr, content) {
    const td = document.createElement('td');
    td.textContent = content;
    tr.append(td);
    return td;
  }
  function render() {
    const query = el('search').value.trim().toLowerCase();
    const kind = el('filter-kind').value;
    const publication = el('filter-status').value;
    const combatType = el('filter-combat-type')?.value || '';
    el('rows').replaceChildren();
    el('count').textContent = snapshot.items.length;
    for (const item of [...snapshot.items].sort((a, b) => a.sku.localeCompare(b.sku, undefined, {numeric:true}))) {
      const state = item.retired ? 'retired' : item.draftRevision ? 'draft' : 'published';
      if (kind && kind !== item.kind || publication && publication !== state) continue;
      if (combatType && item.balance?.type !== combatType) continue;
      if (query && !`${item.sku} ${item.id} ${item.name} ${item.slug} ${item.subtype}`.toLowerCase().includes(query)) continue;
      const tr = document.createElement('tr');
      tr.classList.toggle('active', item.id === selected);
      appendCell(tr, item.sku).title = `Item ID: ${item.id}`;
      const identity = appendCell(tr, '');
      const name = document.createElement('span'); name.textContent = item.name; identity.append(name);
      const small = document.createElement('small'); small.className = 'muted'; small.textContent = item.slug;
      identity.append(small);
      appendCell(tr, item.kind === 'material' ? `Material / ${item.subtype}` : item.kind);
      appendCell(tr, item.balance?.type || '—');
      appendCell(tr, item.retired ? 'Retired' : item.draftRevision ? (item.publishedRevision ? 'Draft changes' : 'Draft') : 'Published');
      appendCell(tr, `${item.weightGrams} g`);
      appendCell(tr, item.referencePrice);
      appendCell(tr, item.maxStack);
      appendCell(tr, item.iconKey || '—');
      const button = document.createElement('button'); button.type = 'button'; button.textContent = 'Edit'; button.disabled = busy;
      button.onclick = () => { if (!busy && (!dirty || confirm('Discard unsaved item changes?'))) { reset(item); render(); } };
      appendCell(tr, '').append(button);
      el('rows').append(tr);
    }
    if (!el('rows').children.length) {
      const tr = document.createElement('tr'); const td = appendCell(tr, 'No matching items'); td.colSpan = 10; el('rows').append(tr);
    }
  }
  function options(name, values, format = x => x) {
    field(name).replaceChildren(...values.map(value => {
      const option = document.createElement('option'); option.value = value; option.textContent = format(value); return option;
    }));
  }
  async function load(force = false) {
    if (busy || (dirty && !force)) return;
    locked(true);
    try {
      ensureWeaponTypeUi();
      snapshot = await request('/api/items');
      const types = [...new Set(snapshot.items.map(row => row.balance?.type).filter(Boolean))].sort();
      const typeFilter = el('filter-combat-type');
      typeFilter.replaceChildren(new Option('All weapon types', ''), ...types.map(type => new Option(type, type)));
      options('kind', snapshot.options.kinds);
      options('subtype', snapshot.options.subtypes);
      options('modelSlug', ['', ...snapshot.options.models], key => key || 'Unassigned');
      options('balanceId', ['', ...snapshot.options.profiles], key => key || 'Unassigned');
      options('iconKey', snapshot.options.iconKeys, key => key || 'Unassigned');
      reset(snapshot.items.find(x => x.id === selected) || snapshot.items[0]);
      render(); status('Catalog revision ' + snapshot.revision);
    } catch (error) { status(error.message, true); }
    finally { locked(false); }
  }
  form.addEventListener('input', () => { dirty = true; showFields(); locked(false); });
  form.addEventListener('submit', async event => {
    event.preventDefault();
    if (!snapshot || busy || !form.reportValidity()) return;
    const item = {kind:field('kind').value, permissions:{}};
    for (const key of ['slug','name','description','subtype','iconKey']) item[key] = field(key).value;
    if (item.kind !== 'material') {
      item.subtype = 'equipment';
      item.modelSlug = field('modelSlug').value;
      item.balanceId = field('balanceId').value;
    }
    for (const key of ['weightGrams','referencePrice','maxStack']) item[key] = field(key).valueAsNumber;
    for (const key of snapshot.options.permissions) item.permissions[key] = field(key).checked;
    locked(true);
    try {
      snapshot = await request('/api/items', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({revision:snapshot.revision,id:selected,item})});
      reset(snapshot.items.find(x => x.id === snapshot.savedId));
      render(); status('Draft saved');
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
  el('search').oninput = () => { if (snapshot) render(); };
  for (const id of ['filter-kind', 'filter-status']) {
    el(id).onchange = () => { if (snapshot) render(); };
  }
  ensureWeaponTypeUi();
  window.game1ItemsLoad = load;
  window.game1ItemsOpen = id => {
    if (busy || (dirty && !confirm('Discard unsaved item changes?'))) return;
    selected = id;
    dirty = false;
    el('search').value = '';
    el('filter-kind').value = '';
    el('filter-status').value = '';
    document.getElementById('nav-items').click();
  };
})();
