"""HUD controls authoring, validation, projection and device-local conflicts."""
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from api import read_world, write_world
from options_store import OptionsStore


ENDPOINT = '/api/options/hud-controls'


class HudControls(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.store = OptionsStore(Path(temp.name))

    def get_settings(self):
        code, data = read_world.route(urlparse(ENDPOINT), {'options': self.store}, {})
        self.assertEqual(code, 200)
        return data

    def save(self, device, settings, expected=None):
        return write_world.route(ENDPOINT, lambda: {
            'device': device, 'settings': settings, 'expected': expected if expected is not None else {},
        }, {'options_store': self.store})

    def test_device_metadata_and_sparse_projection(self):
        view = self.get_settings()
        self.assertEqual(view['hudControls'], {})
        self.assertNotIn('hudControls', self.store.snapshot())
        self.assertNotIn('hudControls', self.store.registry_path.read_text(encoding='utf-8'))
        desktop = {row['id']: row for row in view['devices']['desktop']}
        mobile = {row['id']: row for row in view['devices']['mobile']}
        base = {'Coins','Settings','InventoryToggle','QuestToggle','HotbarPage','QuickbarSlots',
                'SkillsToggle','EmotesToggle','QuestTracking','NpcTalk','WorldDoors','WorldLocks','WorldInteractions'}
        self.assertEqual(set(desktop),base|{'WorldButtonGroup'})
        self.assertEqual(set(mobile),base|{'Attack','Aim','Jump','ActionShortcuts','WorldButtonGroup'})
        for device, rows in (('desktop',desktop),('mobile',mobile)):
            group = rows.pop('WorldButtonGroup')
            self.assertEqual(group['group'], 'world')
            self.assertEqual(group['fields'], ['offsetXPx','offsetYPx'])
            self.assertNotIn('maxFramePx', group)
            self.assertEqual('shortcuts' in group['help'], device == 'mobile')
        self.assertEqual(list(dict.fromkeys(row['group'] for row in mobile.values())),
                         ['navigation','quickbar','combat','quests','world','resources'])
        self.assertTrue(desktop['Coins']['frameDefault'])
        self.assertEqual(desktop['Coins']['iconDefaultPct'], 61)
        for controls in (desktop, mobile):
            self.assertTrue(controls['Settings']['frameDefault'])
            self.assertEqual(controls['Settings']['iconDefaultPct'], 61)
            self.assertEqual(controls['Settings']['frameLabel'], 'Black background')
            self.assertEqual(controls['Settings']['frameAutoSource'], 'topbar')
            self.assertFalse(controls['Settings']['classicStyle']['frameDefault'])
            self.assertEqual(controls['Settings']['classicStyle']['frameAutoPx'], 44)
            self.assertFalse(controls['InventoryToggle']['frameDefault'])
            self.assertNotIn('frameLabel', controls['Coins'])
        self.assertIsNone(mobile['Attack']['frameDefault'])
        self.assertEqual({key: row['maxFramePx'] for key,row in desktop.items()},
                         {'Coins':100,'Settings':100,'InventoryToggle':100,'QuestToggle':100,
                          'SkillsToggle':100,'EmotesToggle':100,'HotbarPage':72,'QuickbarSlots':72,'QuestTracking':64,
                          'NpcTalk':96,'WorldDoors':112,'WorldLocks':112,'WorldInteractions':112})
        self.assertEqual({key: row['maxFramePx'] for key,row in mobile.items()},
                         {'Coins':84,'Settings':84,'InventoryToggle':84,'QuestToggle':64,
                          'Aim':88,'Attack':144,'Jump':88,'HotbarPage':72,'QuickbarSlots':72,'ActionShortcuts':72,
                          'SkillsToggle':64,'EmotesToggle':64,'QuestTracking':64,'NpcTalk':96,
                          'WorldDoors':112,'WorldLocks':112,'WorldInteractions':112})
        self.assertEqual({key for key,row in desktop.items() if not row['frameAffectsHitArea']}, {'Coins'})
        self.assertEqual({key for key,row in mobile.items() if not row['frameAffectsHitArea']}, {'Coins'})
        self.assertEqual(view['mobileAutoReferenceViewport'], {'width': 390, 'height': 750})
        self.assertEqual({key: row['frameAutoPx'] for key,row in desktop.items()},
                         {'Coins':56,'Settings':46,'InventoryToggle':44,'QuestToggle':44,
                          'SkillsToggle':44,'EmotesToggle':44,'HotbarPage':24,'QuickbarSlots':48,'QuestTracking':44,
                          'NpcTalk':52,'WorldDoors':44,'WorldLocks':44,'WorldInteractions':44})
        self.assertEqual({key: row['frameAutoPx'] for key,row in mobile.items()},
                         {'Coins':56,'Settings':46,'InventoryToggle':44,'QuestToggle':40,'SkillsToggle':18,'EmotesToggle':18,
                          'Aim':43,'Attack':95,'Jump':43,'HotbarPage':24,'QuickbarSlots':48,'ActionShortcuts':43,
                          'NpcTalk':52,'QuestTracking':44,'WorldDoors':52,'WorldLocks':52,'WorldInteractions':52})
        self.assertEqual({key for key,row in mobile.items() if row['frameResponsive']},
                         {'Settings','QuestToggle','SkillsToggle','EmotesToggle','Aim','Attack','Jump','HotbarPage',
                          'QuickbarSlots','ActionShortcuts','WorldDoors','WorldLocks','WorldInteractions'})
        self.assertEqual({key for key,row in desktop.items() if row['frameResponsive']},{'Settings','HotbarPage','QuickbarSlots'})

        options_before = self.store.snapshot()
        desktop_request = {'Coins': {'framePx': 92, 'iconPct': 125, 'frameEnabled': False},
                           'QuestToggle': {'framePx': 0, 'iconPct': 0}}
        expected = {'Coins': desktop_request['Coins']}
        status, saved = self.save('desktop', desktop_request)
        self.assertEqual(status, 200)
        self.assertEqual(saved['hudControls'], {'desktop': expected})
        self.assertEqual(self.get_settings(), saved)
        self.assertEqual({k:v for k,v in self.store.snapshot().items() if k != 'hudControls'}, options_before)
        manifest = self.store.registry_path.read_text(encoding='utf-8')
        for fragment in ('hudControls = table.freeze', 'desktop = table.freeze', 'Coins = table.freeze',
                         'framePx = 92', 'iconPct = 125', 'frameEnabled = false'):
            self.assertIn(fragment, manifest)
        self.assertNotIn('QuestToggle =', manifest)
        self.assertEqual(self.save('desktop', {}, expected)[0], 200)
        self.assertEqual(self.get_settings()['hudControls'], {})
        self.assertNotIn('hudControls', self.store.snapshot())
        self.assertNotIn('hudControls', self.store.registry_path.read_text(encoding='utf-8'))

    def test_reject_invalid_values_without_writes(self):
        files = self.store.manifest_path, self.store.registry_path
        before = tuple(file.read_bytes() for file in files)
        bad = [
            ('wrong', {}), ('desktop', []), ('desktop', {'Attack': {'framePx': 32}}),
            ('mobile', {'Aim': {'framePx': 89}}), ('mobile', {'Attack': {'framePx': 145}}),
            ('mobile', {'InventoryToggle': {'framePx': 85}}), ('mobile', {'QuestToggle': {'framePx': 65}}),
            ('desktop', {'InventoryToggle': {'framePx': 101}}), ('mobile', {'Attack': {'frameEnabled': False}}),
            ('mobile', {'Settings': {'robloxStyle': 'false'}}), ('desktop', {'Settings': {'robloxStyle': 0}}),
            ('desktop', {'Coins': {'robloxStyle': True}}),
            ('mobile', {'Jump': {'unrecognized': 1}}), ('desktop', {'Coins': {'framePx': 15}}),
            ('desktop', {'Coins': {'framePx': True}}), ('desktop', {'Coins': {'framePx': 80.5}}),
            ('desktop', {'Coins': {'iconPct': '90'}}), ('desktop', {'Coins': {'iconPct': 19}}),
            ('desktop', {'Coins': {'iconPct': 151}}), ('desktop', {'Coins': {'frameEnabled': 0}}),
        ]
        for device, settings in bad:
            with self.subTest(device=device, settings=settings):
                self.assertEqual(self.save(device, settings)[0], 400)
                self.assertEqual(tuple(file.read_bytes() for file in files), before)

    def test_enlarged_button_sizes_round_trip_at_supported_limits(self):
        desktop = {'InventoryToggle': {'framePx': 100}, 'QuestToggle': {'framePx': 100},
                   'Settings': {'framePx': 100, 'iconPct': 150}}
        mobile = {'InventoryToggle': {'framePx': 84}, 'Settings': {'framePx': 84},
                  'QuestToggle': {'framePx': 64}, 'Aim': {'framePx': 88},
                  'Jump': {'framePx': 88}, 'Attack': {'framePx': 144}}
        self.assertEqual(self.save('desktop', desktop)[0], 200)
        self.assertEqual(self.save('mobile', mobile)[0], 200)
        self.assertEqual(self.get_settings()['hudControls'], {'desktop': desktop, 'mobile': mobile})
        self.assertEqual(self.store.snapshot()['hudControls'], {'desktop': desktop, 'mobile': mobile})
        projection = self.store.registry_path.read_text(encoding='utf-8')
        for value in (64, 84, 88, 100, 144):
            self.assertIn(f'framePx = {value},', projection)
        self.assertIn('iconPct = 150,', projection)

    def test_settings_background_default_preserves_explicit_saved_choices(self):
        for device, enabled in (('desktop', False), ('mobile', True)):
            explicit = {'Settings': {'iconPct': 125, 'frameEnabled': enabled}}
            self.assertEqual(self.save(device, explicit)[0], 200)
            self.assertEqual(self.get_settings()['hudControls'][device], explicit)
        payload = self.store.snapshot()
        restarted = OptionsStore(self.store.root).snapshot()
        self.assertEqual(restarted, payload)
        self.assertEqual(restarted['hudControls']['desktop']['Settings'], {'iconPct': 125, 'frameEnabled': False})
        self.assertEqual(restarted['hudControls']['mobile']['Settings'], {'iconPct': 125, 'frameEnabled': True})
        expected = restarted['hudControls']['mobile']
        classic = {'Settings': {'iconPct': 125, 'frameEnabled': True, 'robloxStyle': False}}
        self.assertEqual(self.save('mobile', classic, expected)[0], 200)
        self.assertEqual(self.store.snapshot()['hudControls']['mobile'], classic)
        projection = self.store.registry_path.read_text(encoding='utf-8')
        self.assertIn('robloxStyle = false,', projection)
        self.assertIn('frameEnabled = true,', projection)
        self.assertIn('iconPct = 125,', projection)

    def test_signed_offsets_and_exclusive_backing_round_trip(self):
        view = self.get_settings()
        self.assertEqual(view['limits']['maxOffsetPx'], 300)
        desktop = {'InventoryToggle': {'offsetXPx': -300, 'offsetYPx': 42, 'framePx': 52,
                                      'iconPct': 80, 'backgroundOnly': True},
                   'Settings': {'offsetXPx': 9, 'robloxStyle': False, 'frameEnabled': False}}
        mobile = {'Attack': {'offsetXPx': 110, 'offsetYPx': -10},
                  'Jump': {'offsetYPx': 300}, 'QuestToggle': {'offsetXPx': 0, 'offsetYPx': 0}}
        self.assertEqual(self.save('desktop', desktop)[0], 200)
        self.assertEqual(self.save('mobile', mobile)[0], 200)
        normalized = {'desktop': desktop, 'mobile': {k: v for k, v in mobile.items() if k != 'QuestToggle'}}
        self.assertEqual(self.get_settings()['hudControls'], normalized)
        self.assertEqual(OptionsStore(self.store.root).snapshot()['hudControls'],normalized)
        projection = self.store.registry_path.read_text(encoding='utf-8')
        for fragment in ('offsetXPx = -300', 'offsetYPx = 42', 'offsetYPx = 300', 'backgroundOnly = true'):
            self.assertIn(fragment, projection)
        self.assertNotIn('QuestToggle =', projection)
        files = self.store.manifest_path, self.store.registry_path
        before = tuple(file.read_bytes() for file in files)
        for settings in ({'Attack': {'offsetXPx': -301}}, {'Jump': {'offsetYPx': 301}},
                         {'Aim': {'offsetYPx': 3.5}}, {'Aim': {'offsetXPx': False}},
                         {'Aim': {'offsetXPx': '-20'}}, {'Jump': {'backgroundOnly': True}},
                         {'Aim': {'backgroundOnly': 1}}, {'Aim': {'frameEnabled': True, 'backgroundOnly': True}}):
            with self.subTest(settings=settings):
                self.assertEqual(self.save('mobile', settings, normalized['mobile'])[0],400)
                self.assertEqual(tuple(file.read_bytes() for file in files),before)
        self.assertEqual(self.save('mobile', {}, normalized['mobile'])[0], 200)
        self.assertEqual(self.get_settings()['hudControls'], {'desktop': desktop})

    def test_classified_controls_and_gated_frame_roundtrip(self):
        controls = {'SkillsToggle': {'framePx': 70, 'offsetYPx': -9},
                    'EmotesToggle': {'backgroundOnly': True},
                    'HotbarPage': {'framePx': 36, 'offsetXPx': 21}}
        self.assertEqual(self.save('desktop', controls)[0], 200)
        self.assertEqual(self.save('desktop', {'ActionShortcuts': {'framePx': 30}}, controls)[0], 400)
        self.assertEqual(self.save('mobile', {'Attack': {'backgroundOnly': True}})[0], 400)
        self.assertEqual(self.get_settings()['hudControls']['desktop'], controls)
        self.store._atlases = object()
        available = {'Attack', 'Jump'}
        with patch('services.gameplay_icon_runtime.standalone_controls',
                   side_effect=lambda registry: frozenset(available), create=True):
            metadata = {row['id']: row for row in self.get_settings()['devices']['mobile']}
            self.assertIs(metadata['Attack']['frameDefault'], False)
            stored = {'Attack': {'frameEnabled': True}, 'Jump': {'backgroundOnly': True}}
            self.assertEqual(self.save('mobile', stored)[0], 200)
            projection = self.store.registry_path.read_text(encoding='utf-8')
            self.assertIn('frameEnabled = true',projection)
            self.assertIn('backgroundOnly = true',projection)
            available.clear()
            metadata = {row['id']: row for row in self.get_settings()['devices']['mobile']}
            self.assertIsNone(metadata['Attack']['frameDefault'])
            edited = {**stored, 'HotbarPage': {'offsetXPx': 17}}
            self.assertEqual(self.save('mobile', edited, stored)[0], 200)
            self.assertEqual(self.save('mobile', {**edited, 'Attack': {'frameEnabled': False}}, edited)[0], 400)
            self.assertEqual(self.get_settings()['hudControls']['mobile'], edited)

    def test_world_and_slot_groups_keep_only_supported_fields(self):
        view=self.get_settings()
        for device in ('desktop','mobile'):
            rows={row['id']:row for row in view['devices'][device]}
            self.assertEqual(set(rows['QuickbarSlots']['fields']), {'framePx','offsetXPx','offsetYPx'})
            for key in ('NpcTalk','WorldDoors','WorldLocks','WorldInteractions'):
                self.assertEqual(set(rows[key]['fields']), {'framePx','iconPct','frameEnabled','backgroundOnly'})
            self.assertTrue(rows['QuestTracking']['keepIconPct'])
        settings={'NpcTalk':{'framePx':65,'iconPct':65},'WorldDoors':{'framePx':46,'frameEnabled':True},
                  'WorldLocks':{'framePx':36,'backgroundOnly':True},'QuickbarSlots':{'framePx':37,'offsetYPx':-7},
                  'ActionShortcuts':{'framePx':34,'offsetXPx':-11},'SkillsToggle':{'framePx':24,'iconPct':70},
                  'EmotesToggle':{'framePx':22},'QuestTracking':{'framePx':50,'offsetXPx':-3}}
        self.assertEqual(self.save('mobile',settings)[0],200)
        self.assertEqual(self.get_settings()['hudControls']['mobile'],settings)
        for key, row in (('WorldLocks',{'offsetYPx':12}),('NpcTalk',{'offsetXPx':-11}),
                         ('ActionShortcuts',{'frameEnabled':True}),('QuickbarSlots',{'iconPct':90})):
            self.assertEqual(self.save('mobile',{**settings,key:row},settings)[0],400)
        self.assertEqual(self.get_settings()['hudControls']['mobile'],settings)

    def test_world_group_offsets_in_sandbox(self):
        desktop = {'WorldButtonGroup':{'offsetXPx':-37,'offsetYPx':24},
                   'WorldDoors':{'framePx':52,'frameEnabled':True}}
        mobile = {'WorldButtonGroup':{'offsetXPx':-300,'offsetYPx':-115},
                  'WorldLocks':{'iconPct':75,'backgroundOnly':True},
                  'WorldInteractions':{'framePx':56}}
        self.assertEqual(self.save('desktop',desktop)[0],200)
        self.assertEqual(self.save('mobile',mobile)[0],200)
        self.assertEqual(OptionsStore(self.store.root).hud_controls_snapshot()['hudControls'],
                         {'desktop':desktop,'mobile':mobile})
        files = self.store.manifest_path, self.store.registry_path
        before = tuple(file.read_bytes() for file in files)
        projection = before[1].decode('utf-8')
        for fragment in ('WorldButtonGroup = table.freeze', 'offsetXPx = -37',
                         'offsetYPx = 24','offsetXPx = -300','offsetYPx = -115'):
            self.assertIn(fragment, projection)
        for settings in ({'framePx':40}, {'iconPct':100}, {'offsetXPx':-301}, {'offsetYPx':301},
                         {'offsetXPx':1.5}, {'offsetYPx':True}, {'offsetYPx':'-15'}, {'frameEnabled':False}):
            with self.subTest(settings=settings):
                self.assertEqual(self.save('mobile',{**mobile,'WorldButtonGroup':settings},mobile)[0],400)
                self.assertEqual(tuple(file.read_bytes() for file in files),before)
        self.assertEqual(self.save('mobile',mobile,{**mobile,'WorldButtonGroup':{}})[0],409)
        self.assertEqual(tuple(file.read_bytes() for file in files),before)
        off = {**mobile,'WorldButtonGroup':{'offsetXPx':0,'offsetYPx':0}}
        self.assertEqual(self.save('mobile',off,mobile)[0],200)
        off.pop('WorldButtonGroup')
        self.assertEqual(self.get_settings()['hudControls'],{'desktop':desktop,'mobile':off})
        self.assertEqual(self.store.registry_path.read_text(encoding='utf-8').count('WorldButtonGroup ='),1)

    def test_world_group_projection_consumed_by_actual_luau_controls(self):
        node=shutil.which('node')
        if not node or not (ROOT/'node_modules/luau-web').is_dir():
            self.skipTest('Node with luau-web unavailable')
        self.assertEqual(self.save('mobile',{'WorldButtonGroup':{'offsetXPx':-48,'offsetYPx':32}})[0],200)
        script = """
import {readFileSync as file} from 'node:fs';
import {LuauState} from 'luau-web';
const sourceParts = [
  'local registry = (function()',
  file(process.argv[1], 'utf8'),
  'end)()',
  'local function child(_, name) return name end',
  'local script = {Parent={WaitForChild=child}}',
  'local GameOptions = (function() local function require(_) return registry end',
  file('src/shared/GameOptions.luau', 'utf8'),
  'end)()',
  'local game = {GetService=function() return {WaitForChild=function() return {WaitForChild=child} end} end}',
  'local function require(name) if name=="GameOptions" then return GameOptions end return {} end',
  'local UDim2 = {new=function(xs,x,ys,y) return {X={Scale=xs,Offset=x},Y={Scale=ys,Offset=y}} end}',
  'local controls = (function()',
  file('src/client/HudControlView.luau', 'utf8'),
  'end)()',
  'local base=UDim2.new(0.25,100,0.5,50)',
  'local p=controls.Position("WorldButtonGroup",base,true)',
  'assert(p.X.Offset==52 and p.Y.Offset==82 and p.X.Scale==0.25 and p.Y.Scale==0.5)',
  'assert(controls.Position("WorldButtonGroup",base,false)==base)',
  'assert(controls.Position("WorldInteractions",base,true)==base)',
];
const vm = await LuauState.createAsync();
try { await vm.loadstring(sourceParts.join(String.fromCharCode(10)), 'HudGroupOptions', true)(); }
finally { vm.destroy(); }
"""
        subprocess.run([node,'--input-type=module','-e',script,str(self.store.registry_path)],
                       check=True,cwd=ROOT,timeout=20)

    def test_device_updates_and_unrelated_options_do_not_race(self):
        desktop = {'InventoryToggle': {'framePx': 38, 'iconPct': 75}}
        mobile = {'Attack': {'framePx': 110}}
        with ThreadPoolExecutor(max_workers=3) as pool:
            outcomes = [pool.submit(self.save, 'desktop', desktop),
                        pool.submit(self.save, 'mobile', mobile),
                        pool.submit(self.store.update, {'combat': {'stateDurationSeconds': 12}})]
            self.assertEqual([operation.result()[0] for operation in outcomes[:2]], [200, 200])
            outcomes[2].result()
        self.assertEqual(self.get_settings()['hudControls'], {'desktop': desktop, 'mobile': mobile})
        self.assertEqual(json.loads(self.store.manifest_path.read_text(encoding='utf-8'))['combat']['stateDurationSeconds'], 12)
        stale, error = self.save('desktop', {})
        self.assertEqual(stale, 409)
        self.assertIn('profile changed', error['error'])
        self.assertEqual(self.get_settings()['hudControls']['desktop'], desktop)
        self.assertEqual(self.save('desktop', {}, desktop)[0], 200)
        self.assertEqual(self.get_settings()['hudControls'], {'mobile': mobile})
