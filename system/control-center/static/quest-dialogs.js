{
  const rolePicker = document.getElementById('quest-dialog-role');
  const assignment = document.getElementById('quest-dialog-assignment');
  const flow = document.getElementById('quest-dialog-flow');
  const status = document.getElementById('quest-dialog-status');
  let catalog;
  const text = key => catalog.texts[key].translations['en-us'];

  function draw() {
    const role = catalog.roles[rolePicker.value];
    if (!role) return;
    const dialog = catalog.dialogs[role.dialog];
    const quest = catalog.quests[dialog.quest];
    const ids = Object.keys(catalog.assignments).filter(id => catalog.assignments[id] === rolePicker.value);
    assignment.textContent = ids.length ? ids.join(', ') : 'No NPC assigned';
    const steps = [
      [text(role.nameKey), text(dialog.textKey)],
      [text(quest.titleKey), text(quest.objectiveKey)],
    ];
    flow.replaceChildren(...steps.map(([title, detail]) => {
      const step = document.createElement('li');
      const heading = document.createElement('strong');
      const description = document.createElement('p');
      heading.textContent = title;
      description.textContent = detail;
      step.append(heading, description);
      return step;
    }));
    const button = document.createElement('button');
    button.textContent = 'Route';
    button.type = 'button';
    const detail = document.createElement('small');
    detail.textContent = quest.route ? `${quest.route.points.length} authored points` : 'Direct route to the blacksmith';
    const controls = document.createElement('div');
    controls.className = 'actions';
    controls.append(button, detail);
    flow.lastElementChild.append(controls);
    button.onclick = async () => {
      button.disabled = true;
      status.textContent = 'Opening the route in Studio Edit…';
      try {
        await request('/api/quest-dialogs/route/open', {method: 'POST',
          headers: {'Content-Type': 'application/json'}, body: JSON.stringify({quest: dialog.quest})});
        status.textContent = 'Click the ground in Studio to place points. Save the route in the Studio panel.';
      } catch (error) {
        status.textContent = error.message;
      } finally {
        button.disabled = false;
      }
    };
  }

  window.game1QuestDialogsLoad = async () => {
    try {
      const selected = rolePicker.value;
      catalog = await request('/api/quest-dialogs', {cache: 'no-store'});
      rolePicker.replaceChildren(...Object.entries(catalog.roles).map(([id, role]) =>
        new Option(text(role.nameKey), id)));
      if (catalog.roles[selected]) rolePicker.value = selected;
      draw();
    } catch (error) {
      status.textContent = error.message;
    }
  };
  rolePicker.addEventListener('change', draw);
}
