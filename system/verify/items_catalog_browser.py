"""Offline smoke test for Registered items (requires Playwright + Chromium)."""
import json
import os
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import expect, sync_playwright

STATIC = Path(__file__).resolve().parents[1] / 'control-center/static'
KEY = 'game1.items.columns.v1'


def item(id, sku, slug, kind, published=None, draft=None, retired=False, weapon=None):
    return dict(id=id, sku=sku, slug=slug, name=slug.title(), description='',
                kind=kind, subtype='raw' if kind == 'material' else 'equipment',
                weightGrams=id, referencePrice=id, maxStack=1, iconKey='',
                modelSlug='', balanceId='', balance={'type': weapon} if weapon else None,
                draftRevision=draft, publishedRevision=published, retired=retired, permissions={})


def run():
    html = (STATIC / 'index.html').read_text(encoding='utf-8')
    markup = '<div id="items-view">' + html.split('<div id="items-view" hidden>', 1)[1].split('<div id="kanban-view"', 1)[0]
    page_html = '<!doctype html><meta charset="utf-8"><link href="/items.css" rel="stylesheet">' + markup + """
    <script>
      window.request = async (path, opts) => (await fetch(path, opts)).json();
    </script><script src="/items.js"></script><script>window.game1ItemsLoad();</script>"""
    records = [
        item(40, 'TOOL-000010', 'shovel', 'tool', draft=1, weapon='shovel'),
        item(39, 'TOOL-000002', 'newbie_axe', 'tool', draft=3, weapon='axe'),
        item(12, 'WPN-000012', 'iron_sword', 'weapon', published=1, draft=2, weapon='sword'),
        item(10, 'WPN-000010', 'old_bow', 'weapon', published=1, retired=True, weapon='bow'),
        item(1, 'MAT-000001', 'wood', 'material', published=1),
    ]
    snapshots = {'revision':45, 'items':records, 'options':{
        'kinds':['material', 'weapon', 'tool'], 'subtypes':['raw'], 'models':[], 'profiles':[], 'permissions':[],
    }}
    writes, reads = [], []

    def transport(route):
        path = urlparse(route.request.url).path
        if path == '/': return route.fulfill(content_type='text/html', body=page_html)
        if path == '/items.js': return route.fulfill(content_type='text/javascript', path=STATIC / 'items.js')
        if path == '/items.css': return route.fulfill(content_type='text/css', path=STATIC / 'items.css')
        if path == '/api/items/publish':
            writes.append(route.request.post_data_json)
            records[1].update(publishedRevision=3, draftRevision=None)
            snapshots['revision'] += 1
            return route.fulfill(json=snapshots)
        if path == '/api/items':
            reads.append(path)
            return route.fulfill(json=snapshots)
        return route.abort()

    def columns(page, selector='#items-head th'):
        return page.locator(selector).evaluate_all('(xs) => xs.map(x => x.dataset.column)')

    with sync_playwright() as pw:
        launch = {'executable_path':os.environ['CHROMIUM']} if os.environ.get('CHROMIUM') else {}
        browser = pw.chromium.launch(**launch)
        page = browser.new_page(viewport={'width':430, 'height':850})
        page.route('http://game1.test/**', transport)
        page.goto('http://game1.test/')
        quick = page.locator('#items-unpublished')
        expect(quick).to_have_text('Unpublished (2)')
        defaults = columns(page)
        status_filter = page.locator('#items-filter-status')
        kind = page.locator('#items-filter-kind')
        search = page.locator('#items-search')
        rows = page.locator('#items-rows tr')
        status = lambda slug: rows.filter(has_text=slug).locator('[data-column=status]')
        expect(status('iron_sword')).to_have_text('Published · draft changes')
        expect(status('old_bow')).to_have_text('Retired')
        expect(status('wood')).to_have_text('Published')
        quick.click()
        expect(quick).to_have_attribute('aria-pressed', 'true')
        expect(status_filter).to_have_value('unpublished')
        expect(rows).to_have_count(2)
        expect(rows.first.locator('small')).to_have_text('newbie_axe')
        expect(quick).to_have_text('Unpublished (2)')  # Catalog count, independent of filters.
        search.fill('39')
        expect(rows).to_have_count(1)
        kind.select_option('weapon')
        expect(rows.first).to_have_text('No matching items')
        kind.select_option('tool')
        page.locator('#items-filter-combat-type').select_option('axe')
        expect(rows.first.locator('small')).to_have_text('newbie_axe')
        rows.first.get_by_role('button', name='Edit').click()
        expect(rows.first).to_have_class('active')
        assert len(reads) == 1 and not writes  # Filtering and Edit make no request.

        panel = page.locator('#items-columns')
        panel.locator('summary').click()
        up = panel.get_by_role('button', name='Move Status up')
        up.focus()
        up.press('Enter')
        expect(up).to_be_focused()
        order = columns(page)
        assert order == defaults[:3] + ['status', 'weaponType'] + defaults[5:]
        assert columns(page, '#items-rows tr.active td') == order
        expect(rows.first.locator('[data-column=sku]')).to_have_text('TOOL-000002')
        expect(rows.first.locator('[data-column=status]')).to_have_text('Unpublished')
        assert not writes

        page.get_by_role('button', name='Refresh', exact=True).click()
        expect(page.locator('#items-filter-combat-type')).to_have_value('axe')
        expect(rows.first).to_have_class('active')
        page.reload()
        expect(quick).to_have_text('Unpublished (2)')
        assert columns(page) == order
        assert columns(page, '#items-rows tr:first-child td') == order
        panel.locator('summary').click()
        panel.get_by_role('button', name='Reset column order').click()
        assert columns(page) == defaults

        quick.click()
        rows.filter(has_text='newbie_axe').get_by_role('button', name='Edit').click()
        page.once('dialog', lambda dialog: dialog.accept())
        page.locator('#items-publish').click()
        expect(quick).to_have_text('Unpublished (1)')
        expect(rows.first.locator('small')).to_have_text('shovel')
        assert writes == [{'revision':45,'id':39}]
        status_filter.select_option('changes')
        expect(rows.first.locator('small')).to_have_text('iron_sword')
        expect(rows).to_have_count(1)
        expect(quick).to_have_attribute('aria-pressed', 'false')

        # Unknown, removed, duplicated and new columns: recover a complete order.
        page.evaluate('([k, v]) => localStorage.setItem(k, v)', [KEY, json.dumps(['status', 'gone', 'status', 'sku', {}])])
        page.reload()
        expect(quick).to_have_text('Unpublished (1)')
        assert columns(page) == ['status'] + [col for col in defaults if col != 'status']
        page.evaluate('k => localStorage.setItem(k, "{")', KEY)
        page.reload()
        expect(quick).to_have_text('Unpublished (1)')
        assert columns(page) == defaults

        blocked = browser.new_page()
        blocked.add_init_script('Object.defineProperty(window, "localStorage", {get() {throw Error("blocked")}})')
        blocked.route('http://game1.test/**', transport)
        blocked.goto('http://game1.test/')
        expect(blocked.locator('#items-unpublished')).to_have_text('Unpublished (1)')
        assert columns(blocked) == defaults
        blocked.locator('#items-columns summary').click()
        blocked.get_by_role('button', name='Move Status up').click()
        assert columns(blocked) == order
        browser.close()
        print('PASS: publication count, filter, Edit, sorting and mock Publish; keyboard column order, reload, reset, invalid and blocked storage')


if __name__ == '__main__':
    run()
