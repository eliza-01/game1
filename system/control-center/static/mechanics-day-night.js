/* Independent world-clock intervals; only Save sends a write. */
(() => {
  "use strict";
  const api="/api/mechanics/day-night-settings";
  const el=(tag,cls="",text)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(text!==undefined)n.textContent=text;return n};
  const fmt=m=>String(Math.floor(m/60)).padStart(2,"0")+":"+String(m%60).padStart(2,"0");
  const parse=(v,end=false)=>{const a=/^(\d{1,2}):(\d{2})$/.exec(v.trim());if(!a)return null;const h=+a[1],m=+a[2];return m<60&&(h<24||(end&&h===24&&m===0))?h*60+m:null};
  const minutes=s=>Number((s/60).toFixed(4)).toString();
  const colors=["#7899cb","#b6a36a","#8e78ba","#6da7a1","#d09869","#a9b97b"];
  function plan(settings){
    const pieces=[];
    settings.periods.forEach((p,i)=>{
      const span=p.endMinute===1440?1440-p.startMinute:(p.endMinute-p.startMinute+1440)%1440;
      if(span===0)throw Error("Период "+(i+1)+": начало и конец совпадают.");
      const end=p.startMinute+span,rate=p.durationSeconds/span;
      pieces.push({a:p.startMinute,b:Math.min(end,1440),rate,i});
      if(end>1440)pieces.push({a:0,b:end-1440,rate,i});
    });
    pieces.sort((a,b)=>a.a-b.a);
    const rows=[];let cursor=0,total=0;
    function add(a,b,rate,i){if(b>a){const seconds=(b-a)*rate;rows.push({a,b,i,seconds});total+=seconds}}
    for(const p of pieces){if(p.a<cursor)throw Error("Периоды пересекаются.");add(cursor,p.a,settings.fallbackDaySeconds/1440,-1);add(p.a,p.b,p.rate,p.i);cursor=p.b}
    add(cursor,1440,settings.fallbackDaySeconds/1440,-1);return {rows,total};
  }
  async function render(host){
    host.replaceChildren(el("p","mx-footnote","Загрузка времени суток…"));
    let data;
    try{const response=await fetch(api,{cache:"no-store"});data=await response.json();if(!response.ok)throw Error(data.error||response.status)}
    catch(e){if(host.isConnected)host.replaceChildren(el("p","mx-error",e.message));return}
    if(!host.isConnected)return;
    const form=el("form","mx-settings"),summary=el("section","mx-fishing-section mx-day-summary"),periods=el("div","mx-day-periods"),message=el("p","mx-footnote"),total=el("strong","mx-day-total"),bar=el("div","mx-day-bar"),ticks=el("div","mx-day-ticks");
    const enabled=el("input");enabled.type="checkbox";enabled.checked=data.settings.enabled;
    const enableLine=el("label","mx-setting");enableLine.append(el("span","mx-setting-name","Автоматическая смена суток"),enabled);
    const fallback=el("input");fallback.type="number";fallback.min=1;fallback.max=1440;fallback.step="any";fallback.required=true;fallback.value=minutes(data.settings.fallbackDaySeconds);fallback.setAttribute("aria-label","Полные сутки без периодов, мин");
    const fallbackLine=el("label","mx-setting");fallbackLine.append(el("span","mx-setting-name","Скорость вне периодов · мин / 24 ч"),fallback);
    const transition=el("input");transition.type="number";transition.min=0;transition.max=60;transition.step=.1;transition.required=true;transition.value=data.settings.transitionSeconds;transition.setAttribute("aria-label","Плавность перехода, сек");
    const transitionLine=el("label","mx-setting");transitionLine.append(el("span","mx-setting-name","Плавность перехода · сек"),transition);
    const updateHz=el("input");updateHz.type="number";updateHz.min=4;updateHz.max=30;updateHz.step=1;updateHz.required=true;updateHz.value=data.settings.visualUpdateHz;updateHz.setAttribute("aria-label","Частота обновления света, Гц");
    const updateLine=el("label","mx-setting");updateLine.append(el("span","mx-setting-name","Обновление света · Гц"),updateHz);
    summary.append(el("h3","","Суточный цикл"),total,bar,ticks,enableLine,fallbackLine,transitionLine,updateLine,
        el("p","mx-footnote","Плавность: реальные секунды разгона/замедления с каждой стороны границы (не более четверти короткого периода); 0 — постоянная скорость внутри периода. Частота 20 Гц — компромисс для мобильных. Длительности периодов не изменяются."),el("p","mx-footnote","Одинаковое время на всех серверах с этим расписанием. Неуказанные часы проходят с базовой скоростью; периоды могут пересекать полночь, но не друг друга."));
    for(const label of ["00:00","06:00","12:00","18:00","24:00"])ticks.append(el("span","",label));
    const section=el("section","mx-fishing-section");
    const heading=el("div","mx-day-heading"),add=el("button","","＋ Период");add.type="button";heading.append(el("h3","","Периоды"),add);
    section.append(heading,el("p","mx-footnote","Начало и конец в формате ЧЧ:ММ. Реальное время в минутах (например, 2.5 = 2 мин 30 сек)."),periods);
    const actions=el("div","mx-settings-actions"),save=el("button","primary","Сохранить"),reload=el("button","","Обновить");save.type="submit";reload.type="button";actions.append(save,reload,message);
    form.append(summary,section,actions);host.replaceChildren(form);
    let inputs=[],busy=false,dirty=false;
    function addRow(row){
      const box=el("div","mx-day-period"),start=el("input"),end=el("input"),duration=el("input"),remove=el("button","mx-day-remove","×"),swatch=el("span","mx-day-swatch");
      for(const [input,name] of [[start,"Начало"],[end,"Конец"]]){input.type="text";input.placeholder="00:00";input.required=true;input.maxLength=5;input.setAttribute("aria-label",name)}
      duration.type="number";duration.min=.1;duration.max=1440;duration.step="any";duration.required=true;duration.setAttribute("aria-label","Реальные минуты");
      start.value=row?fmt(row.startMinute):"";end.value=row?fmt(row.endMinute):"";duration.value=row?minutes(row.durationSeconds):"10";
      function field(name,input){const label=el("label","mx-day-field");label.append(el("span","mx-setting-name",name),input);return label}
      remove.type="button";remove.setAttribute("aria-label","Удалить период");
      const entry={box,start,end,duration,swatch};inputs.push(entry);box.append(swatch,field("Начало",start),field("Конец",end),field("Реал. мин",duration),remove);periods.append(box);
      remove.onclick=()=>{inputs=inputs.filter(x=>x!==entry);box.remove();changed()};
      return entry;
    }
    function draft(){
      const fallbackSeconds=Math.round(fallback.valueAsNumber*60);
      if(!Number.isFinite(fallbackSeconds)||fallbackSeconds<60||fallbackSeconds>86400)throw Error("Базовая длительность: 1–1440 мин.");
      const transitionSeconds=transition.valueAsNumber,visualUpdateHz=updateHz.valueAsNumber;
      if(!Number.isFinite(transitionSeconds)||transitionSeconds<0||transitionSeconds>60)throw Error("Плавность перехода: 0–60 сек.");
      if(!Number.isInteger(visualUpdateHz)||visualUpdateHz<4||visualUpdateHz>30)throw Error("Частота света: 4–30 Гц.");
      return {schemaVersion:1,enabled:enabled.checked,fallbackDaySeconds:fallbackSeconds,transitionSeconds,visualUpdateHz,periods:inputs.map((r,i)=>{
        const startMinute=parse(r.start.value),endMinute=parse(r.end.value,true),durationSeconds=Math.round(r.duration.valueAsNumber*60);
        if(startMinute===null||endMinute===null)throw Error("Период "+(i+1)+": укажи время ЧЧ:ММ, 24:00 только в конце.");
        if(!Number.isFinite(durationSeconds)||durationSeconds<6||durationSeconds>86400)throw Error("Период "+(i+1)+": 0.1–1440 мин.");
        return {startMinute,endMinute,durationSeconds};
      })};
    }
    function preview(){
      inputs.forEach((r,i)=>r.swatch.style.background=colors[i%colors.length]);bar.replaceChildren();
      add.disabled=busy||inputs.length>=48;
      try{
        const settings=draft(),p=plan(settings);
        total.textContent=(settings.enabled?"Полные сутки: ":"Цикл выключен · длительность: ")+minutes(p.total)+" мин";
        message.classList.remove("mx-error");message.textContent=dirty?"Есть несохранённые изменения":"";
        for(const row of p.rows){
          const segment=el("div","mx-day-segment");segment.style.flex=String(row.b-row.a);segment.style.background=row.i<0?"#495567":colors[row.i%colors.length];
          segment.title=fmt(row.a)+" – "+fmt(row.b)+" · "+minutes(row.seconds)+" мин"+(row.i<0?" (базовая скорость)":"");
          if(row.b-row.a>=160)segment.textContent=minutes(row.seconds)+"м";
          bar.append(segment);
        }
        save.disabled=busy||!dirty;return settings;
      }catch(e){total.textContent="Проверь периоды";message.textContent=e.message;message.classList.add("mx-error");save.disabled=true;return null}
    }
    function changed(){dirty=true;preview()}
    data.settings.periods.forEach(addRow);preview();
    form.addEventListener("input",changed);
    add.onclick=()=>{if(inputs.length>=48)return;const row=addRow(null);changed();row.start.focus()};
    reload.onclick=()=>{if(!dirty||confirm("Отменить несохранённые изменения?"))void render(host)};
    form.onsubmit=async event=>{
      event.preventDefault();if(busy)return;const settings=preview();if(!settings)return;
      busy=true;form.inert=true;try{
        const response=await fetch(api,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({settings,expected:data.settings})});
        const result=await response.json();if(!response.ok)throw Error(result.error||response.status);
        data=result;dirty=false;message.classList.remove("mx-error");message.textContent="Сохранено. Синхронизируй Studio и начни новый Play.";
      }catch(e){message.textContent=e.message;message.classList.add("mx-error")}finally{busy=false;form.inert=false;save.disabled=!dirty;add.disabled=inputs.length>=48}
    };
  }
  window.Game1DayNightEditor={render};
})();
