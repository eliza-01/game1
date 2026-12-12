"""Exercise the actual registration/filter/Edit controls with the real store/API."""
import json
from pathlib import Path
import re
import shutil
import sys
from tempfile import TemporaryDirectory
import unittest
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'
sys.path.insert(0, str(ROOT / 'system/control-center'))
from api import read_world, write_world
from location_asset_store import LocationAssetStore

try:
    from playwright.sync_api import sync_playwright
except ImportError:
    sync_playwright = None


@unittest.skipUnless(sync_playwright and shutil.which('chromium'), 'Requires Playwright and Chromium')
class LocationCategoryBrowser(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory(); self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.store = LocationAssetStore(root)
        fbx = root / 'gate.fbx'; fbx.write_bytes(b'fixture FBX')
        self.store.register(dict(nameEn='Gate Fixture', category='defence', modelSourcePath=str(fbx), appearanceMode='material'))
        self.old = False
        self.errors = []
        pw = sync_playwright().start(); self.addCleanup(pw.stop)
        browser = pw.chromium.launch(executable_path=shutil.which('chromium'), args=['--no-sandbox']); self.addCleanup(browser.close)
        self.page = browser.new_page(viewport={'width':1280, 'height':500})
        self.page.set_default_timeout(5000)
        self.page.on('pageerror', lambda e: self.errors.append(str(e)))
        scripts = {'atlas-identity.js', 'asset-workflow-dialog.js', 'asset-atlas-editor.js', 'mesh-authoring.js', 'location-category-picker.js', 'deco-assets.js', 'location-publication-state.js', 'location-sync-grouping.js', 'location-asset-workflow.js'}
        html = (STATIC/'index.html').read_text(encoding='utf8')
        self.scripts = [m for m in re.findall(r'<script src="([^"?]+)[^"]*"></script>', html) if m in scripts]
        self.styles = re.findall(r'<link rel="stylesheet" href="([^"?]+)[^"]*">', html)
        html = re.sub(r'<script src="[^"]*"></script>', '', html)
        html = re.sub(r'<link rel="stylesheet" href="[^"]*">', '', html)
        html = html.replace('<div id="location-assets-view" hidden>', '<div id="location-assets-view">')
        html = html.replace('</head>', '''<script>
          const $=id=>document.getElementById(id);
          const esc=v=>String(v??'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
          const toast=(message,error)=>{if(error)throw Error(message);};
          async function request(url,options){const [status,data]=await fixtureRequest(url,options?.method||'GET',options?.body||'{}');if(status!==200)throw Error(data.error);return data;}
          </script></head>''')
        self.html = html
        self.page.expose_function('fixtureRequest', self.route)

    def route(self, url, method, body):
        parsed = urlparse(url); path = parsed.path
        if path == '/api/location-assets' and method == 'GET':
            status, data = read_world.route(parsed, {'location_assets':self.store, 'publication_config':lambda:{'configured':False}}, {})
            if self.old:
                opts = data['options']
                opts['categories'] = [c for c in opts['categories'] if c['id'] != 'gates']
                for g in opts['categoryGroups']:
                    g['categories'] = [c for c in g['categories'] if c['id'] != 'gates']
            return status, data
        if path == '/api/location-assets' and method == 'POST':
            deps = dict.fromkeys(('deco_layouts','locations','monster_spawns','npc_place_spawn','npc_register_spawn','npc_spawns','options_store','publication_credentials','request_active_studio_save','run_timeline_editor_bridge','sync_monster_to_studio','timelines'))
            deps['location_assets'] = self.store
            status, data = write_world.route(path, lambda:json.loads(body), deps)
            return status, data
        if path == '/api/texture-atlases': return 200, {'families':[]}
        if path == '/api/location-assets/studio-history': return 200, {'events':[]}
        return 404, {'error':path}

    def load(self):
        self.page.set_content(self.html)
        for name in self.styles: self.page.add_style_tag(path=STATIC/name)
        for name in self.scripts: self.page.add_script_tag(path=STATIC/name)
        self.page.evaluate('game1LocationAssetsLoad()')
        self.page.locator('#location-asset-category option[value=defence]').wait_for(state='attached')
        self.page.locator('#new-location-asset-main').click()

    def choose(self, selector, category):
        control = self.page.locator(selector).locator('..')
        control.locator('.la-category-trigger').click()
        popup = control.locator('.la-category-popup')
        box = popup.bounding_box()
        self.assertIsNotNone(box)
        self.assertGreaterEqual(box['y'], 0)
        self.assertLessEqual(box['y']+box['height'], self.page.viewport_size['height']+1)
        self.assertLessEqual(box['x']+box['width'], self.page.viewport_size['width']+1)
        popup.locator(f'button[data-category="{category}"]').click()
        self.assertEqual(self.page.locator(selector).input_value(), category)

    def test_registration_filter_refresh_and_edit(self):
        self.page.set_viewport_size({'width':1280,'height':1000})
        self.old=True; self.load()
        self.choose('#location-asset-category', 'defence')
        self.assertEqual(self.page.locator('#location-asset-category option[value=gates]').count(),0)
        self.old=False
        self.page.evaluate('game1LocationAssetsLoad()')
        self.assertEqual(self.page.locator('#location-asset-category').input_value(),'defence')
        self.assertEqual(self.page.locator('#location-asset-category option[value=gates]').count(),1)
        self.choose('#location-asset-category', 'gates')
        self.choose('#location-asset-library-category', 'all')
        self.page.locator('#location-asset-rows [data-select]').click()
        self.choose('[data-la-category]', 'gates')
        self.page.locator('[data-la-action=save-identity]').click()
        self.page.wait_for_function("document.querySelector('.real-estate-workflow-result')?.textContent.includes('Метаданные обновлены')")
        self.assertEqual(self.store.get('gate_fixture')['category'],'gates')
        self.page.locator('[data-la-close]').click()
        self.choose('#location-asset-library-category', 'gates')
        self.assertEqual(self.page.locator('#location-asset-rows [data-select]').count(),1)
        self.assertEqual(self.errors, [])

    def test_fresh_load_small_viewport(self):
        self.load()
        # Put the trigger near the lower viewport edge to exercise positioning.
        self.page.locator('#location-asset-category').locator('..').locator('.la-category-trigger').evaluate("el=>{el.scrollIntoView({block:'end'});}")
        self.choose('#location-asset-category', 'gates')
        self.assertEqual(self.errors, [])
