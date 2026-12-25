/* Studio FX and Mechanics share the same named, versioned authoring catalog. */
(() => {
  "use strict";
  const api="/api/mechanics/enchant-presets";
  const el=(tag,cls,text)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(text!==undefined)n.textContent=text;return n};
  const btn=(label,fn)=>{const b=el("button","",label);b.type="button";b.onclick=fn;return b};
  const clone=o=>JSON.parse(JSON.stringify(o));
  async function fetchCatalog(payload){
    const res=await fetch(api,payload?{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(payload)}:{cache:"no-store"});
    const d=await res.json();if(!res.ok)throw Error(d.error||"HTTP "+res.status);return d;
  }
  async function render(host){
    host.replaceChildren(el("p","mx-footnote","Loading upgrade presets…"));
    let data;
    try{data=await fetchCatalog()}catch(e){if(host.isConnected)host.replaceChildren(el("p","mx-error",e.message));return}
    if(!host.isConnected)return;
    const schema=data.schema;let catalog=data.catalog, selected=catalog.presets[0]?.id||null,dirty=false,visualDirty=false,rulesDirty=false,busy=false,orderOpen=false,timer;
    const ALL="*",UNCATEGORIZED="";let categoryFilter=ALL;
    const sorted=rows=>[...rows].sort((a,b)=>a.name.localeCompare(b.name));
    const categories=()=>sorted(catalog.categories||[]);
    const categoryOf=row=>row.categoryId||UNCATEGORIZED;
    const categoryGroups=()=>[{id:UNCATEGORIZED,name:"Uncategorized"},...categories()];
    // Preserve the canonical list order, shared with FX Debug navigation.
    const presetsIn=id=>catalog.presets.filter(row=>id===ALL||categoryOf(row)===id);
    const rules=el("section","mx-fishing-section"), assignment=el("section","mx-fishing-section"), weaponSelect=el("select"), ranks=el("div","mx-setting-grid");
    const assignmentStatus=el("p","mx-footnote"), chanceStatus=el("p","mx-footnote");
    let weapons=[],maxRank=10,chosenWeapon="";
    const presentation=el("section","mx-fishing-section"),presentationGrid=el("div","mx-setting-grid"),presentationStatus=el("p","mx-footnote"),presentationInputs={};
    presentation.append(el("h3","","Upgrade result animation & lighting"),presentationGrid);
    for(const f of schema.presentationFields){
      const line=el("label","mx-setting"),input=el("input");input.type="number";input.min=f.min;input.max=f.max;input.step=f.step;input.required=true;
      input.setAttribute("aria-label",f.label);input.oninput=()=>{visualDirty=true;presentationStatus.textContent="Unsaved changes"};
      presentationInputs[f.key]=input;line.append(el("span","mx-setting-name",f.label),input);presentationGrid.append(line);
    }
    function updatePresentation(){if(visualDirty)return;for(const [key,input] of Object.entries(presentationInputs))input.value=catalog.presentation[key]}
    const savePresentation=btn("Save visual settings",()=>{
      if(!Object.values(presentationInputs).every(x=>x.reportValidity()))return;
      void saveUpgrade({action:"visual_settings",presentation:Object.fromEntries(Object.entries(presentationInputs).map(([k,x])=>[k,x.valueAsNumber]))},presentationStatus)
    });
    presentation.append(savePresentation,presentationStatus);
    const chanceGrid=el("div","mx-upgrade-chance-grid"), futureGrid=el("div","mx-upgrade-chance-grid"), future=el("details","mx-upgrade-future");
    const futureSummary=el("summary","","Future ranks");future.append(futureSummary,futureGrid);
    const maxLabel=el("span","mx-upgrade-max"),failureRank=el("input"),chanceEntries=[];
    failureRank.type="number";failureRank.min=0;failureRank.max=schema.defaultSuccessByRank.length;failureRank.step=1;failureRank.required=true;failureRank.setAttribute("aria-label","Failure reset rank");
    const failureLine=el("label","mx-upgrade-reset");failureLine.append(el("span","","Failure resets to +"),failureRank);
    function markRulesDirty(){rulesDirty=true;chanceStatus.textContent="Unsaved changes"}
    failureRank.oninput=markRulesDirty;
    function drawChance(entry){
      const value=entry.input.valueAsNumber, valid=Number.isFinite(value)&&value>=0&&value<=100;
      entry.badge.textContent=!valid?"Invalid":value===100?"Safe":value===0?"Blocked":"Risk";
      entry.root.dataset.safe=String(valid&&value===100);entry.fill.style.width=valid?value+"%":"0";
    }
    for(let i=0;i<schema.defaultSuccessByRank.length;i++){
      const rank=i+1,root=el("label","mx-upgrade-chance"),head=el("div","mx-upgrade-chance-head"),badge=el("span","mx-upgrade-chance-badge"),input=el("input"),control=el("div","mx-upgrade-chance-control"),track=el("div","mx-upgrade-chance-track"),fill=el("span","");
      input.type="number";input.min=0;input.max=100;input.step="any";input.required=true;input.setAttribute("aria-label","Success chance for +"+rank);
      head.append(el("strong","","+"+rank),badge);control.append(input,el("span","","%"));track.append(fill);root.append(head,control,track);
      const entry={root,input,badge,fill,rank};chanceEntries.push(entry);input.oninput=()=>{drawChance(entry);markRulesDirty()};
    }
    function splitRanks(){
      maxLabel.textContent="Current maximum: +"+maxRank;futureSummary.textContent="Future ranks +"+(maxRank+1)+" to +"+chanceEntries.length;
      for(const entry of chanceEntries)(entry.rank<=maxRank?chanceGrid:futureGrid).append(entry.root);
      future.hidden=maxRank>=chanceEntries.length;
    }
    function updateRules(){if(rulesDirty)return;for(const entry of chanceEntries){entry.input.value=catalog.upgrade.successByRank[entry.rank-1];drawChance(entry)}failureRank.value=catalog.upgrade.failureRank}
    function defaults(){for(const entry of chanceEntries){entry.input.value=schema.defaultSuccessByRank[entry.rank-1];drawChance(entry)}failureRank.value=schema.defaultFailureRank;markRulesDirty()}
    splitRanks();updateRules();
    weaponSelect.setAttribute("aria-label","Weapon for rank effects");
    function updateAssignments(){
      if(!catalog.upgrade)return;
      updateRules();
      ranks.replaceChildren();if(!chosenWeapon)return;
      for(let rank=1;rank<=maxRank;rank++){
        const line=el("label","mx-setting"),pick=el("select");pick.setAttribute("aria-label","Preset for +"+rank);
        pick.append(new Option("No effect",""));
        for(const category of categoryGroups()){
          const rows=presetsIn(category.id);if(!rows.length)continue;
          const group=el("optgroup");group.label=category.name;for(const p of rows)group.append(new Option(p.name,p.id));pick.append(group);
        }
        pick.value=catalog.upgrade.bindings[chosenWeapon]?.[rank]||"";
        pick.onchange=()=>saveUpgrade({action:"assign",weaponSlug:chosenWeapon,rank,presetId:pick.value||null},assignmentStatus);
        line.append(el("span","mx-setting-name","+"+rank),pick);ranks.append(line);
      }
    }
    async function saveUpgrade(payload,status){
      if(busy||dirty){status.textContent="Save or discard the current preset first.";updateAssignments();return}
      busy=true;assignment.inert=true;rules.inert=true;presentation.inert=true;try{
        const r=await fetchCatalog({...payload,expectedRevision:catalog.revision});catalog=r.catalog;if(payload.action==="visual_settings")visualDirty=false;if(payload.action==="settings")rulesDirty=false;populate();updatePresentation();updateAssignments();status.textContent="Saved · applies after Studio sync and new Play";
      }catch(e){status.textContent=e.message;updateAssignments()}finally{busy=false;assignment.inert=false;rules.inert=false;presentation.inert=false}
    }
    const chanceSave=btn("Save rules",()=>{
      for(const entry of chanceEntries){if(!entry.input.checkValidity()){if(entry.rank>maxRank)future.open=true;entry.input.reportValidity();return}}
      if(!failureRank.reportValidity())return;
      void saveUpgrade({action:"settings",successByRank:chanceEntries.map(x=>x.input.valueAsNumber),failureRank:failureRank.valueAsNumber},chanceStatus)
    });chanceSave.classList.add("primary");
    const chanceActions=el("div","mx-settings-actions");chanceActions.append(chanceSave,btn("Restore default curve",defaults),chanceStatus);
    const ruleHeadline=el("div","mx-upgrade-rule-head");ruleHeadline.append(el("h3","","Weapon upgrade rules"),maxLabel);
    rules.append(ruleHeadline,el("p","mx-footnote","Success chance refers to the target level: +2 means upgrading from +1 to +2. One matching scroll per attempt."),failureLine,chanceGrid,future,chanceActions,el("p","mx-footnote","A failure never destroys or improves the weapon. Attack growth and maximum rank remain in Database / Character."));
    assignment.append(el("h3","","Weapon effects by rank"),el("p","mx-footnote","Each item has independent assignments. +0 and unassigned ranks have no effect."),weaponSelect,ranks,assignmentStatus);
    weaponSelect.onchange=()=>{chosenWeapon=weaponSelect.value;updateAssignments()};
    async function loadWeapons(){
      try{const [items,balance]=await Promise.all([fetch("/api/items",{cache:"no-store"}).then(r=>r.json()),fetch("/api/balance",{cache:"no-store"}).then(r=>r.json())]);
        if(!host.isConnected)return;weapons=items.items.filter(i=>i.kind==="weapon"&&!i.retired).sort((a,b)=>a.id-b.id);
        maxRank=balance.balance.rules.maxUpgrade;splitRanks();weaponSelect.replaceChildren(new Option("Choose a weapon",""));
        for(const item of weapons)weaponSelect.append(new Option(`${item.sku} · ${item.name}`,item.slug));
        if(chosenWeapon&&!weapons.some(i=>i.slug===chosenWeapon))chosenWeapon="";
        weaponSelect.value=chosenWeapon;updateAssignments();
      }catch(e){assignmentStatus.textContent="Unable to load Weapons: "+e.message}
    }
    const top=el("div","mx-enchant-toolbar"),selector=el("select");selector.setAttribute("aria-label","Upgrade presets");
    const revision=el("span","mx-footnote"),status=el("p","mx-footnote"),form=el("form","mx-settings"), editor=el("div","mx-enchant-editor");
    const filterBar=el("div","mx-enchant-toolbar mx-enchant-filters"),categoryPicker=el("select"),search=el("input");
    categoryPicker.setAttribute("aria-label","Filter visual presets by category");
    search.type="search";search.placeholder="Find preset by name";search.setAttribute("aria-label","Find visual preset");
    const categoryControls=el("div","mx-enchant-toolbar mx-enchant-category-actions");
    const categoryEditor=el("div","mx-enchant-toolbar mx-enchant-category-editor");categoryEditor.hidden=true;
    const categoryName=el("input");categoryName.type="text";categoryName.maxLength=64;categoryName.required=true;categoryName.placeholder="Category name";categoryName.setAttribute("aria-label","Category name");
    const categoryStatus=el("span","mx-footnote");let categoryAction=null;
    const filtered=()=>{const q=search.value.trim().toLocaleLowerCase();return presetsIn(categoryFilter).filter(r=>r.name.toLocaleLowerCase().includes(q))};
    const currentCategory=()=>categoryGroups().find(c=>c.id===categoryFilter);
    function beginCategory(action){
      if(busy||dirty){showStatus("Save or discard the current preset first.",true);return}
      categoryAction=action;categoryEditor.hidden=false;categoryName.value=action==="category_rename"?currentCategory()?.name||"":"";
      categoryStatus.textContent="";categoryName.focus();
    }
    function closeCategory(){categoryEditor.hidden=true;categoryAction=null;categoryStatus.textContent=""}
    async function changeCategory(payload){
      if(busy||dirty)return;
      busy=true;categoryControls.inert=true;categoryEditor.inert=true;categoryStatus.textContent="Saving...";
      try{
        const r=await fetchCatalog({...payload,expectedRevision:catalog.revision});catalog=r.catalog;
        if(payload.action==="category_create")categoryFilter=r.savedCategoryId;
        if(payload.action==="category_delete")categoryFilter=UNCATEGORIZED;
        search.value="";closeCategory();edit(presetsIn(categoryFilter).find(p=>p.id===selected)||presetsIn(categoryFilter)[0]||null);
        showStatus(payload.action==="category_delete"?"Category removed. Presets kept in Uncategorized.":"Category saved");
      }catch(e){categoryStatus.textContent=e.message;showStatus(e.message,true)}finally{busy=false;categoryControls.inert=false;categoryEditor.inert=false}
    }
    const newCategory=btn("+ Category",()=>beginCategory("category_create"));
    const renameCategory=btn("Rename",()=>beginCategory("category_rename"));
    const deleteCategory=btn("Delete category",()=>{
      if(busy||dirty)return;const c=currentCategory();if(!c||!c.id)return;
      if(confirm(`Delete category “${c.name}”? Its ${presetsIn(c.id).length} presets will move to Uncategorized. No presets or assignments are deleted.`))void changeCategory({action:"category_delete",categoryId:c.id});
    });
    const applyCategory=btn("Save category",()=>{if(!categoryAction||!categoryName.reportValidity())return;void changeCategory({action:categoryAction,categoryId:categoryAction==="category_rename"?categoryFilter:null,name:categoryName.value})});
    categoryName.addEventListener("keydown",e=>{if(e.key==="Enter"){e.preventDefault();applyCategory.click()}if(e.key==="Escape")closeCategory()});
    categoryEditor.append(categoryName,applyCategory,btn("Cancel",closeCategory),categoryStatus);
    categoryControls.append(newCategory,renameCategory,deleteCategory);filterBar.append(categoryPicker,search,categoryControls);
    let inputs={};let nameInput,styleInput,presetCategory,paletteValues,colorModeInput,manualBlink;
    const showStatus=(msg,error=false)=>{status.textContent=msg;status.classList.toggle("mx-error",error)};
    function populate(){
      if(categoryFilter!==ALL&&categoryFilter!==UNCATEGORIZED&&!categories().some(c=>c.id===categoryFilter))categoryFilter=UNCATEGORIZED;
      categoryPicker.replaceChildren(new Option(`All (${catalog.presets.length})`,ALL));
      for(const c of categoryGroups())categoryPicker.append(new Option(`${c.name} (${presetsIn(c.id).length})`,c.id));
      categoryPicker.value=categoryFilter;renameCategory.disabled=deleteCategory.disabled=!currentCategory()?.id;
      const rows=filtered();selector.replaceChildren(new Option(rows.length?"Choose a preset":"No matching presets",""));
      for(const r of rows)selector.append(new Option(r.name+" · "+r.settings.flameStyle,r.id));
      selector.value=rows.some(r=>r.id===selected)?selected:"";
      revision.textContent=`${rows.length} / ${catalog.presets.length} presets · revision ${catalog.revision}`;
    }
    categoryPicker.onchange=()=>{
      if(busy||(dirty&&!confirm("Discard unsaved changes?"))){categoryPicker.value=categoryFilter;return}
      categoryFilter=categoryPicker.value;search.value="";closeCategory();edit(presetsIn(categoryFilter).find(r=>r.id===selected)||presetsIn(categoryFilter)[0]||null);
    };
    search.oninput=()=>populate();
    function draft(){
      const settings={...schema.defaults};
      for(const [key,input] of Object.entries(inputs))settings[key]=input.type==="checkbox"?input.checked:input.type==="number"?input.valueAsNumber:input.value;
      settings.flameStyle=styleInput.value;
      settings.flamePalette=[...paletteValues];settings.flameColor=paletteValues[0];settings.flameColorMode=colorModeInput.value;
      settings.flameBlink=manualBlink;
      return settings;
    }
    function edit(row){
      inputs={};editor.replaceChildren();selected=row?.id||null;dirty=false;
      const values=clone({...schema.defaults,...row?.settings});
      paletteValues=[...(values.flamePalette||[values.flameColor])];manualBlink=values.flameBlink;
      const identity=el("div","mx-enchant-toolbar");
      nameInput=el("input");nameInput.type="text";nameInput.maxLength=64;nameInput.required=true;nameInput.placeholder="Preset name";nameInput.value=row?.name||"";
      nameInput.setAttribute("aria-label","Preset name");
      styleInput=el("select");styleInput.setAttribute("aria-label","Flame style");
      for(const style of schema.styles)styleInput.append(new Option(style,style));
      styleInput.value=values.flameStyle;
      presetCategory=el("select");presetCategory.setAttribute("aria-label","Preset category");
      for(const category of categoryGroups())presetCategory.append(new Option(category.name,category.id));
      presetCategory.value=row?categoryOf(row):(categoryFilter===ALL?UNCATEGORIZED:categoryFilter);
      const categoryField=el("label","mx-setting");categoryField.append(el("span","mx-setting-name","Category"),presetCategory);
      identity.append(nameInput,styleInput,categoryField);editor.append(identity);
      for(const group of ["Flame","Glow","Spiral","Light","Pivot rotation"]){
        const section=el("section","mx-fishing-section"),grid=el("div","mx-setting-grid");
        section.append(el("h4","",group));
        const add=(key,label,type,field)=>{
          const holder=el("label","mx-setting"),input=el("input");input.type=type;input.name=key;input.setAttribute("aria-label",group+" "+label);
          if(type==="checkbox")input.checked=values[key];else input.value=values[key];
          if(field){input.min=field.min;input.max=field.max;input.step=field.integer?"1":"any";input.required=true}
          if(key==="particleSpeed")input.addEventListener("input",()=>{if(inputs.particleSpeedAuto)inputs.particleSpeedAuto.checked=false});
          if(key==="lightColor")input.addEventListener("input",()=>{if(inputs.lightColorAuto)inputs.lightColorAuto.checked=false});
          if(key==="spiralColor")input.addEventListener("input",()=>{if(inputs.spiralColorAuto)inputs.spiralColorAuto.checked=false});
          inputs[key]=input;holder.append(el("span","mx-setting-name",label),input);grid.append(holder);
        };
        const key=group.toLowerCase();if(group!=="Pivot rotation"){add(key,"Enabled","checkbox");if(group!=="Flame")add(key+"Color","Color","color");}
        if(group==="Flame"){
          // Palette is a single ordered source of truth. The first swatch is
          // the legacy flame color and the Basic mode's only color.
          const palettePanel=el("div","mx-fx-palette"),swatchRow=el("div","mx-fx-swatches"),modeRow=el("label","mx-setting"),modeHint=el("span","mx-footnote");
          colorModeInput=el("select");colorModeInput.setAttribute("aria-label","Flame color mode");
          for(const mode of schema.colorModes)colorModeInput.append(new Option(mode[0].toUpperCase()+mode.slice(1),mode));
          colorModeInput.value=values.flameColorMode||"basic";
          const changed=()=>{dirty=true;showStatus("Unsaved changes")};
          const syncMode=()=>{
            const supported=styleInput.value==="particle"||styleInput.value==="lineage",queue=supported&&colorModeInput.value==="queue";
            modeHint.textContent=!supported?"Flow / Ribbon use Basic; palette is retained.":queue?"Queue enables Blink automatically.":colorModeInput.value==="replace"?"Replace speed uses Blink Hz.":"Basic uses the first color. Random never repeats consecutive colors.";
            for(const option of colorModeInput.options)option.disabled=!supported&&option.value!=="basic";
            if(inputs.flameBlink){inputs.flameBlink.checked=queue||manualBlink;inputs.flameBlink.disabled=queue}
          };
          function renderPalette(){
            swatchRow.replaceChildren();paletteValues.forEach((value,i)=>{
              const holder=el("div","mx-fx-swatch"),input=el("input");input.type="color";input.value=value;input.setAttribute("aria-label","Flame palette color "+(i+1));
              input.oninput=()=>{paletteValues[i]=input.value;changed()};
              const removeColor=btn("×",()=>{if(paletteValues.length>1){paletteValues.splice(i,1);renderPalette();changed()}});removeColor.disabled=paletteValues.length<=1;removeColor.setAttribute("aria-label","Remove flame color "+(i+1));
              holder.append(input,removeColor);swatchRow.append(holder);
            });
            const addColor=btn("+ Color",()=>{if(paletteValues.length<schema.maxPaletteColors){paletteValues.push(paletteValues.at(-1));renderPalette();changed()}});addColor.disabled=paletteValues.length>=schema.maxPaletteColors;swatchRow.append(addColor);
          }
          colorModeInput.onchange=()=>{syncMode();changed()};styleInput.addEventListener("change",syncMode);
          modeRow.append(el("span","mx-setting-name","Color mode"),colorModeInput);palettePanel.append(el("span","mx-setting-name","Flame palette"),swatchRow,modeRow,modeHint);section.append(palettePanel);renderPalette();
          add("particleSpeedAuto","Auto particle speed","checkbox");
          // Sync forced Blink once the common numeric/checkbox rows exist.
          queueMicrotask(()=>{if(colorModeInput.isConnected)syncMode()});
        }
        if(group==="Light")add("lightColorAuto","Match active glow / flame","checkbox");
        if(group==="Spiral"){
          add("spiralColorAuto","Match flame color","checkbox");
          section.append(el("p","mx-footnote","Cubes travel around the blade from the Flame start offset to its end. Count is shared between both bow limbs (maximum 8 per weapon)."));
        }
        for(const f of schema.fields)if((f.key.startsWith("rotation")?"Pivot rotation":f.key.startsWith("light")?"Light":f.key.startsWith("glow")?"Glow":f.key.startsWith("spiral")?"Spiral":"Flame")===group){if(f.key==="flameBlinkHz"){add("flameBlink","Blink","checkbox");inputs.flameBlink.addEventListener("change",()=>{manualBlink=inputs.flameBlink.checked});}add(f.key,f.label,"number",f);}
        section.append(grid);editor.append(section);
      }
      populate();selector.value=selected||"";
      remove.disabled=!selected;updateAssignments();
    }
    async function refresh(force=false){
      if(busy||(!force&&(dirty||visualDirty||rulesDirty||categoryAction||orderOpen)))return;
      try{
        const result=await fetchCatalog();
        if(!host.isConnected||busy||(!force&&(dirty||visualDirty||rulesDirty||categoryAction||orderOpen)))return;
        if(result.catalog.revision!==catalog.revision||force){
          catalog=result.catalog;updatePresentation();
          if(categoryFilter!==ALL&&categoryFilter!==UNCATEGORIZED&&!categories().some(c=>c.id===categoryFilter))categoryFilter=UNCATEGORIZED;
          edit(presetsIn(categoryFilter).find(r=>r.id===selected)||presetsIn(categoryFilter)[0]||null);
          showStatus("Catalog synchronized");
        }
      }catch(e){if(force)showStatus(e.message,true)}
    }
    const add=btn("New preset",()=>{if(busy)return;if(dirty&&!confirm("Discard unsaved changes?"))return;edit(null);nameInput.focus()});
    const reload=btn("Refresh",()=>{if((dirty||visualDirty||rulesDirty)&&!confirm("Discard unsaved changes?"))return;dirty=false;visualDirty=false;rulesDirty=false;void refresh(true)});
    const save=el("button","primary","Save preset");save.type="submit";
    const remove=btn("Delete preset",async()=>{
      if(!selected||busy||!confirm("Delete the selected preset?"))return;
      busy=true;save.disabled=true;
      try{const r=await fetchCatalog({action:"delete",id:selected,expectedRevision:catalog.revision});catalog=r.catalog;edit(presetsIn(categoryFilter)[0]||null);showStatus("Preset deleted")}
      catch(e){showStatus(e.message,true)}finally{busy=false;save.disabled=false}
    });
    selector.onchange=()=>{if(busy){selector.value=selected||"";return}if(dirty&&!confirm("Discard unsaved changes?")){selector.value=selected||"";return}edit(catalog.presets.find(r=>r.id===selector.value)||null)};
    const order=btn("↕",()=>{
      if(busy||orderOpen)return;
      if(dirty){showStatus("Save or discard the current preset first.",true);return}
      orderOpen=true;const expectedRevision=catalog.revision;
      window.Game1EnchantPresetOrder.open({host,categories:categoryGroups(),categoryId:categoryFilter===ALL?null:categoryFilter,rowsFor:presetsIn,
        onClose:()=>{orderOpen=false},
        save:async(categoryId,presetIds)=>{
          const r=await fetchCatalog({action:"reorder_category",categoryId,presetIds,expectedRevision});catalog=r.catalog;
          populate();updateAssignments();showStatus("Order saved · available in FX Debug after Refresh");
        }});
    });
    order.classList.add("mx-fx-order-toggle");order.title="Change Order";order.setAttribute("aria-label","Change Order");
    filterBar.insertBefore(order,search);
    top.append(selector,add,remove,revision);
    form.append(editor);const actions=el("div","mx-settings-actions");actions.append(save,status);form.append(actions);
    form.addEventListener("input",()=>{dirty=true;showStatus("Unsaved changes")});
    form.onsubmit=async event=>{
      event.preventDefault();if(busy||!form.reportValidity())return;
      busy=true;save.disabled=true;
      try{
        const r=await fetchCatalog({action:"save",id:selected,name:nameInput.value,settings:draft(),categoryId:presetCategory.value,expectedRevision:catalog.revision});
        catalog=r.catalog;const saved=catalog.presets.find(x=>x.id===r.savedId);if(saved&&categoryFilter!==ALL)categoryFilter=categoryOf(saved);search.value="";edit(saved);showStatus("Saved · available in FX Debug after Refresh");
      }catch(e){showStatus(e.message,true)}finally{busy=false;save.disabled=false}
    };
    const tabs=el("div","mx-switcher"), visuals=el("div","mx-enchant-visuals");
    const presetHeadline=el("div","mx-fx-preset-headline");presetHeadline.append(el("h3","","Visual presets"),reload);
    visuals.append(presentation,assignment,presetHeadline,filterBar,categoryEditor,top,form);updatePresentation();
    const rulesTab=btn("Weapon upgrade rules",()=>switchTab(false)),visualTab=btn("Visual effects",()=>switchTab(true));
    function switchTab(visual){rules.hidden=visual;visuals.hidden=!visual;rulesTab.classList.toggle("active",!visual);visualTab.classList.toggle("active",visual);rulesTab.setAttribute("aria-selected",String(!visual));visualTab.setAttribute("aria-selected",String(visual))}
    rulesTab.classList.add("mx-switch");visualTab.classList.add("mx-switch");tabs.append(rulesTab,visualTab);host.replaceChildren(tabs,rules,visuals);switchTab(false);edit(catalog.presets[0]||null);void loadWeapons();
    // Refresh only while visible, connected and clean. Never overwrite edited values.
    const poll=async()=>{if(!host.isConnected)return;if(host.getClientRects().length&&host.closest("details")?.open)await refresh();timer=setTimeout(poll,3000)};
    timer=setTimeout(poll,3000);
  }
  window.Game1EnchantPresetEditor={render};
})();
