"""M817c: visible house type selector reads existing API without changing pivots."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from types import SimpleNamespace
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'
sys.path.insert(0, str(ROOT / 'system/control-center'))
from api import real_estate
from real_estate.placement import RealEstatePlacementStore


def cf(x=0):
    return [x, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]


def capture(slug, plot):
    return {'schemaVersion': 2, 'houseSlug': slug, 'plotIndex': plot,
            'plotVolume': f'plot_{plot:02d}_volume', 'worldCFrame': cf(plot),
            'plotCFrame': cf(), 'localCFrame': cf(plot), 'houseAnchorLocalCFrame': cf(),
            'houseAnchorWorldCFrame': cf(plot), 'scale': 1.0}


class PlacementPicker(unittest.TestCase):
    def test_browser_reads_registered_and_independent_types(self):
        try:
            from playwright.sync_api import sync_playwright
        except ImportError:
            self.skipTest('Playwright unavailable')
        chromium = shutil.which('chromium') or shutil.which('google-chrome')
        with tempfile.TemporaryDirectory() as temp, sync_playwright() as pw:
            if not chromium and not Path(pw.chromium.executable_path).exists():
                self.skipTest('Chromium unavailable')
            root = Path(temp)
            (root / '.control-center').mkdir()
            registered = [{'slug': 'house_level1_01'}, {'slug': 'house_level5_01'}]
            houses = SimpleNamespace(snapshot=lambda: {'items': registered}, get=lambda slug: None)
            store = RealEstatePlacementStore(root, houses)
            for level, count in [(1, 40), (2, 39), (5, 40)]:
                slug = f'house_level{level}_01'
                for plot in range(1, count+1):
                    store.bind(slug, plot, capture(slug, plot))
            before = store.snapshot()
            sources = {'real_estate': houses, 'real_estate_placements': store,
                       'publication_config': lambda: {'configured': False}}
            status, reg = real_estate.read(urlparse('/api/real-estate'), sources)
            self.assertEqual(status, 200)
            status, bindings = real_estate.read(urlparse('/api/real-estate/placements'), sources)
            self.assertEqual(status, 200)
            html = (STATIC/'index.html').read_text(encoding='utf-8')
            fragment = html.split('<div class="panel character-card real-estate-placement"', 1)[1].split('</div></div></div>\n<section id="mechanics-view"', 1)[0]
            markup = '<div id="real-estate-view"><div class="panel character-card real-estate-placement"'+fragment+'</div>'
            browser = pw.chromium.launch(executable_path=chromium, args=['--no-sandbox'])
            try:
                page = browser.new_page()
                page.set_content(markup)
                page.add_style_tag(path=str(STATIC/'real-estate.css'))
                page.evaluate('''([reg,bindings])=>{
                    window.reg=reg;window.bindings=bindings;window.fail=false;
                    const storage=new Map();Object.defineProperty(window,'localStorage',{value:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v)}});
                    window.$=id=>document.getElementById(id);
                    window.esc=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('"','&quot;');
                    window.realEstateRows=()=>window.reg.items;
                    window.request=async path=>{if(path!=='/api/real-estate/placements')throw Error('unexpected write');if(window.fail)throw Error('offline');return window.bindings;};
                    window.toast=()=>{};
                    localStorage.setItem('game1.realEstate.placement',JSON.stringify({house:'house_level5_01',plot:40}));
                }''', [reg,bindings])
                page.add_script_tag(path=str(STATIC/'real-estate-placement.js'))
                page.evaluate('game1RealEstatePlacementLoad()')
                select=page.locator('#re-placement-house-options')
                self.assertEqual(select.input_value(), 'house_level5_01')
                self.assertEqual(select.locator('option[value="house_level1_01"]').inner_text(), 'house_level1_01 · 40 binds')
                self.assertIn('unregistered', select.locator('option[value="house_level2_01"]').inner_text())
                select.select_option('house_level1_01')
                self.assertEqual(page.locator('#re-placement-summary').inner_text(), '40 / 50 plot bindings')
                self.assertEqual(page.locator('#re-placement-rows [data-placement-action="place"]').count(), 40)
                self.assertTrue(page.locator('#re-placement-place-all').is_enabled())
                # Model registration can disappear; its independent pivots remain selectable.
                page.evaluate("window.reg.items=window.reg.items.filter(v=>v.slug!=='house_level1_01');game1RealEstatePlacementRender()")
                self.assertEqual(select.input_value(), 'house_level1_01')
                self.assertIn('unregistered', select.locator('option[value="house_level1_01"]').inner_text())
                self.assertEqual(page.locator('#re-placement-rows [data-placement-action="place"]').count(), 40)
                select.select_option('__custom__')
                field=page.locator('#re-placement-house')
                self.assertTrue(field.is_visible())
                field.fill('house_level7_01')
                self.assertTrue(page.locator('#re-placement-bind').is_enabled())
                self.assertFalse(page.locator('#re-placement-place-all').is_enabled())
                field.fill('invalid')
                self.assertFalse(page.locator('#re-placement-bind').is_enabled())
                select.select_option('')
                self.assertFalse(field.is_visible())
                self.assertEqual(page.locator('#re-placement-rows [data-placement-action="place"]').count(),119)
                page.evaluate('window.fail=true;game1RealEstatePlacementLoad()')
                self.assertIn('offline', page.locator('#re-placement-status').inner_text())
                self.assertIn('not loaded', page.locator('#re-placement-summary').inner_text())
                self.assertIn('not loaded', page.locator('#re-placement-rows').inner_text())
                page.evaluate('window.fail=false;game1RealEstatePlacementLoad()')
                self.assertEqual(page.locator('#re-placement-rows [data-placement-action="place"]').count(),119)
                self.assertEqual(store.snapshot(),before)
            finally:
                browser.close()
