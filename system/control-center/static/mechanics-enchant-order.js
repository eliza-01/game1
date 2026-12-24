/* Scoped, draft-only reorder dialog for visual presets. */
(() => {
  "use strict";
  const el=(tag,cls,text)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(text!==undefined)n.textContent=text;return n};
  const button=(label,action)=>{const b=el("button","",label);b.type="button";b.onclick=action;return b};
  function open({host,categories,categoryId,rowsFor,save,onClose}){
    const dialog=el("dialog","mx-fx-order-dialog"),headline=el("div","mx-fx-order-head"),title=el("h3","","Change Order"),close=button("×",()=>dialog.close());
    dialog.setAttribute("aria-label","Change visual preset order");close.setAttribute("aria-label","Close preset order");headline.append(title,close);
    const category=el("select"),hint=el("p","mx-footnote","Drag a preset to change its position. Other categories are not affected."),list=el("ol","mx-fx-order-list"),status=el("p","mx-footnote");
    category.setAttribute("aria-label","Order category");list.setAttribute("aria-label","Preset order list");status.setAttribute("role","status");
    const unset="*";let selected=categoryId??unset,rows=[],initial=[],dragged=null,busy=false;
    if(selected===unset)category.append(new Option("Choose a category",unset));
    for(const c of categories)category.append(new Option(`${c.name} (${rowsFor(c.id).length})`,c.id));
    category.value=selected;category.disabled=selected!==unset;
    const changed=()=>rows.some((r,i)=>r.id!==initial[i]);
    const submit=button("Save order",async()=>{
      if(busy||selected===unset||!changed())return;
      busy=true;category.disabled=true;list.inert=true;submit.disabled=true;close.disabled=true;cancel.disabled=true;status.textContent="Saving order...";
      try{await save(selected,rows.map(r=>r.id));dialog.close()}
      catch(e){status.textContent=e.message;status.classList.add("mx-error")}
      finally{busy=false;category.disabled=categoryId!==null&&categoryId!==undefined;list.inert=false;close.disabled=false;cancel.disabled=false;submit.disabled=!changed()}
    });submit.classList.add("primary");
    const cancel=button("Cancel",()=>dialog.close());
    const footer=el("div","mx-fx-order-actions");footer.append(cancel,submit);
    const move=(source,target,after)=>{
      if(busy||source===target)return;
      const from=rows.findIndex(r=>r.id===source),to=rows.findIndex(r=>r.id===target);if(from<0||to<0)return;
      const [row]=rows.splice(from,1);const position=rows.findIndex(r=>r.id===target)+(after?1:0);rows.splice(position,0,row);render();
    };
    function render(){
      list.replaceChildren();dragged=null;submit.disabled=busy||selected===unset||!changed();
      if(!rows.length){list.append(el("li","mx-footnote",selected===unset?"Choose a category above.":"No presets in this category."));return}
      rows.forEach((preset,index)=>{
        const line=el("li","mx-fx-order-row");line.draggable=true;line.dataset.id=preset.id;
        const handle=el("span","mx-fx-order-grip","⠿");handle.setAttribute("aria-hidden","true");
        const label=el("span","mx-fx-order-name",preset.name);const position=el("span","mx-fx-order-position",String(index+1));
        const up=button("↑",()=>{if(index>0)move(preset.id,rows[index-1].id,false)}),down=button("↓",()=>{if(index<rows.length-1)move(preset.id,rows[index+1].id,true)});
        up.disabled=index===0;down.disabled=index===rows.length-1;up.setAttribute("aria-label",`Move ${preset.name} up`);down.setAttribute("aria-label",`Move ${preset.name} down`);
        line.append(handle,position,label,up,down);list.append(line);
        line.ondragstart=e=>{dragged=preset.id;line.classList.add("dragging");if(e.dataTransfer){e.dataTransfer.effectAllowed="move";e.dataTransfer.setData("text/plain",preset.id)}};
        line.ondragover=e=>{if(!dragged||dragged===preset.id)return;e.preventDefault();if(e.dataTransfer)e.dataTransfer.dropEffect="move";const rect=line.getBoundingClientRect();line.dataset.drop=e.clientY>=rect.top+rect.height/2?"after":"before"};
        line.ondragleave=()=>{delete line.dataset.drop};
        line.ondrop=e=>{e.preventDefault();if(!dragged)return;const rect=line.getBoundingClientRect();move(dragged,preset.id,e.clientY>=rect.top+rect.height/2)};
        line.ondragend=()=>{dragged=null;for(const item of list.children){item.classList.remove("dragging");delete item.dataset.drop}};
      });
    }
    function load(id){selected=id;rows=id===unset?[]:[...rowsFor(id)];initial=rows.map(r=>r.id);render();status.textContent="";status.classList.remove("mx-error")}
    category.onchange=()=>{if(changed()&&!confirm("Discard this unsaved order?")){category.value=selected;return}load(category.value)};
    dialog.addEventListener("cancel",e=>{if(busy)e.preventDefault()});dialog.addEventListener("close",()=>{dialog.remove();onClose?.()},{once:true});
    dialog.append(headline,category,hint,list,status,footer);host.append(dialog);load(selected);dialog.showModal();
  }
  window.Game1EnchantPresetOrder={open};
})();
