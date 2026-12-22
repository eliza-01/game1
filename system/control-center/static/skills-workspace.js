/* Skills categories share the existing Database draft and revision guarded save. */
(() => {
  const tabs=document.getElementById('skills-workspace-tabs');
  const character=document.getElementById('skills-character-editor');
  const host=document.getElementById('skills-effects-host');
  if(!tabs||!character||!host)return;
  const note=document.createElement('p');note.className='skills-shared-note muted';
  note.textContent='Buffs and Debuffs share the Database draft. Save changes saves all unsaved Database edits.';
  host.append(note);
  let current='character';
  try{const saved=localStorage.getItem('game1.skills.workspace.v1');if(['character','buff','debuff'].includes(saved))current=saved}catch{}
  function show(kind){
    if(!['character','buff','debuff'].includes(kind))return;
    current=kind;try{localStorage.setItem('game1.skills.workspace.v1',kind)}catch{}
    for(const button of tabs.querySelectorAll('[data-skill-kind]')){
      const selected=button.dataset.skillKind===kind;
      button.setAttribute('aria-selected',String(selected));button.classList.toggle('primary',selected);
    }
    character.hidden=kind!=='character';host.hidden=kind==='character';
    if(kind==='character')window.game1BalanceRestore?.();
    else window.game1BalanceSkills?.(kind);
  }
  for(const button of tabs.querySelectorAll('[data-skill-kind]'))button.addEventListener('click',()=>show(button.dataset.skillKind));
  window.game1SkillWorkspace={enter:()=>show(current),leave:()=>window.game1BalanceRestore?.()};
})();
