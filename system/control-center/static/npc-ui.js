(() => {
  const el = (tag, text, cls) => {
    const node = document.createElement(tag);
    if (text !== undefined) node.textContent = text;
    if (cls) node.className = cls;
    return node;
  };
  const button = (text, click, cls) => {
    const b = el('button', text, cls); b.type = 'button'; b.onclick = click; return b;
  };
  const label = (name, field) => {
    const wrap = el('label'); wrap.append(el('span', name), field); return wrap;
  };
  const card = (title, body, meta) => {
    const a = el('article', undefined, 'npc-interaction-card');
    a.append(el('h3', title), el('p', body));
    if (meta) a.append(el('small', meta, 'muted'));
    return a;
  };
  const text = (catalog, key) => {
    const row = catalog.texts?.[key];
    return row?.translations?.['ru-ru'] || row?.source || row?.translations?.['en-us'] || (key ? 'Нет перевода: '+key : '—');
  };
  const actions = (dialog, role) => (dialog?.actions ?? role?.actions ?? []).filter(a => a && a.type);
  const nextId = (rows, prefix) => {
    const keys = new Set(rows.map(r => r.id));
    let n = 1; while (keys.has(prefix + n)) n++;
    return prefix + n;
  };
  const post = (path, body) => request('/api/quest-dialogs/' + path,
    {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)});
  const chosen = (b, yes) => {
    b.classList.toggle('active', yes); b.setAttribute('aria-pressed', String(yes));
  };
  window.Game1NpcUi = {el, button, label, card, text, actions, nextId, post, chosen};
})();
