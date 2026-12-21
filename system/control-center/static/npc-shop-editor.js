(() => {
  const ui = window.Game1NpcUi;
  const {el, label, button, card, nextId, chosen} = ui;
  let hintId = 0;
  // Validate ALL pages, including pages not mounted in the DOM. Unpublished named items are valid draft references.
  function validate(shop) {
    const title = s => typeof s === 'string' && s.trim().length && s.length <= 80;
    const count = n => Number.isInteger(n) && n >= 1 && n <= 1000000;
    if (!title(shop.title)) return [-1, 'title', 'Введите название магазина (до 80 символов).'];
    if (!shop.pages.length) return [-1, 'add-page', 'Добавьте хотя бы одну страницу.'];
    for (const [i, p] of shop.pages.entries()) {
      if (!title(p.title)) return [i, 'page-title', 'Введите название страницы (до 80 символов).'];
      for (const [j, r] of p.recipes.entries()) {
        if (!r.product?.slug) return [i, 'product-'+j, 'Выберите выдаваемый предмет.'];
        if (!count(r.product.count)) return [i, 'count-'+j, 'Количество: целое число от 1 до 1 000 000.'];
        if (!r.ingredients?.length) return [i, 'add-'+j, 'Добавьте хотя бы один ингредиент.'];
        for (const [k,v] of r.ingredients.entries()) {
          if (!v.slug) return [i, 'ingredient-'+j+'-'+k, 'Выберите ингредиент.'];
          if (!count(v.count)) return [i, 'qty-'+j+'-'+k, 'Количество: целое число от 1 до 1 000 000.'];
        }
      }
    }
    return null;
  }
  ui.shopEditor = ({catalog, entry, edit, footer, tell, nameSlot}) => {
    const {value: shop} = entry;
    const editor = el('section', undefined, 'shop-editor');
    const pageBar = el('nav', undefined, 'shop-page-list'), body = el('div', undefined, 'shop-page-editor');
    pageBar.setAttribute('aria-label','Разделы магазина');
    const layout = el('div', undefined, 'shop-editor-layout'); layout.append(pageBar, body);
    const publication = catalog.shopPublication;
    const extras = ui.recipeExtraItems(catalog);
    const options = () => ui.recipeEntries(publication,extras.rows);
    let artwork = null, redrawPicker = null;
    const retired = new Set(publication?.retiredSlugs || []);
    const tagged = (node,key) => { node.dataset.field = key; return node; };
    const field = (name, value, key, change, numeric=false) => {
      const input = tagged(el('input'),key);
      if (numeric) Object.assign(input,{type:'number',min:'1',max:'1000000',step:'1'});
      else input.maxLength = 80;
      input.value = value ?? ''; input.required = true;
      input.oninput = () => { input.removeAttribute('aria-invalid'); change(numeric ? (input.value ? input.valueAsNumber : null) : input.value); edit(); };
      if (!numeric) return label(name,input);
      const wrap=el('label',undefined,'shop-quantity');
      const sign=el('span','×');sign.setAttribute('aria-hidden','true');
      input.setAttribute('aria-label',name);
      wrap.append(sign,input);return wrap;
    };
    const decorate = (key, size) => {
      const node=ui.recipeSprite(editor,key,artwork,size);
      if (key) { node.dataset.recipeIcon=key; node.dataset.iconSize=String(size); }
      return node;
    };
    const pick = (initiator, ingredient, selected, excluded, choose) => {
      redrawPicker=ui.openRecipePicker({editor,initiator,ingredient,selected,excluded,
        entries:options,artwork:()=>artwork,choose});
    };
    const itemField = (name, value, key, ingredient, excluded, change) => {
      const item=options().get(value), chosenName=item?.name || value;
      const note=el('small',undefined,'shop-item-problem'); note.id='npc-item-hint-'+(++hintId);
      const control=tagged(button('',()=>pick(control,ingredient,value,excluded,change),'npc-item-chip'),key);
      if (value) control.append(decorate(item?.iconKey,ingredient?30:24),el('b',chosenName));
      else control.append(el('b','Выбрать предмет'));
      control.setAttribute('aria-label',name+(value?': '+chosenName:''));
      control.setAttribute('aria-describedby',note.id);
      const problem=!value ? 'Выберите предмет.'
        : !publication?.available ? 'Список опубликованных предметов недоступен.'
        : retired.has(value) ? value+': снят с публикации.'
        : !item?.registered ? value+(publication?.catalogMode==='registered'
            ? ': нет активной инвентарной записи.'
            : ': нет карточки в проекции Items.')
        : item.ownership===null ? value+': Не обычный предмет инвентаря.' : '';
      control.setAttribute('aria-invalid',String(!!problem));note.textContent=problem;note.hidden=!problem;
      const box=el('div',undefined,'npc-field'); box.append(control,note);return box;
    };
    extras.ready.then(()=>{
      if (!editor.isConnected) return;
      if (redrawPicker) redrawPicker();
      const focused=document.activeElement;
      if (!editor.querySelector('dialog[open]') && (focused?.tagName!=='INPUT' || !editor.contains(focused)))
        draw(editor.contains(focused)?focused.dataset.field:undefined);
    });
    ui.recipeAssets().then(data=>{
      if (!editor.isConnected || !data) return;
      artwork=data;
      for(const icon of editor.querySelectorAll('[data-recipe-icon]'))
        icon.replaceWith(decorate(icon.dataset.recipeIcon,Number(icon.dataset.iconSize)));
      if (editor.querySelector('dialog[open]')) redrawPicker?.();
    });
    const focus = key => editor.querySelector('[data-field="'+key+'"]')?.focus();
    const name=field('Название магазина',shop.title,'title',v=>{shop.title=v;});
    function iconField(caption,value){
      const icon = el('select'); icon.setAttribute('aria-label',caption); icon.append(new Option('Без иконки',''));
      for (const [group,keys] of Object.entries(catalog.shopIconGroups || {})) {
        const opt = el('optgroup'); opt.label=group; keys.forEach(v=>opt.append(new Option(v,v))); icon.append(opt);
      }
      if (value.iconKey && ![...icon.options].some(o=>o.value===value.iconKey)) icon.append(new Option(value.iconKey+' (неизвестная иконка)',value.iconKey));
      icon.value=value.iconKey || ''; icon.onchange=()=>{value.iconKey=icon.value;edit();};
      return label(caption,icon);
    }
    name.className='shop-name-field';nameSlot(name);
    nameSlot(iconField('Иконка магазина',shop));
    editor.append(layout);
    const compactAction=(glyph,name,run,danger=false)=>{
      const control=button(glyph,run,'shop-icon-action'+(danger?' quiet-danger':''));
      control.setAttribute('aria-label',name);control.title=name;
      return control;
    };
    function draw(key) {
      pageBar.replaceChildren(el('h3','Разделы')); body.replaceChildren();
      entry.page = Math.max(0, Math.min(entry.page || 0, shop.pages.length-1));
      const page = shop.pages[entry.page];
      shop.pages.forEach((p, i) => {
        const b = tagged(button('',()=>{entry.page=i; draw('page-'+i);},'shop-page-button'),'page-'+i);
        const title = el('b',p.title || 'Без названия');
        const count=el('small',String(p.recipes?.length || 0));
        count.setAttribute('aria-label','Рецептов: '+count.textContent);
        b.append(title,count);
        chosen(b,i===entry.page); pageBar.append(b);
      });
      pageBar.append(tagged(button('+ Раздел',()=>{
        shop.pages.push({id:nextId(shop.pages,'page_'),title:'Новая страница',iconKey:'',recipes:[]});
        entry.page=shop.pages.length-1; edit(); draw('page-title');
      },'shop-add-page'),'add-page'));
      if (!page) {body.append(card('Пока нет страниц','Добавьте страницу, чтобы разместить рецепты.')); if(key) focus(key); return;}
      const pageTitle = field('Название раздела',page.title,'page-title',v=>{
        page.title=v; pageBar.querySelector('[aria-pressed="true"] b').textContent=v || 'Без названия';
      });
      const settings = el('div',undefined,'shop-page-settings'); settings.append(pageTitle,iconField('Иконка раздела',page));
      const pageActions=el('div',undefined,'npc-page-actions');
      for (const [direction,title,glyph] of [[-1,'выше','↑'],[1,'ниже','↓']]) {
        const to=entry.page+direction;
        const move=compactAction(glyph,'Переместить страницу '+title,()=>{
          [shop.pages[entry.page],shop.pages[to]]=[shop.pages[to],shop.pages[entry.page]];
          entry.page=to;edit();draw('page-'+to);
        });
        move.disabled=to<0 || to>=shop.pages.length;
        pageActions.append(move);
      }
      pageActions.append(compactAction('×','Удалить страницу',()=>{
        if(!confirm('Убрать страницу «'+page.title+'» и её рецепты из черновика?'))return;
        shop.pages.splice(entry.page,1);edit();draw('add-page');
      },true));
      settings.append(pageActions);
      body.append(settings);
      if (!page.recipes.length) body.append(el('p','В этом разделе пока нет рецептов.','shop-empty'));
      for (const [j,r] of page.recipes.entries()) {
        const recipe = el('article',undefined,'shop-recipe-card');
        recipe.setAttribute('aria-label','Рецепт '+(j+1));
        const product = el('div',undefined,'shop-product-row');
        const output=el('span','Выдать','shop-line-label');
        const remove=compactAction('×','Удалить рецепт',()=>{
          page.recipes.splice(j,1); edit(); draw('add-recipe');
        },true);
        product.append(output,itemField('На выдачу',r.product.slug,'product-'+j,false,null,v=>{
          r.product.slug=v; edit(); draw('count-'+j);
        }),
          field('Количество результата',r.product.count,'count-'+j,v=>{r.product.count=v;},true),remove);
        recipe.append(product);
        const ingredients=el('div',undefined,'shop-ingredients');
        const head=el('div',undefined,'shop-ingredients-head');
        head.append(el('span','Забрать','shop-line-label'));
        const add=tagged(button('+ Добавить ингредиент',()=>{
          const taken=new Set(r.ingredients.map(row=>row.slug));
          pick(add,true,null,taken,slug=>{
            r.ingredients.push({slug,count:1}); edit(); draw('qty-'+j+'-'+(r.ingredients.length-1));
          });
        },'shop-add-ingredient'),'add-'+j);
        head.append(add);ingredients.append(head);
        if (r.ingredients.length) {
          const tiles=el('ul',undefined,'shop-ingredient-tiles');
          tiles.setAttribute('aria-label','Ингредиенты рецепта '+(j+1));
          for (const [k,v] of r.ingredients.entries()) {
            const tile=el('li',undefined,'shop-ingredient-tile');
            const taken=new Set(r.ingredients.filter((_,i)=>i!==k).map(row=>row.slug));
            const input=itemField('Ингредиент '+(k+1),v.slug,'ingredient-'+j+'-'+k,true,taken,slug=>{
              v.slug=slug;edit();draw('qty-'+j+'-'+k);
            });
            const remove=compactAction('×','Убрать ингредиент '+(k+1)+' из рецепта '+(j+1),()=>{
              r.ingredients.splice(k,1); edit(); draw('add-'+j);
            },true);
            const quantity=field('Количество ингредиента '+(k+1),v.count,'qty-'+j+'-'+k,n=>{v.count=n;},true);
            tile.append(input,quantity,remove);tiles.append(tile);
          }
          ingredients.append(tiles);
        }
        recipe.append(ingredients); body.append(recipe);
      }
      const addRecipe = tagged(button('+ Добавить рецепт',()=>{
        page.recipes.push({id:nextId(page.recipes,'recipe_'),product:{slug:'',count:1},ingredients:[]});
        edit(); draw('product-'+(page.recipes.length-1));
      },'shop-add-recipe'),'add-recipe');
      addRecipe.disabled=page.recipes.length>=20;
      if (addRecipe.disabled) addRecipe.textContent='Достигнут лимит: 20 рецептов на странице';
      body.append(addRecipe); if(key) focus(key);
    }
    draw();
    editor.append(footer(() => {
      const issue = validate(shop);
      if (!issue) return true;
      const [i,key,message]=issue;
      if (i>=0) entry.page=i;
      draw(key); editor.querySelector('[data-field="'+key+'"]')?.setAttribute('aria-invalid','true');
      tell((i>=0?'Страница '+(i+1)+'. ':'')+message,'error'); return false;
    }));
    return editor;
  };
})();
