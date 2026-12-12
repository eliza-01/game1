"""M808: one saved option; no recoil work when OFF, preserve combat/gathering/audio."""
from pathlib import Path
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from options_store import OptionsStore
from api import read_world, write_world


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


def request(store, method, payload=None):
    if method == 'GET':
        return read_world.route(urlparse('/api/options'), {'options': store}, lambda: {})
    deps = dict.fromkeys(('deco_layouts', 'location_assets', 'locations', 'monster_spawns',
        'npc_place_spawn', 'npc_register_spawn', 'npc_spawns', 'publication_credentials',
        'request_active_studio_save', 'run_timeline_editor_bridge', 'sync_monster_to_studio', 'timelines'))
    deps['options_store'] = store
    return write_world.route('/api/options', lambda: payload, deps)


class WeaponBounceOptions(unittest.TestCase):
    def test_migration_and_api_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = OptionsStore(Path(tmp))
            legacy = store.snapshot()
            self.assertIs(legacy['combat'].pop('weaponBounceEnabled'), False)
            legacy['combat']['stateDurationSeconds'] = 8.5
            store.manifest_path.write_text(json.dumps(legacy), encoding='utf-8')
            store = OptionsStore(Path(tmp))
            expected = {**legacy, 'combat': {**legacy['combat'], 'weaponBounceEnabled': False}}
            self.assertEqual(store.snapshot(), expected)
            for enabled in (True, False):
                status, saved = request(store, 'POST', {'combat': {'weaponBounceEnabled': enabled}})
                self.assertEqual(status, 200, saved)
                store = OptionsStore(Path(tmp))
                status, current = request(store, 'GET')
                self.assertEqual(status, 200)
                self.assertIs(current['combat']['weaponBounceEnabled'], enabled)
                self.assertEqual(current['combat']['stateDurationSeconds'], 8.5)
                self.assertIn('weaponBounceEnabled = ' + str(enabled).lower(), store.registry_path.read_text())
                store.update({'combat': {'stateDurationSeconds': 8.5}})
                self.assertIs(store.snapshot()['combat']['weaponBounceEnabled'], enabled)

    def test_invalid_is_atomic(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = OptionsStore(Path(tmp))
            original = store.manifest_path.read_bytes(), store.registry_path.read_bytes()
            for value in (0, 1, None, 'false', [], {}):
                status, response = request(store, 'POST', {'combat': {'weaponBounceEnabled': value}})
                self.assertEqual(status, 400, response)
                self.assertEqual(original, (store.manifest_path.read_bytes(), store.registry_path.read_bytes()))

    def test_runtime_and_ui_wiring(self):
        html, js = read('system/control-center/static/index.html'), read('system/control-center/static/options.js')
        self.assertIn('id="option-weapon-bounce-enabled" type="checkbox"', html)
        self.assertIn('options.js?v=808', html)
        self.assertIn("$('option-weapon-bounce-enabled').checked=combat.weaponBounceEnabled===true", js)
        self.assertIn("weaponBounceEnabled:$('option-weapon-bounce-enabled').checked", js)
        server = read('src/server/combat/WeaponBounceService.luau')
        client = read('src/client/combat/WeaponBounceController.luau')
        self.assertLess(server.index('if not WeaponBounceConfig.Enabled then return end'), server.index('Instance.new("Folder")'))
        self.assertLess(client.index('if not WeaponBounceConfig.Enabled then return end'), client.index('WeaponBounceEffectPool.new('))
        self.assertLess(client.index('if not WeaponBounceConfig.Enabled then return end'), client.index('WaitForChild(WeaponBounceConfig.RemoteName)'))
        attack = read('src/server/combat/AttackService.luau')
        self.assertIn('if not WeaponBounceConfig.Enabled or not AttackSessionStore.CanBounce', attack)

    def test_actual_melee_arc(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua unavailable')
        subprocess.run([lua, 'system/verify/weapon_bounce_m808.lua'], cwd=ROOT, check=True, timeout=15)



try:
    from playwright.sync_api import sync_playwright
except ImportError:
    sync_playwright = None


@unittest.skipUnless(sync_playwright and shutil.which('chromium'), 'Requires Chromium and Playwright')
class WeaponBounceBrowser(unittest.TestCase):
    def test_save_reload_real_ui(self):
        static = ROOT / 'system/control-center/static'
        html = re.sub(r'<script src="[^"]*"></script>|<link rel="stylesheet" href="[^"]*">', '', (static / 'index.html').read_text(encoding='utf-8'))
        with tempfile.TemporaryDirectory() as tmp:
            store = OptionsStore(Path(tmp))
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=shutil.which('chromium'), args=['--no-sandbox'])
                page = browser.new_page(viewport={'width': 1200, 'height': 800})
                page.set_default_timeout(5000)
                errors = []
                page.on('pageerror', lambda e: errors.append(str(e)))
                page.expose_function('fixtureRequest', lambda method, body: list(request(store, method, json.loads(body))))
                page.set_content(html)
                page.add_script_tag(content="""window.$=id=>document.getElementById(id); window.esc=s=>String(s); window.messages=[]; window.toast=(message,error)=>messages.push([message,!!error]); window.request=async (url,opts)=>{const [status,data]=await fixtureRequest(opts?.method||'GET',opts?.body||'{}'); if(status!==200)throw Error(data.error);return data}; $('options-view').hidden=false; document.querySelector('[data-option-section=combat]').open=true;""")
                page.add_script_tag(path=static / 'options.js')
                page.evaluate('game1OptionsLoad()')
                field = page.locator('#option-weapon-bounce-enabled')
                self.assertFalse(field.is_checked())
                for enabled in (True, False):
                    field.set_checked(enabled, force=True)
                    page.locator('#save-combat-options').click(force=True)
                    page.wait_for_function("!game1OptionsState.saving && messages.length>0")
                    self.assertIs(store.snapshot()['combat']['weaponBounceEnabled'], enabled)
                    page.evaluate('game1OptionsLoad()')
                    self.assertEqual(field.is_checked(), enabled)
                    self.assertFalse(page.evaluate('messages.some(m=>m[1])'))
                    page.evaluate('messages.length=0')
                self.assertFalse(errors, errors)
                browser.close()

if __name__ == '__main__':
    unittest.main()
