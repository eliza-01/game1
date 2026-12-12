/* One catalog owner. The editor never writes inventory or gameplay state. */
(() => {
  const el = id => document.getElementById('items-' + id);
  let snapshot = null, selected = null, busy = false, dirty = false;
  const form = el('form');
  const field = name => form.elements.namedItem(name);
  const status = (message, error = false) => {
    el('status').textContent = message;
    el('status').classList.toggle('danger', error);
  };
  function locked(value) {
    busy = value;
    el('refresh').disabled = value;
    el('new').disabled = value || !snapshot;
    el('save').disabled = value || !snapshot;
    form.querySelectorAll('input,select,textarea').forEach(node => { node.disabled = value; });
    if (!value) field('slug').readOnly = selected !== null;
    el('rows').querySelectorAll('button').forEach(node => { node.disabled = value; });
  }
  function reset(row) {
    selected = row?.id ?? null;
    el('editor-title').textContent = row ? `Edit · #${row.id}` : 'Register item';
    field('slug').readOnly = !!row;
    for (const name of ['slug','name','description','subtype','iconKey','weightGrams','referencePrice','maxStack']) {
      const defaults = {subtype:'raw',iconKey:'',weightGrams:100,referencePrice:1,maxStack:9999};
      field(name).value = row?.[name] ?? defaults[name] ?? '';
    }
    for (const key of snapshot.options.permissions) field(key).checked = row?.permissions[key] ?? true;
    el('save').textContent = row ? 'Save changes' : 'Register item';
    form.hidden = false;
    dirty = false;
  }
  function appendCell(tr, content) {
    const td = document.createElement('td');
    td.textContent = content;
    tr.append(td);
    return td;
  }
  function render() {
    const query = el('search').value.trim().toLowerCase();
    el('rows').replaceChildren();
    el('count').textContent = snapshot.items.length;
    for (const item of snapshot.items) {
      if (query && !`${item.id} ${item.name} ${item.slug} ${item.subtype}`.toLowerCase().includes(query)) continue;
      const tr = document.createElement('tr');
      tr.classList.toggle('active', item.id === selected);
      appendCell(tr, item.id);
      const identity = appendCell(tr, '');
      const name = document.createElement('span'); name.textContent = item.name; identity.append(name);
      const small = document.createElement('small'); small.className = 'muted'; small.textContent = item.slug;
      identity.append(small);
      appendCell(tr, `Material / ${item.subtype}`);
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
      const tr = document.createElement('tr'); const td = appendCell(tr, 'No matching items'); td.colSpan = 8; el('rows').append(tr);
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
      snapshot = await request('/api/items');
      options('subtype', snapshot.options.subtypes);
      options('iconKey', snapshot.options.iconKeys, key => key || 'Unassigned');
      reset(snapshot.items.find(x => x.id === selected) || snapshot.items[0]);
      render(); status('Catalog revision ' + snapshot.revision);
    } catch (error) { status(error.message, true); }
    finally { locked(false); }
  }
  form.addEventListener('input', () => { dirty = true; });
  form.addEventListener('submit', async event => {
    event.preventDefault();
    if (!snapshot || busy || !form.reportValidity()) return;
    const item = {kind:'material', permissions:{}};
    for (const key of ['slug','name','description','subtype','iconKey']) item[key] = field(key).value;
    for (const key of ['weightGrams','referencePrice','maxStack']) item[key] = field(key).valueAsNumber;
    for (const key of snapshot.options.permissions) item.permissions[key] = field(key).checked;
    locked(true);
    try {
      snapshot = await request('/api/items', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({revision:snapshot.revision,id:selected,item})});
      reset(snapshot.items.find(x => x.id === snapshot.savedId));
      render(); status('Saved · catalog revision ' + snapshot.revision);
    } catch (error) { status(error.message, true); }
    finally { locked(false); }
  });
  el('new').onclick = () => { if (!busy && snapshot && (!dirty || confirm('Discard unsaved item changes?'))) { reset(null); render(); field('slug').focus(); } };
  el('refresh').onclick = () => { if (!dirty || confirm('Discard unsaved item changes?')) load(true); };
  el('search').oninput = () => { if (snapshot) render(); };
  window.game1ItemsLoad = load;
})();
