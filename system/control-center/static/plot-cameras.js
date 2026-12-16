{
  const section = document.getElementById('option-camera-plots');
  const status = document.getElementById('option-camera-plots-status');
  const body = document.getElementById('option-camera-plots-rows');
  section.addEventListener('toggle', async () => {
    if (!section.open || body.rows.length) return;
    status.textContent = 'Loading plot cameras…';
    try {
      const response = await fetch('plot-cameras.model.json', {cache: 'no-store'});
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const model = await response.json();
      const cameras = JSON.parse(model.properties.Value);
      body.replaceChildren(...cameras.map(({plotIndex, cframe, fov}) => {
        const row = document.createElement('tr');
        for (const value of [String(plotIndex).padStart(2, '0'),
          cframe.slice(0, 3).map(axis => axis.toFixed(2)).join(', '), `${fov}°`]) {
          row.insertCell().textContent = value;
        }
        return row;
      }));
      status.textContent = `${cameras.length} captured cameras`;
    } catch (error) {
      status.textContent = `Plot cameras unavailable · ${error.message}`;
    }
  });
}
