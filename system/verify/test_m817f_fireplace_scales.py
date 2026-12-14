"""M817f: one tuning document, real API/UI, mount clone and native acceptance boundary."""
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch
from urllib.parse import urlparse
import json
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'
sys.path.insert(0, str(ROOT / 'system/control-center'))
from mechanics import settings
from api import mechanics
from api.write_dispatch import dispatch_post
from socket_volume_store import SocketVolumeStore, TYPES


def fixture():
    return {**{k: 120 if k.endswith('DurationSeconds') else 30 for k in settings.FIELD_LIMITS},
            'HouseAttachmentScales': {'house_level2_01': {'FuelScale': 0.5, 'PotScale': 0.5}}}


def box():
    return {'frame': [0,0,0,1,0,0,0,1,0,0,0,1], 'size': [2,3,4]}


class M817f(unittest.TestCase):
    def test_validate_sparse_factors_and_projection(self):
        data = fixture()
        for bad in (0, -0.5, 11, float('nan'), float('inf'), True, '0.5'):
            malformed = deepcopy(data)
            malformed['HouseAttachmentScales']['house_level2_01']['FuelScale'] = bad
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                settings.validate(malformed)
        for badslug in ('house_level2_01_remesh', 'House_level2_01', 'x"\n', 5):
            malformed = deepcopy(data)
            malformed['HouseAttachmentScales'][badslug] = {'FuelScale': 1, 'PotScale': 1}
            with self.subTest(slug=badslug), self.assertRaises(ValueError):
                settings.validate(malformed)
        data['HouseAttachmentScales']['house_level5_01'] = {'FuelScale': 1, 'PotScale': 1}
        self.assertNotIn('house_level5_01', settings.validate(data)['HouseAttachmentScales'])
        self.assertIn('["house_level2_01"] = table.freeze({FuelScale = 0.5, PotScale = 0.5})', settings.render_luau(data))
        settings.verify(ROOT)

    def test_shared_api_conflict_and_atomic_save(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / 'config/mechanics/fireplace.json'
            output = root / 'src/shared/world/FireplaceMechanicsTuning.luau'
            for path in (source, output): path.parent.mkdir(parents=True)
            source.write_text(json.dumps(fixture()), encoding='utf-8')
            output.write_text(settings.render_luau(fixture()), encoding='utf-8')
            with patch.object(settings, 'SOURCE', source), patch.object(settings, 'OUTPUT', output):
                status, result = mechanics.route(urlparse('/api/mechanics/fireplace-settings'))
                self.assertEqual(status, 200)
                self.assertEqual(result['attachmentScaleLimits'], settings.SCALE_LIMITS)
                old = result['settings']; updated = deepcopy(old)
                updated['HouseAttachmentScales']['house_level2_01']['PotScale'] = 0.75
                status, result = dispatch_post('/api/mechanics/fireplace-settings',lambda: {'expected':old,'settings':updated},{})
                self.assertEqual(status, 200)
                self.assertEqual(result['settings'], updated)
                settings.verify(root)
                status, _ = dispatch_post('/api/mechanics/fireplace-settings',lambda: {'expected':old,'settings':old},{})
                self.assertEqual(status, 409)
                changed = dict(updated, FuelDurationSeconds=180)
                self.assertEqual(settings.save(changed,updated), changed)
                self.assertEqual(settings.load()['HouseAttachmentScales'],updated['HouseAttachmentScales'])
                # Failed export restores both files, not just JSON.
                before = source.read_bytes(),output.read_bytes()
                original = settings._atomic
                def once(path,content):
                    if path == output and 'FuelDurationSeconds = 181' in content: raise OSError('fixture write failure')
                    return original(path,content)
                with patch.object(settings,'_atomic',once),self.assertRaises(OSError):
                    settings.save(dict(changed,FuelDurationSeconds=181),changed)
                self.assertEqual(before,(source.read_bytes(),output.read_bytes()))
                output.write_text('stale',encoding='utf-8')
                with self.assertRaisesRegex(ValueError,'projection is stale'): settings.verify(root)

    def test_runtime_contract_and_scaled_clone(self):
        mount=(ROOT/'src/server/world/HouseSocketAssetMount.luau').read_text(encoding='utf-8')
        service=(ROOT/'src/server/world/HouseFireplaceService.luau').read_text(encoding='utf-8')
        config=(ROOT/'src/shared/world/FireplaceMechanicsConfig.luau').read_text(encoding='utf-8')
        self.assertIn('HouseAttachmentScales = Tuning.HouseAttachmentScales',config)
        self.assertIn('kind == "house" and type(slug) == "string" then Config.HouseAttachmentScales[slug] else nil',service)
        self.assertIn('fuelScale = if scales then scales.FuelScale else 1',service)
        self.assertIn('potScale = if scales then scales.PotScale else 1',service)
        self.assertIn('Mount.Spawn(slug, state.runtimeFolder, state.socket, nil, state.fuelScale)',service)
        self.assertIn('Mount.Spawn("cooking_pot_01", state.runtimeFolder, state.potMountSocket, ownerHeading, state.potScale)',service)
        self.assertIn('replaceFuel(state, "embers_01")',service)
        self.assertIn('replaceFuel(state, "firewood_01")',service)
        spawn=mount.split('function Mount.Spawn',1)[1].split('function Mount.CloneAligned',1)[0]
        self.assertLess(spawn.index('source:Clone()'),spawn.index('model:ScaleTo('))
        self.assertLess(spawn.index('model:ScaleTo('),spawn.index('BoneModelMount.CreateGrip('))
        self.assertLess(spawn.index('BoneModelMount.Place('),spawn.index('model.Parent = parent'))
        self.assertNotIn('ScaleTo(',mount.split('function Mount.CloneAligned',1)[1])
        self.assertIn('fireplace_settings.verify(self.root)',(ROOT/'system/control-center/services/location_runtime_build.py').read_text())
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua unavailable for mount block doubles')
        # Execute the exact standard-Lua scaling block from the Luau method.
        # Native Roblox Model:ScaleTo / Bone transforms still require Studio.
        block=spawn[spawn.index('    if scale and scale ~= 1 then'):spawn.index('    local fromBone')]
        with TemporaryDirectory() as tmp:
            script=Path(tmp)/'scale.lua'
            script.write_text('''table.freeze=function(t)return t end
local tuning = assert(loadfile(arg[1]))()
assert(tuning.HouseAttachmentScales.house_level2_01.FuelScale==0.5)
local function apply(model, scale)
  local slug='test'
  local warn=function() end
'''+block+'''  return model
end
local prototype={scale=2}
local function clone(fails)
  local m={scale=prototype.scale,calls=0}
  function m:GetScale() return self.scale end
  function m:ScaleTo(value) if fails then error('fixture') end;self.scale=value;self.calls=self.calls+1 end
  function m:Destroy() self.destroyed=true end
  return m
end
local m=clone(false);assert(apply(m,0.5)==m and m.scale==1 and m.calls==1)
local n=clone(false);assert(apply(n,1)==n and n.scale==2 and n.calls==0)
local p=clone(false);assert(apply(p,nil)==p and p.scale==2 and p.calls==0)
local q=clone(true);assert(apply(q,0.5)==nil and q.destroyed)
assert(prototype.scale==2)
''',encoding='utf-8')
            projection=Path(tmp)/'tuning.lua';projection.write_text(settings.render_luau(fixture()),encoding='utf-8')
            subprocess.run([lua,str(script),str(projection)],check=True,timeout=15)

    def test_browser_real_socket_store_and_fireplace_api(self):
        try: from playwright.sync_api import sync_playwright
        except ImportError: self.skipTest('Playwright unavailable')
        chromium=shutil.which('chromium') or shutil.which('google-chrome')
        with TemporaryDirectory() as tmp,sync_playwright() as pw:
            if not chromium and not Path(pw.chromium.executable_path).exists(): self.skipTest('Chromium unavailable')
            root=Path(tmp)
            source=root/'fireplace.json';output=root/'FireplaceMechanicsTuning.luau'
            source.write_text(json.dumps(fixture()),encoding='utf-8');output.write_text(settings.render_luau(fixture()),encoding='utf-8')
            manifest=root/'assets/manifests/socket-volumes.json';registry=root/'src/shared/world/SocketVolumeRegistry.luau'
            for path in (manifest,registry):path.parent.mkdir(parents=True)
            door='door_01_hinge_socket';fire='fireplace_01_socket'
            def asset(slug,names,domain='real_estate'):
                return {'slug':slug,('skeleton' if domain=='real_estate' else 'fbxAnalysis'):{'meshes':[{'bones':[{'name':name} for name in names]}]}}
            houses=[asset('house_level2_01',[door]),asset('house_level5_01',[door,fire])]
            locations=[asset('campfire_01',['fire_socket','cooking_pot_01_socket'],'location_assets'),asset('tree_01',[],'location_assets')]
            record={'groups':{},'sockets':{fire:{'anchor':fire,'group':'$plot','use':box(),'aim':box()}}}
            manifest.write_text(json.dumps({'schemaVersion':1,'revision':1,'records':{'real_estate':{'house_level5_01':record},'location_assets':{}}}),encoding='utf-8')
            store=SocketVolumeStore(root,{'real_estate':SimpleNamespace(list=lambda:houses),'location_assets':SimpleNamespace(list=lambda:locations)})
            original=manifest.read_bytes(),registry.read_bytes()
            def bridge(path,options=None):
                if path=='/api/socket-volumes': return [200,store.overview()]
                if options and options.get('method')=='POST':return list(dispatch_post(path,lambda:json.loads(options['body']),{}))
                return list(mechanics.route(urlparse(path)))
            with patch.object(settings,'SOURCE',source),patch.object(settings,'OUTPUT',output):
                browser=pw.chromium.launch(executable_path=chromium,args=['--no-sandbox'])
                try:
                    page=browser.new_page(viewport={'width':1150,'height':750})
                    html=(STATIC/'index.html').read_text(encoding='utf-8')
                    fragment=html.split('<div id="sockets-view" hidden>',1)[1].split('<div id="options-view" hidden>',1)[0]
                    page.set_content('<div id="sockets-view">'+fragment)
                    page.add_style_tag(path=str(STATIC/'asset-manager.css'))
                    page.expose_function('bridge',bridge)
                    page.evaluate('''()=>{window.$=id=>document.getElementById(id);window.toast=()=>{};window.game1OptionsLoad=()=>{};
                    window.request=async(path,options)=>{const [status,data]=await bridge(path,options);if(status>=400)throw Error(data.error);return data}}''')
                    page.add_script_tag(path=str(STATIC/'socket-volumes.js'))
                    page.evaluate('game1SocketsLoad()')
                    selector=page.locator('#socket-asset-select');fuel=page.locator('[name=FuelScale]');pot=page.locator('[name=PotScale]')
                    fuel.wait_for();self.assertEqual(selector.input_value(),'house_level2_01')
                    self.assertEqual(fuel.input_value(),'0.5');self.assertEqual(pot.input_value(),'0.5')
                    self.assertIn('missing in source',page.locator('.socket-scale-warning').inner_text())
                    self.assertFalse(page.locator('.socket-card').nth(1).get_attribute('open') is not None)
                    pot.fill('0.8');page.locator('.socket-scale-form button').click()
                    page.wait_for_function("!document.querySelector('.socket-scale-form button').disabled")
                    self.assertEqual(settings.load()['HouseAttachmentScales']['house_level2_01']['PotScale'],0.8)
                    self.assertEqual(original,(manifest.read_bytes(),registry.read_bytes()))
                    selector.select_option('house_level5_01');self.assertEqual(pot.input_value(),'1')
                    self.assertEqual(fuel.input_value(),'1');self.assertEqual(page.locator('.socket-scale-warning').count(),0)
                    self.assertIn('Registered',page.locator('.socket-card').nth(2).inner_text())
                    selector.select_option('house_level2_01');self.assertEqual(pot.input_value(),'0.8')
                    # A second editor changes timers. Stale scale save must not overwrite it.
                    old=settings.load();settings.save(dict(old,FuelDurationSeconds=200),old)
                    fuel.fill('0.6');page.locator('.socket-scale-form button').click()
                    page.wait_for_function("document.querySelector('.socket-card [role=status]').textContent.includes('changed elsewhere')")
                    self.assertEqual(settings.load()['FuelDurationSeconds'],200)
                    self.assertEqual(settings.load()['HouseAttachmentScales']['house_level2_01']['FuelScale'],0.5)
                    page.locator('#socket-refresh').click();fuel.wait_for();self.assertEqual(fuel.input_value(),'0.5')
                    page.set_viewport_size({'width':420,'height':750})
                    self.assertTrue(page.locator('.socket-scale-form').evaluate('(el)=>el.scrollWidth <= el.clientWidth+1'))
                    page.locator('#socket-nav-location_assets').click();selector.locator('option[value=campfire_01]').wait_for(state='attached')
                    self.assertEqual(selector.locator('option').count(),1);self.assertEqual(fuel.count(),0)
                    page.locator('#socket-nav-settings').click();self.assertTrue(page.locator('#socket-settings-panel').is_visible())
                    page.locator('#socket-nav-real_estate').click();fuel.wait_for();self.assertEqual(selector.input_value(),'house_level2_01')
                    self.assertEqual(pot.input_value(),'0.8')
                finally: browser.close()


if __name__=='__main__':unittest.main()
