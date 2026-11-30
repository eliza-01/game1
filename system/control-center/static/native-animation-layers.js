/* Native layer catalog: existing Animations page controls its Edit worker. */
(function () {
  const $ = id => document.getElementById(id);
  const panel = $('native-layer-panel');
  if (!panel) return;
  const enable = $('native-layer-enable'), retry = $('native-layer-retry');
  const root = '/api/animations/native-layers';
  let snapshot = null, busy = false;
  function render(data) {
    snapshot = data;
    const rows = data.rows || [], excluded = data.excluded || [];
    const ready = rows.filter(r => r.status === 'READY').length;
    const blocked = rows.filter(r => r.status === 'BLOCKED').length;
    $('native-layer-summary').textContent = `· ${ready}/${rows.length} ready · ${blocked} blocked · ${excluded.length} coverage blockers`;
    $('native-layer-worker').textContent = data.workerOnline ? 'Studio Edit connected' : 'Waiting for Studio Edit';
    enable.textContent = data.enabled ? 'Pause after current' : 'Enable automatic layers';
    enable.disabled = busy || (!data.configured && !data.enabled);
    retry.disabled = busy || !blocked;
    $('native-layer-message').textContent = data.enabled
      ? 'Common Lower only · original attacks unchanged · automatic cloud parity · Runtime inactive.'
      : 'Paused. Enable Common Lower authoring for current and future registered animations.';
    const list = $('native-layer-items');
    if (!panel.open) return;
    list.replaceChildren();
    for (const row of [...rows, ...excluded.map(r => ({...r, name: r.bindingId, status: 'MISSING', error: r.coverageBlock || r.reason}))]) {
      const li = document.createElement('li');
      li.dataset.status = row.status === 'READY' ? 'published' : row.status === 'BLOCKED' ? 'failed' : row.status === 'WORKING' ? 'uploading' : 'pending';
      const text = document.createElement('span'), name = document.createElement('b'), meta = document.createElement('small'), status = document.createElement('span');
      name.textContent = `${row.identity} · ${row.name}`;
      meta.textContent = [row.role, row.assetId && `ID ${row.assetId}`, row.curveHz && `${row.curveHz} Hz`, row.locomotionSlot, row.error].filter(Boolean).join(' · ');
      status.className = 'animation-queue-status'; status.textContent = row.status;
      text.append(name, meta); li.append(text, status); list.append(li);
    }
  }
  async function request(path = '', payload) {
    const response = await fetch(root + path, payload === undefined ? {cache: 'no-store'} : {
      method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(payload)
    });
    const data = await response.json();
    if (!response.ok) throw Error(data.error || `HTTP ${response.status}`);
    return data;
  }
  async function refresh(payload) {
    if (busy) return;
    busy = true; enable.disabled = retry.disabled = true;
    try { snapshot = await request(payload ? '/settings' : '', payload); }
    catch (error) { $('native-layer-message').textContent = error.message; return; }
    finally { busy = false; }
    render(snapshot);
  }
  enable.onclick = () => {
    if (!snapshot) return;
    if (!snapshot.enabled && !confirm('Publish common Run/Walk Lower layers only? Original attacks, full movement and gameplay remain unchanged.')) return;
    refresh({enabled: !snapshot.enabled});
  };
  retry.onclick = () => refresh({retry: true});
  panel.addEventListener('toggle', () => { if (snapshot) render(snapshot); if (panel.open) refresh(); });
  // Do not poll hidden tabs/sections. Studio owns execution, not the browser.
  setInterval(() => { if (!document.hidden && panel.getClientRects().length) refresh(); }, 5000);
  refresh();
})();
