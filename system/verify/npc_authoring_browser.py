"""Real Chromium, actual Control Center markup/navigation/CSS, isolated NPC API and fake Studio bridge."""
import json
import mimetypes
import os
from pathlib import Path
import tempfile
from unittest.mock import patch
from urllib.parse import urlparse
from playwright.sync_api import expect, sync_playwright
from test_npc_authoring import ROOT, QuestDialogCatalog, api
from services.item_catalog import MANIFEST


def run():
    ui = ROOT / 'system/control-center/static'
    with tempfile.TemporaryDirectory() as tmp, sync_playwright() as pw:
        browser = pw.chromium.launch(**({'executable_path':os.environ['CHROMIUM']} if os.environ.get('CHROMIUM') else {}))
        page = browser.new_page(viewport={'width': 1366, 'height': 850})
        page.set_default_timeout(5000)
        page_errors = []
        page.on('pageerror', lambda e: page_errors.append(str(e)))
        locale = json.loads((ROOT / 'assets/manifests/game-localization.json').read_text(encoding='utf-8'))
        catalog = QuestDialogCatalog(Path(tmp), lambda: locale)
        catalog.path.parent.mkdir(parents=True)
        catalog.path.write_bytes((ROOT / 'assets/manifests/quest-dialogs.model.json').read_bytes())
        loc_seed = ROOT / 'system/control-center/localization/npc-dialog-text-v1.json'
        locale['groups']['quests'].update(json.loads(loc_seed.read_text(encoding='utf-8')))
        npc_file = 'assets/manifests/npc-spawns.json'
        (Path(tmp) / npc_file).write_bytes((ROOT / npc_file).read_bytes())
        items = json.loads((ROOT / MANIFEST).read_text(encoding='utf-8'))
        items['items'] = [row for row in items['items'] if row['slug'] != 'newbie_axe']
        (Path(tmp) / MANIFEST).write_text(json.dumps(items), encoding='utf-8')
        d = catalog.read()
        for role_id in ('jimm','ron'):
            dialog = d['roles'][role_id]['dialog']
            d['dialogs'][dialog]['actions'] = [{'type':'open_shop','shopId':'village_blacksmith'}]
        shop_id = 'village_blacksmith'
        first = d['shops'][shop_id]['pages'][0]
        first['recipes'][0]['product']['slug'] = 'newbie_axe'
        d['quests']['second'] = {'titleKey':'Second', 'objectiveKey':'Second objective'}
        catalog._persist(d)
        route_calls, writes = [], []
        faults = {'load': False, 'old_agent': False}

        def transport(route):
            path = urlparse(route.request.url).path
            if path.startswith('/api/quest-dialogs'):
                if route.request.method == 'POST':
                    writes.append(path)
                    code, body = api.write(path, lambda: route.request.post_data_json, {'quest_dialogs':catalog})
                elif faults['load']:
                    code, body = 503, {'error':'offline'}
                else:
                    code, body = api.read(path, {'quest_dialogs':catalog})
                    if faults['old_agent']: body.pop('shopPublication', None)
                route.fulfill(status=code, json=body)
            elif path == '/api/items':
                gold = {'id':61,'slug':'gold','kind':'currency','subtype':'wallet','name':'Gold','retired':False,
                        'iconKey':'Coins','publishedRevision':None,'draftRevision':1}
                route.fulfill(json={'items':[gold,*items['items']]})
            elif path == '/api/interface-icons/gameplay':
                route.fulfill(status=503, json={'error':'Excluded from fixture'})
            elif path == '/api/interface-icons/library':
                atlas = {'width':1,'height':1,'sprites':{'badge.coins':{'offset':[0,0],'size':[1,1]}}}
                png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0uQAAAAASUVORK5CYII='
                route.fulfill(json={'atlases':[{'name':'preview','atlas':atlas,'preview':png}],
                                    'defaults':{'Coins':'badge.coins'},'assignments':{}})
            elif path.startswith('/api/'):
                # Other Control Center screens never get access to workstation data in this fixture.
                route.fulfill(json={'items': [], 'options': {}, 'locations': [], 'characters': [], 'records': [], 'runtime': {}})
            else:
                file = ui / (path.lstrip('/') or 'index.html')
                if file.resolve().is_relative_to(ui.resolve()) and file.is_file():
                    route.fulfill(content_type=(mimetypes.guess_type(file.name)[0] or 'text/plain') + '; charset=utf-8', body=file.read_bytes())
                else:
                    route.fulfill(status=404, body='Not found')

        page.route('http://game1.test/**', transport)
        page.goto('http://game1.test/')
        page.locator('#nav-quest-dialogs').click()
        root = page.locator('#quest-dialogs-view')
        flow = root.locator('#quest-dialog-flow')
        status = root.locator('#quest-dialog-status')
        def tab(key):
            root.locator(f'[data-npc-tab="{key}"]').click()
        def click(name):
            root.get_by_role('button', name=name, exact=True).click()
        def save_shop():
            with page.expect_response('**/shop/save') as req: click('Сохранить магазин')
            assert req.value.ok
        def layout(width):
            page.set_viewport_size({'width':width,'height':820})
            assert flow.evaluate('(n)=>n.scrollWidth<=n.clientWidth+1'), (width, flow.bounding_box())
            assert root.locator('.npc-interactions-panel').evaluate('(n)=>n.getBoundingClientRect().right<=innerWidth+1'), width
        expect(page).to_have_title('NPC Interactions')
        root.get_by_label('Роль NPC').select_option('jimm')
        expect(flow).to_contain_text('Сервисный')
        expect(flow).to_contain_text('Роль: Джимм')
        root.get_by_text('Модель и определение NPC').click()
        expect(flow.get_by_text('warsmith · Кузнец (actors.warsmith)',exact=False)).to_be_visible()
        expect(flow.get_by_role('button',name=d['shops'][shop_id]['title'],exact=True)).to_be_visible()
        expect(flow).not_to_contain_text('Открыть кузницу')
        root.get_by_role('tab', name='Роли', exact=True).focus()
        page.keyboard.press('ArrowRight')
        expect(root.get_by_role('tab', name='Диалоги')).to_have_attribute('aria-selected','true')
        expect(flow).to_contain_text('jimm_blacksmith')
        with patch('services.quest_dialog_catalog.request_studio', side_effect=lambda command, **_: route_calls.append(command['quest']) or True):
            for key in ('quests','routes'):
                tab(key)
                buttons = root.get_by_role('button',name='Открыть маршрут в Studio')
                assert buttons.count() == 2
                for i in range(2):
                    with page.expect_response('**/route/open'): buttons.nth(i).click()
            assert route_calls == ['greetings','second']*2
        expect(flow).to_contain_text('Цель маршрута не задана')
        tab('capabilities')
        root.get_by_role('button', name='Открыть магазин:').first.click()
        expect(root.get_by_role('tab',name='Магазины')).to_have_attribute('aria-selected','true')
        expect(root.get_by_label('Готовность к сборке')).to_contain_text('блокирует Runtime Build')
        first_product=root.locator('[data-field="product-0"]').first
        expect(first_product).to_contain_text('newbie_axe')
        expect(first_product).to_have_attribute('aria-invalid','true')
        expect(first_product).to_have_accessible_description('newbie_axe: нет опубликованной карточки в Items.')
        assert root.locator('.shop-page-settings select option[value="newbie_axe"]').count()
        for width in (1366,768,390,320):
            layout(width)
        # Re-enter the actual app section, switch shop/mode/tab, refresh, then save literal draft text.
        title='Tools <rare>'
        field=root.get_by_label('Название раздела')
        field.fill(title)
        click('+ Создать магазин')
        expect(root.get_by_label('Иконка раздела')).to_have_value('')
        click('Привязки NPC')
        assert not root.locator('.shop-bindings select option[value="shop_1"]').count()
        click('Рецепты')
        root.locator('.shop-picker select').select_option(shop_id)
        tab('roles');tab('shop')
        page.locator('#nav-quest-dialogs').click()
        expect(field).to_have_value(title)
        save_shop()
        expect(root.locator('.shop-page-button b').first).to_have_text(title)
        assert catalog.read()['shops'][shop_id]['pages'][0]['title']==title
        assert 'shop_1' not in catalog.read()['shops']
        root.locator('.shop-picker select').select_option('shop_1')
        root.get_by_label('Название магазина').fill('Новая лавка')
        click('+ Добавить страницу')
        second_page = root.get_by_label('Название раздела')
        second_page.fill('First in game')
        click('Переместить страницу выше');expect(second_page).to_have_value('First in game')
        save_shop()
        assert catalog.read()['shops']['shop_1']['pages'][0]['title']=='First in game'
        page.once('dialog',lambda dialog:dialog.accept());click('Удалить страницу')
        save_shop()
        assert len(catalog.read()['shops']['shop_1']['pages'])==1
        click('Привязки NPC')
        choice=root.locator('.shop-binding-row select').first
        choice.select_option('shop_1');tab('dialogs');tab('shop')
        expect(choice).to_have_value('shop_1')
        with page.expect_response('**/bindings/save') as req:click('Сохранить привязки')
        assert req.value.ok
        click('Рецепты');root.locator('.shop-picker select').select_option(shop_id)
        first_product.click()
        picker=root.get_by_role('dialog', name='Выбор результата')
        expect(picker.get_by_role('button',name='Золото',exact=True)).to_have_count(0)
        picker.get_by_role('button',name='Ресурсы',exact=True).click()
        picker.locator('[data-item-slug="wood"]').click()
        expect(first_product).to_have_attribute('aria-invalid','false')
        save_shop()
        expect(root.get_by_label('Готовность к сборке')).to_contain_text('Все ссылки на товары готовы')
        # Whole-draft validation points to an invalid hidden page rather than posting it.
        click('+ Добавить рецепт')
        click('+ Добавить рецепт')
        root.get_by_role('button',name='Удалить рецепт',exact=True).nth(1).click()
        click('+ Добавить рецепт')
        root.locator('.shop-page-button').nth(1).click()
        before=len(writes)
        click('Сохранить магазин')
        assert len(writes)==before
        expect(root.locator('[data-field="product-1"]')).to_be_focused()
        for i in (1,2):
            root.locator(f'[data-field="product-{i}"]').click()
            picker=root.get_by_role('dialog',name='Выбор результата')
            picker.get_by_role('button',name='Ресурсы',exact=True).click()
            picker.locator('[data-item-slug="wood"]').click()
            root.locator(f'[data-field="add-{i}"]').click()
            picker=root.get_by_role('dialog',name='Выбор ингредиента')
            picker.locator('[data-item-slug="steel"]').click()
        root.locator('[data-field="count-2"]').fill('0');click('Сохранить магазин')
        expect(root.locator('[data-field="count-2"]')).to_be_focused()
        root.locator('[data-field="count-2"]').fill('2')
        save_shop()
        recipes=catalog.read()['shops'][shop_id]['pages'][0]['recipes']
        assert len(set(r['id'] for r in recipes))==len(recipes)==3
        # Gold is selectable as a draft ingredient, never as the result.
        root.locator('[data-field="add-1"]').click()
        picker=root.get_by_role('dialog',name='Выбор ингредиента')
        picker.get_by_role('button',name='Инструменты',exact=True).click()
        expect(picker.locator('[data-item-slug="steel"]')).to_have_count(0)
        picker.get_by_role('button',name='Золото',exact=True).click()
        gold=picker.locator('[data-item-slug="gold"]')
        expect(gold).to_contain_text('Черновик')
        assert gold.locator('.npc-recipe-icon').evaluate("(n)=>getComputedStyle(n).backgroundImage.startsWith('url(')")
        gold.click()
        expect(root.locator('[data-field="qty-1-1"]')).to_be_focused()
        root.locator('[data-field="qty-1-1"]').fill('7')
        for width in (1366,390,320):
            layout(width)
        save_shop()
        assert {'slug':'gold','count':7} in catalog.read()['shops'][shop_id]['pages'][0]['recipes'][1]['ingredients']
        expect(root.get_by_label('Готовность к сборке')).to_contain_text('золото в черновике')
        root.locator('[data-field="ingredient-1-1"]').click()
        page.keyboard.press('Escape')
        expect(root.locator('[data-field="ingredient-1-1"]')).to_be_focused()

        # Server conflict, safe retry, compare and discard only after a successful reload.
        name=root.get_by_label('Название магазина')
        name.fill('local edits')
        changed=catalog.read()
        changed['revision']+=1
        changed['shops'][shop_id]['title']='different saved edit'
        catalog._persist(changed)
        with page.expect_response('**/shop/save') as req:click('Сохранить магазин')
        assert not req.value.ok
        expect(status).to_contain_text('Каталог изменился')
        click('Обновить');expect(flow).to_contain_text('Конфликт версий')
        expect(name).to_have_value('local edits')
        faults['load']=True
        page.once('dialog',lambda dialog:dialog.accept());click('Отменить изменения')
        expect(status).to_contain_text('offline');expect(name).to_have_value('local edits')
        faults['load']=False
        page.once('dialog',lambda dialog:dialog.accept());click('Отменить изменения')
        expect(name).to_have_value('different saved edit')
        expect(root.locator('#quest-dialog-dirty')).to_be_hidden()
        faults['old_agent']=True;click('Обновить')
        expect(flow).to_contain_text('предыдущая версия Host Agent')
        name.fill('local until ready')
        expect(root.get_by_role('button',name='Сохранить магазин')).to_be_disabled()
        click('Привязки NPC')
        choice.select_option(shop_id)
        expect(root.get_by_role('button',name='Сохранить привязки')).to_be_enabled()
        page.once('dialog',lambda dialog:dialog.accept());click('Отменить изменения')
        click('Рецепты')
        faults['old_agent']=False;click('Обновить')
        expect(name).to_have_value('local until ready')
        expect(root.get_by_role('button',name='Сохранить магазин')).to_be_enabled()
        page.once('dialog',lambda dialog:dialog.accept());click('Отменить изменения')
        d=catalog.read()
        d['roles']['jimm']['dialog']='not_found';catalog._persist(d)
        click('Обновить');tab('roles');root.get_by_label('Роль NPC').select_option('jimm')
        expect(flow).to_contain_text('Диалог не найден')
        d.update(roles={},quests={},dialogs={},shops={},assignments={})
        catalog._persist(d);click('Обновить')
        expect(flow).to_contain_text('Нет записей')
        tab('shop');expect(flow).to_contain_text('Пока нет магазинов')
        click('Привязки NPC');expect(flow).to_contain_text('Нет ролей')
        assert not page_errors, page_errors
        expect(page.locator('#toast.error.show')).to_have_count(0)
        browser.close()
        print('PASS: full Control Center, six NPC tabs; keyboard and widths 320/390/768/1366; routes; shop create/edit, page order, binding changes; validation, conflict, unavailable and empty data')


if __name__ == '__main__':
    run()
