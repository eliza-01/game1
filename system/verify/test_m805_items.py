"""M805 material catalog / API / browser round trip; no live inventory mutation."""
from copy import deepcopy
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.item_catalog import ItemCatalog, MANIFEST, RUNTIME, validate
from api.read_dispatch import dispatch
from api.write_dispatch import dispatch_post
from services.gameplay_icon_library import DEFAULTS

try:
    from playwright.sync_api import sync_playwright
except ImportError:
    sync_playwright = None


class Fixture(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory(); self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / MANIFEST).parent.mkdir(parents=True)
        # Seed test data independently from the user's editable Wood template.
        wood = dict(id=1,slug='wood',name='Wood',description='Material',kind='material',subtype='raw',iconKey='wood',
                    weightGrams=100,referencePrice=1,maxStack=9999,
                    permissions=dict(tradeable=True,droppable=True,destroyable=True,sellable=True,depositable=True))
        (self.root / MANIFEST).write_text(json.dumps(dict(schemaVersion=1,revision=1,items=[wood])),encoding='utf-8')
        self.store = ItemCatalog(self.root)
        self.store.export()

    def get(self):
        status, body = dispatch(urlparse('/api/items'), {'items':self.store}, {})
        self.assertEqual(status, 200)
        return body

    def post(self, payload):
        return dispatch_post('/api/items', lambda: payload, {'items':self.store})

    def payload(self, slug='plank', edit=False, **fields):
        snap = self.get(); row = deepcopy(snap['items'][0]); item_id = row.pop('id')
        row.update(slug=slug, **fields)
        return dict(revision=snap['revision'],id=item_id if edit else None,item=row)


class ItemCatalogTests(Fixture):
    def test_seed_and_runtime_contract(self):
        seed = ItemCatalog(ROOT)
        seed.verify()
        rows = seed.load()['items']
        self.assertTrue(any(x['id']==1 and x['slug']=='wood' for x in rows))
        self.assertIn('wood', DEFAULTS)
        source = (ROOT / RUNTIME).read_text(encoding='utf-8')
        self.assertIn('table.freeze(item.permissions)',source)
        self.assertIn('byId[item.id] = item',source)
        self.assertIn('bySlug[item.slug] = item',source)
        self.assertIn('GetAll = function() return rows end',source)

    def test_actual_lua_catalog(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua interpreter unavailable')
        probe = self.root / 'probe.lua'
        probe.write_text('''local frozen = {}
function table.freeze(value) frozen[value]=true; return value end
local expected = {{id=1,slug="wood",permissions={tradeable=true}}, {id=2,slug="plank",permissions={tradeable=false}}}
game = {GetService=function(_,name)
    assert(name=="HttpService")
    return {JSONDecode=function(_,text)
        assert(text:find('"slug":"wood"',1,true) and text:find('"slug":"plank"',1,true))
        return expected
    end}
end}
local catalog = dofile(arg[1])
assert(catalog.Get(1)==expected[1] and catalog.GetBySlug("wood")==expected[1])
assert(catalog.Get(2)==expected[2] and catalog.GetBySlug("plank")==expected[2])
assert(catalog.Get(3)==nil and catalog.GetBySlug("missing")==nil)
assert(catalog.GetAll()==expected and frozen[expected] and frozen[catalog])
for _,row in ipairs(expected) do assert(frozen[row] and frozen[row.permissions]) end
''',encoding='utf-8')
        self.assertEqual(self.post(self.payload(name='Plank'))[0],200)
        subprocess.run([lua,str(probe),str(self.root / RUNTIME)],check=True,timeout=10)

    def test_create_edit_and_revision(self):
        status, result = self.post(self.payload(name='Plank',subtype='processed',iconKey=''))
        self.assertEqual(status,200); self.assertEqual(result['savedId'],2)
        self.assertEqual(result['revision'],2)
        payload = self.payload('wood',edit=True,weightGrams=150)
        status, result = self.post(payload)
        self.assertEqual(status,200); self.assertEqual(result['savedId'],1)
        self.assertEqual(self.get()['items'][0]['weightGrams'],150)
        self.assertEqual(self.get()['items'][1]['slug'],'plank')
        self.assertEqual(self.post(payload)[0],400) # stale tab
        self.store.verify()
        self.assertEqual(ItemCatalog(self.root).snapshot(),self.get())

    def test_bad_values_and_identity(self):
        before=self.get()
        for payload in [self.payload('wood'),self.payload('WOOD'),self.payload('wood_new',edit=True),self.payload(maxStack=0),self.payload(maxStack=True),self.payload(weightGrams=-1),self.payload(referencePrice=1.5),self.payload(kind='weapon'),self.payload(iconKey='rbxassetid://1'),self.payload(permissions={}),self.payload(description='line\nbreak')]:
            with self.subTest(payload=payload): self.assertEqual(self.post(payload)[0],400)
        self.assertEqual(self.get(),before)
        self.store.verify()

    def test_projection_roundtrip_and_staleness(self):
        name='Доска ]=] " test'
        self.assertEqual(self.post(self.payload(name=name,description='A \\ path'))[0],200)
        source=(self.root / RUNTIME).read_text(encoding='utf-8')
        match=re.search(r'JSONDecode\(\[(=+)\[(.*)\]\1\]\)',source,re.S)
        self.assertEqual(json.loads(match.group(2)),self.get()['items'])
        (self.root / RUNTIME).write_text('stale',encoding='utf-8')
        with self.assertRaisesRegex(ValueError,'stale'): self.store.verify()
        self.store.export(); self.store.verify()
        broken=self.store.load(); broken['items'].append(deepcopy(broken['items'][0]))
        with self.assertRaisesRegex(ValueError,'Duplicate'): validate(broken)


@unittest.skipUnless(sync_playwright and shutil.which('chromium'), 'Requires Playwright and Chromium')
class ItemBrowserTests(Fixture):
    def test_registration_edit_search_navigation(self):
        html=(STATIC/'index.html').read_text(encoding='utf-8')
        html=re.sub(r'<script src="[^"]*"></script>','',html)
        html=re.sub(r'<link rel="stylesheet" href="[^"]*">','',html)
        source=(STATIC/'character-assets.js').read_text(encoding='utf-8')
        # Exercise the actual navigation function without unrelated asset fetches.
        view_fn=source[source.index('function setView('):source.index('function setForm(')]
        view_constants='\n'.join(line for line in source.splitlines() if line.startswith('const ASSET_MANAGER_'))
        binding=re.search(r"\$\('nav-items'\)\.onclick=\(\)=>setView\('items'\);",source).group(0)
        def route(url,method,body):
            if method=='GET': return list(dispatch(urlparse(url),{'items':self.store},{}))
            return list(self.post(json.loads(body)))
        with sync_playwright() as pw:
            browser=pw.chromium.launch(executable_path=shutil.which('chromium'),args=['--no-sandbox'])
            page=browser.new_page(viewport={'width':1400,'height':900}); page.set_default_timeout(5000)
            errors=[]; page.on('pageerror',lambda e: errors.append(str(e)))
            page.expose_function('fixtureRequest',route)
            page.set_content(html)
            page.add_style_tag(path=STATIC/'asset-manager.css'); page.add_style_tag(path=STATIC/'items.css')
            page.add_script_tag(content="const $=id=>document.getElementById(id); const state={}; async function request(url,opts){const [s,d]=await fixtureRequest(url,opts?.method||'GET',opts?.body||'{}');if(s!==200)throw Error(d.error);return d;}")
            page.add_script_tag(path=STATIC/'items.js')
            page.add_script_tag(content=view_constants+'\n'+view_fn+'\n'+binding)
            page.locator('#nav-items').click()
            page.locator('#items-rows').get_by_text('Wood',exact=True).wait_for()
            self.assertTrue(page.locator('#characters-view').is_hidden())
            self.assertTrue(page.locator('#items-form [name=slug]').evaluate('(e)=>e.readOnly'))
            page.locator('#items-form [name=weightGrams]').fill('200'); page.locator('#items-save').click()
            page.locator('#items-status').get_by_text('Saved',exact=False).wait_for()
            self.assertEqual(self.store.load()['items'][0]['weightGrams'],200)
            page.locator('#items-new').click(); page.locator('#items-form [name=slug]').fill('plank'); page.locator('#items-form [name=name]').fill('Plank'); page.locator('#items-form [name=subtype]').select_option('processed')
            page.locator('#items-save').click(); page.locator('#items-rows').get_by_text('Plank',exact=True).wait_for()
            self.assertEqual(self.store.load()['items'][1]['id'],2)
            page.locator('#items-search').fill('wood'); self.assertEqual(page.locator('#items-rows tr').count(),1)
            page.locator('#items-rows button').click(); self.assertEqual(page.locator('#items-form [name=weightGrams]').input_value(),'200')
            page.evaluate("setView('characters')"); self.assertTrue(page.locator('#items-view').is_hidden())
            page.locator('#nav-items').click(); page.locator('#items-status').get_by_text('Catalog revision',exact=False).wait_for()
            self.assertFalse(errors,errors)
            browser.close()
