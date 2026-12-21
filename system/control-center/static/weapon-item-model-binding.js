/* Model binding is a narrow edit of the canonical Items catalog, not a second item editor. */
window.game1WeaponItemBinding=(()=>{
  const el=id=>$("weapon-"+id);
  const itemChoice=el("item-choice"), modelChoice=el("model-choice");
  const search=el("item-search"), details=el("binding-details");
  let snapshot=null, models=[], bySlug=new Map(), itemId=null, candidate="", loadToken=0;
  let loading=false, saving=false, refreshRequired=false, modelsLoaded=false;
  const items=()=> (snapshot?.items||[]).filter(row=>!row.retired&&(row.kind==="weapon"||row.kind==="tool"));
  const current=()=>items().find(row=>row.id===itemId);
  const eligible=slug=>snapshot?.options?.assignableModels?.includes(slug)===true;
  const needsExport=(item,slug)=>item.modelSlug===slug&&snapshot.options?.runtimeCatalogVersion===2
    &&(!snapshot.options.runtimeProjectionReady||!!snapshot.exportWarning);
  const label=item=>[item.sku||"#"+item.id,item.name||item.slug,item.kind==="tool"?"Tool":"Weapon"].join(" · ");
  const modelLabel=(row,slug)=>row?(row.name_en===slug?slug:(row.name_en||slug)+" · "+slug):slug;
  function status(text,error=false) {
    const target=el("binding-status");
    target.textContent=text;
    target.classList.toggle("danger",error);
  }
  function modelReadiness(model) {
    if(!model)return "Model not in the model registry.";
    if(eligible(model.slug))return "Published model #"+model.model_asset_id+". Studio Sync is separate.";
    if(!model.model_asset_id)return "Publish this model in Roblox before binding.";
    if(!model.model_sha256||model.model_sha256!==model.model_published_sha256)return "The current FBX revision is not published.";
    if(model.moderation_state!=="Approved")return "Roblox model approval is still required.";
    if(!Array.isArray(snapshot?.options?.assignableModels))return "Update Control Center to enable model binding.";
    return "Model is not ready to bind. Refresh the catalog.";
  }
  function renderItems() {
    const query=search.value.trim().toLocaleLowerCase();
    const rows=items().sort((a,b)=>String(a.sku||a.id).localeCompare(String(b.sku||b.id),undefined,{numeric:true}));
    const matches=rows.filter(row=>[row.sku,row.id,row.name,row.slug].some(x=>String(x??"").toLocaleLowerCase().includes(query)));
    const chosen=current();
    const visible=chosen&&!matches.includes(chosen)?[chosen,...matches]:matches;
    itemChoice.replaceChildren(new Option("Choose an existing item",""),...visible.map(row=>new Option(label(row),String(row.id))));
    itemChoice.value=chosen?String(chosen.id):"";
    itemChoice.disabled=!snapshot||loading||saving||!rows.length;
    search.disabled=!snapshot||loading||saving||!rows.length;
    el("binding-match-count").textContent= snapshot ? matches.length+" / "+rows.length+" items" : "";
  }
  function render() {
    renderItems();
    const item=current(), locked=loading||saving;
    details.hidden=!item;
    $("refresh-weapons").disabled=locked;
    $("new-weapon").disabled=!item||locked||!modelsLoaded||!Array.isArray(snapshot?.options?.assignableModels);
    const bind=$("bind-weapon-model"), manage=$("manage-weapon-model");
    if(!item) { modelChoice.replaceChildren(new Option("Choose an existing model",""));bind.disabled=true;manage.disabled=true;return; }
    const currentSlug=item.modelSlug||"";
    const bound=bySlug.get(currentSlug);
    el("current-model").textContent=currentSlug
      ? modelLabel(bound,currentSlug)+(bound?.model_asset_id?" · #"+bound.model_asset_id:bound?" · not published":" · not in model registry")
      : "No model bound";
    el("current-balance").textContent=item.balanceId
      ? item.balanceId+(item.balance?.type?" · "+item.balance.type:"") : "No balance profile assigned";
    let projection=currentSlug
      ? snapshot.options?.runtimeCatalogVersion===2 && snapshot.options.runtimeProjectionReady && !snapshot.exportWarning
        ? "Binding exported. Sync the model in Studio, then Rojo Sync and restart Play to verify."
        : "Registered model binding recorded. Runtime export is not confirmed."
      : "The item is registered even without a model.";
    if(item.publishedRevision&&(item.publishedModelSlug||'')!==currentSlug) {
      projection+=" Older optional approval points to "+(item.publishedModelSlug||"no model")+". It does not control this binding.";
    }
    el("binding-projection").textContent=projection;
    const opts=models.map(row=>new Option(modelLabel(row,row.slug)+(eligible(row.slug)?"":" · not ready"),row.slug));
    if(candidate&&!bySlug.has(candidate)) opts.unshift(new Option(candidate+" · not in model registry",candidate));
    modelChoice.replaceChildren(new Option("Choose an existing model",""),...opts);
    modelChoice.value=candidate;
    modelChoice.disabled=locked||!models.length;
    const proposed=bySlug.get(candidate);
    const resume=needsExport(item,candidate);
    bind.disabled=locked||refreshRequired||!proposed||!eligible(candidate)||(candidate===currentSlug&&!resume);
    bind.textContent=saving?"Saving…":resume?"Retry Runtime export":"Bind model";
    manage.disabled=locked||!proposed;
    const shared=items().filter(row=>row.id!==item.id&&row.modelSlug===candidate).length;
    el("model-choice-status").textContent=candidate
      ? modelReadiness(proposed)+(shared?" Also used by "+shared+(shared===1?" other catalog item.":" other catalog items.")+" Binding changes only the selected item.":"")
      : "Choose a registered model or add a new FBX.";
  }
  function setSnapshot(data) {
    const previous=current()?.modelSlug||"";
    snapshot=data;
    const chosen=current();
    if(!chosen) {
      if(itemId!==null)window.game1WeaponRegistration?.cancel();
      itemId=null;candidate="";
    } else if(candidate===previous) candidate=chosen.modelSlug||"";
  }
  async function loadCatalog() {
    if(saving)return;
    const token=++loadToken;
    loading=true;render();
    status("Loading item catalog…");
    try {
      const data=await request("/api/items");
      if(token!==loadToken)return;
      setSnapshot(data);refreshRequired=false;
      status(items().length?"Choose a weapon or tool and its model.":"No registered weapons or tools. Register the item in Items first.");
    } catch(error) {
      if(token!==loadToken)return;
      refreshRequired=true;
      status("Could not load item catalog: "+error.message,true);
    } finally {
      if(token===loadToken){loading=false;render();}
    }
  }
  async function bind() {
    const item=current(), slug=candidate;
    if(saving||loading||refreshRequired||!item||!bySlug.has(slug)||!eligible(slug)||(item.modelSlug===slug&&!needsExport(item,slug)))return;
    saving=true;
    const id=item.id, revision=snapshot.revision;
    status("Saving the model binding…");render();
    try {
      const data=await request("/api/items/model",{method:"POST",headers:{"Content-Type":"application/json"},
        body:JSON.stringify({revision,id,modelSlug:slug})});
      if(data.savedId!==id||!(data.items||[]).some(row=>row.id===id&&row.modelSlug===slug))throw Error("Server did not confirm the requested model.");
      setSnapshot(data);
      status(data.exportWarning?"Model bound, but Runtime export is pending: "+data.exportWarning
        :"Model bound. Item name, icon and combat profile were not changed.",!!data.exportWarning);
    } catch(error) {
      refreshRequired=true;
      status("Binding not confirmed: "+error.message+" Refresh before trying again.",true);
    } finally {saving=false;render();}
  }
  itemChoice.onchange=()=>{
    if(loading||saving)return;
    const next=items().find(row=>String(row.id)===itemChoice.value);
    itemId=next?.id??null;candidate=next?.modelSlug||"";
    window.game1WeaponRegistration?.cancel();
    if(!refreshRequired)status(next?"Choose a model to bind.":"Choose a weapon or tool and its model.");
    render();
  };
  search.oninput=renderItems;
  modelChoice.onchange=()=>{
    candidate=modelChoice.value;
    if(!refreshRequired)status("");
    render();
  };
  $("bind-weapon-model").onclick=bind;
  $("manage-weapon-model").onclick=()=>{if(bySlug.has(candidate))window.game1WeaponWorkflow?.open(candidate,"model");};
  $("new-weapon").onclick=()=>{const item=current();if(item&&!saving&&!loading)window.game1WeaponRegistration?.open(item);};
  return Object.freeze({
    loadCatalog,
    setModels(rows) {
      modelsLoaded=true;
      models=[...rows].sort((a,b)=>String(a.name_en||a.slug).localeCompare(String(b.name_en||b.slug))||a.slug.localeCompare(b.slug));
      bySlug=new Map(models.map(row=>[row.slug,row]));
      render();
    },
    offerModel(id,slug) {
      if(id!==itemId||!bySlug.has(slug)||saving)return false;
      candidate=slug;
      if(!refreshRequired)status("New model selected. Manage its publication and Studio Sync, then bind it explicitly.");
      render();
      return true;
    },
    otherUsers(slug) {return items().filter(row=>row.modelSlug===slug).length;},
    canDeleteModel(slug) {return snapshot!==null&&!loading&&!saving&&!refreshRequired&&!items().some(row=>row.modelSlug===slug);},
  });
})();
