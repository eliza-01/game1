/* NPC authoring identity/profile form. Geometry remains in npc-spawns.js. */
const npcIdentityState={id:'',dirty:false,profileId:'asset_default'};
const npcIdentityStats=['MaxHP','Damage','Defense','AttackSpeed','RunSpeed','CritChance'];
const npcIdentityBehavior=['attackRadiusStuds','retaliateWhenAttacked'];
const npcIdentityField=k=>$('npc-identity-field-'+k);
function npcIdentityRows(){return npcSpawnState.data?.npcDefinitions||[]}
function npcIdentityProfiles(){return npcSpawnState.data?.npcProfiles||[]}
function npcIdentityRow(id){return npcIdentityRows().find(row=>row.id===id)}
function npcIdentityProfile(){return npcIdentityProfiles().find(row=>row.id===npcIdentityState.profileId)}
function npcIdentityBase(){return npcIdentityProfile()||npcSpawnSelectedNpc()?.profileDefaults||{stats:{},behavior:{}}}
function npcIdentityCanDiscard(){return !npcIdentityState.dirty||confirm('Discard unsaved NPC definition changes?')}
function npcIdentityLoad(id){
  const row=npcIdentityRow(id);npcIdentityState.id=row?.id||'';npcIdentityState.dirty=false;
  if(row)npcSpawnState.selectedNpcSlug=row.assetSlug;
  npcIdentityState.profileId=row?.profileId||'asset_default';
  $('npc-identity-name').value=row?.name||'';$('npc-identity-title').value=row?.title||'';
  for(const k of npcIdentityStats)npcIdentityField(k).value=row?.stats?.[k]??'';
  npcIdentityField('attackRadiusStuds').value=row?.behavior?.attackRadiusStuds??'';
  npcIdentityField('retaliateWhenAttacked').value=row?.behavior?.retaliateWhenAttacked===undefined?'':String(row.behavior.retaliateWhenAttacked);
}
function npcIdentityRender(){
  const select=$('npc-identity-select'),profiles=$('npc-identity-profile'),busy=npcSpawnState.busy;
  select.innerHTML='<option value="">New NPC…</option>'+npcIdentityRows().map(r=>`<option value="${esc(r.id)}">${esc(r.name||npcSpawnState.data.monsters.find(a=>a.slug===r.assetSlug)?.name||r.assetSlug)} · ${esc(r.title||r.assetSlug)} · ${esc(r.id.slice(-6))}</option>`).join('');
  select.value=npcIdentityState.id;
  profiles.innerHTML='<option value="asset_default">Asset defaults · existing balance</option>'+npcIdentityProfiles().map(r=>`<option value="${esc(r.id)}">${esc(r.name)}</option>`).join('');
  profiles.value=npcIdentityState.profileId;
  const base=npcIdentityBase();
  for(const k of npcIdentityStats)npcIdentityField(k).placeholder=String(base.stats?.[k]??'');
  npcIdentityField('attackRadiusStuds').placeholder=String(base.behavior?.attackRadiusStuds??'');
  npcIdentityField('retaliateWhenAttacked').options[0].textContent='Inherit · '+(base.behavior?.retaliateWhenAttacked?'Yes':'No');
  $('npc-identity-name').placeholder=npcSpawnSelectedNpc()?.name||'Asset name';
  $('npc-spawn-npc').disabled=busy||!!npcIdentityState.id;
  $('npc-identity-status').textContent=npcIdentityState.dirty?'Unsaved changes · save NPC before placement':npcIdentityState.id?'NPC ID · '+npcIdentityState.id:'New NPC · save before placement';
  const used=npcSpawnState.data.records.some(r=>r.npcDefinitionId===npcIdentityState.id);
  for(const id of ['npc-identity-select','npc-identity-name','npc-identity-title','npc-identity-profile','npc-identity-new'])$(id).disabled=busy;
  for(const k of [...npcIdentityStats,...npcIdentityBehavior])npcIdentityField(k).disabled=busy;
  $('npc-identity-save').disabled=busy||!npcSpawnSelectedNpc();
  $('npc-identity-delete').disabled=busy||!npcIdentityState.id||used;
  $('npc-profile-create').disabled=busy||!npcSpawnSelectedNpc();
  const profile=npcIdentityProfile();
  $('npc-profile-update').disabled=busy||!profile;
  $('npc-profile-delete').disabled=busy||!profile||npcIdentityRows().some(r=>r.profileId===profile.id);
}
function npcIdentityValues(){
  const stats={},behavior={};
  for(const k of npcIdentityStats){const input=npcIdentityField(k);if(!input.checkValidity())throw Error('Invalid '+k);if(input.value!=='')stats[k]=Number(input.value)}
  const radius=npcIdentityField('attackRadiusStuds');if(!radius.checkValidity())throw Error('Invalid attack radius');if(radius.value!=='')behavior.attackRadiusStuds=Number(radius.value);
  const ret=npcIdentityField('retaliateWhenAttacked').value;if(ret!=='')behavior.retaliateWhenAttacked=ret==='true';
  return {stats,behavior};
}
function npcIdentityPayload(){return {action:'definition',id:npcIdentityState.id,assetSlug:npcSpawnState.selectedNpcSlug,name:$('npc-identity-name').value,title:$('npc-identity-title').value,profileId:npcIdentityState.profileId,...npcIdentityValues()}}
async function npcIdentityPost(payload){return request('/api/npc-spawns/identity',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)})}
async function npcIdentityRefresh(){npcSpawnState.data=await request('/api/npc-spawns')}
function npcIdentityMarkDirty(){npcIdentityState.dirty=true;npcSpawnRender()}
function npcIdentityInstall(){
  $('npc-identity-fields').innerHTML=npcIdentityStats.map(k=>`<label>${esc(k)}<input id="npc-identity-field-${k}" type="number" min="${['MaxHP','AttackSpeed'].includes(k)?1:0}" max="${k==='CritChance'?100:1000000000}" step="any" placeholder="Inherit"></label>`).join('')+
    '<label>Attack radius · studs<input id="npc-identity-field-attackRadiusStuds" type="number" min="0" max="10000" step="any"></label><label>Retaliate<select id="npc-identity-field-retaliateWhenAttacked"><option value="">Inherit</option><option value="true">Yes</option><option value="false">No</option></select></label>';
  $('npc-identity-select').onchange=()=>{const id=$('npc-identity-select').value;if(!npcIdentityCanDiscard()){$('npc-identity-select').value=npcIdentityState.id;return}npcIdentityLoad(id);npcSpawnReset(true)};
  $('npc-identity-new').onclick=()=>{if(npcIdentityCanDiscard()){npcIdentityLoad('');npcSpawnReset(true)}};
  $('npc-identity-profile').onchange=()=>{npcIdentityState.profileId=$('npc-identity-profile').value;npcIdentityMarkDirty()};
  // Avoid rebuilding the active input during typing; mark the dependent buttons only.
  for(const id of ['npc-identity-name','npc-identity-title',...([...npcIdentityStats,...npcIdentityBehavior].map(k=>'npc-identity-field-'+k))])$(id).oninput=()=>{
    npcIdentityState.dirty=true;$('npc-identity-status').textContent='Unsaved changes · save NPC before placement';$('npc-spawn-place').disabled=true;$('npc-spawn-register').disabled=true;
  };
  $('npc-identity-save').onclick=()=>npcSpawnRun('saving NPC definition',async()=>{
    const result=await npcIdentityPost(npcIdentityPayload());await npcIdentityRefresh();npcIdentityLoad(result.item.id);npcSpawnSetOperation('NPC definition saved','Place or update the NPC in Studio.');toast('NPC definition saved');
  });
  $('npc-identity-delete').onclick=()=>{if(!npcIdentityState.id||!confirm('Delete this unplaced NPC definition?'))return;npcSpawnRun('deleting NPC definition',async()=>{await npcIdentityPost({action:'delete-definition',id:npcIdentityState.id});await npcIdentityRefresh();npcIdentityLoad('');npcSpawnReset(true)})};
  async function saveProfile(update){
    const old=npcIdentityProfile();if(update&&!old)return;
    if(update&&!confirm('Update the shared profile for ALL its NPCs? Individual overrides remain in force.'))return;
    const name=update?old.name:prompt('New profile name','Custom NPC');if(!name?.trim())return;
    await npcSpawnRun('saving profile',async()=>{
      const base=npcIdentityBase(),values=npcIdentityValues();
      const result=await npcIdentityPost({action:'profile',id:update?old.id:'',name,stats:{...base.stats,...values.stats},behavior:{...base.behavior,...values.behavior}});
      await npcIdentityRefresh();
      if(!update){npcIdentityState.profileId=result.item.id;for(const k of [...npcIdentityStats,...npcIdentityBehavior])npcIdentityField(k).value='';npcIdentityState.dirty=true}
      npcSpawnSetOperation('profile saved',update?'All linked NPCs inherit the new defaults except explicit overrides.':'New profile selected; save NPC to use it.');toast('NPC profile saved');
    });
  }
  $('npc-profile-create').onclick=()=>saveProfile(false);$('npc-profile-update').onclick=()=>saveProfile(true);
  $('npc-profile-delete').onclick=()=>{const profile=npcIdentityProfile();if(!profile||!confirm('Delete unused profile '+profile.name+'?'))return;npcSpawnRun('deleting profile',async()=>{await npcIdentityPost({action:'delete-profile',id:profile.id});await npcIdentityRefresh();npcIdentityState.profileId='asset_default';npcIdentityState.dirty=true;npcSpawnSetOperation('profile deleted','Save NPC definition to confirm its profile.')})};
}
