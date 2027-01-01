"""World interaction authoring uses real catalog, API, preview and runtime export."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import mimetypes
import os
from pathlib import Path
import re
import shutil
import subprocess
import threading
import unittest
from urllib.parse import urlparse

import test_m748_sound_timelines as fixture
from api import sounds
from services.sound_environment import SoundEnvironment, EVENTS, MANIFEST, RUNTIME

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'
PATH = '/api/sounds/environment'
COMMON = ':oak:hit'
UNIQUE = 'guardian_01:breath:idle'
WATER = ':ripple:waterenter'


class WorldInteractions(unittest.TestCase):
    def setUp(self):
        self.f = fixture.SoundTimelineTest()
        self.f.setUp()
        self.addCleanup(self.f.doCleanups)
        self.f.config['configured'] = False  # no Open Cloud calls
        self.one = self.f.register(name='oak', event='hit', value=1)
        self.two = self.f.register(name='oak', event='hit', value=2)
        self.draft = self.f.register(name='unpublished', event='step', value=3, approve=False)
        self.unique = self.f.register(owner='guardian_01', name='breath', event='idle', value=4)
        self.deps = dict(sounds=self.f.catalog, sound_timelines=self.f.timeline,
                         publication_config=lambda: self.f.config)
        self.env = SoundEnvironment(self.f.root, self.f.catalog, lambda: self.f.config)

    def get(self):
        code, result = sounds.read(urlparse(PATH), self.deps)
        self.assertEqual(code, 200, result)
        return result

    def save(self, profile, revision=None, mode='interactions'):
        payload = {'mode': mode, 'revision': revision or self.get()['revision'], 'profile': profile}
        return sounds.write(PATH, lambda: payload, self.deps)

    def runtime(self):
        source = (self.f.root / RUNTIME).read_text(encoding='utf-8')
        return json.loads(source.split('[=[', 1)[1].split(']=]', 1)[0])

    def test_sparse_profile_and_existing_registered_variants(self):
        meta = self.get()
        self.assertEqual(meta['interactions'], {})
        self.assertFalse((self.f.root / MANIFEST).exists())
        self.env.export()
        self.assertNotIn('interactions', self.runtime())
        ids = [row['id'] for section in meta['interactionSections'] for row in section['actions']]
        self.assertEqual(len(set(ids)), 17)
        self.assertNotIn(UNIQUE, {group['id'] for group in meta['groups']})
        profile = {'door_open': {'group': COMMON}, 'lock': {'group': COMMON, 'variant': self.two['id'], 'volume': .4},
                   'fire_crackle_loop': {'group': UNIQUE, 'volume': 1},
                   'meal_collect': {'group': UNIQUE, 'volume': 0}}
        code, saved = self.save(profile, meta['revision'])
        self.assertEqual(code, 200, saved)
        self.assertEqual(self.get(), saved)
        self.assertEqual(saved['interactions']['fire_crackle_loop'], {'group': UNIQUE})
        runtime = self.runtime()
        self.assertEqual(set(runtime['interactions']), {'door_open','lock','fire_crackle_loop'})
        clips = {event: runtime['cues'][key] for event, key in runtime['interactions'].items()}
        self.assertEqual([x['assetId'] for x in clips['door_open']['variants']], ['901','902'])
        self.assertEqual([x['assetId'] for x in clips['lock']['variants']], ['902'])
        self.assertEqual(clips['lock']['variants'][0]['volume'], .4)
        self.assertEqual(clips['fire_crackle_loop']['variants'][0]['pitch'], 0)
        self.assertEqual(clips['fire_crackle_loop']['event'], 'fire_crackle_loop')
        audio_ids = set()
        self.env.export(audio_ids=audio_ids)
        self.assertEqual(audio_ids, {'901','902','904'})
        code, wav = sounds.read(urlparse('/api/sounds/preview?id='+str(self.two['id'])), self.deps)
        self.assertEqual(code, 200)
        self.assertTrue(wav['wav'])
        self.assertEqual(wav['filename'], self.f.catalog.row(self.two['id'])['filename'])
        self.assertEqual(self.save({})[0], 200)
        self.assertNotIn('interactions', json.loads((self.f.root / MANIFEST).read_text()))
        self.assertNotIn('interactions', self.runtime())

    def test_pending_revoke_and_publication_recovery(self):
        profile = {'fire_ignite': {'group': ':unpublished:step'}}
        code, saved = self.save(profile)
        self.assertEqual(code, 200, saved)
        self.assertEqual(saved['interactions'], profile)
        self.assertIn('fire_ignite: no approved sound', saved['warnings'])
        self.assertNotIn('interactions', self.runtime())
        sha = self.f.catalog.row(self.draft['id'])['sha']
        for state, is_playable in [('Approved', True), ('Rejected', False), ('Approved', True)]:
            self.f.catalog._set(sha,'user:10',state='published',asset_id='930',moderation=state)
            self.env.export()
            self.assertEqual('fire_ignite' in self.runtime().get('interactions', {}), is_playable)
            self.assertEqual(self.get()['interactions'],profile)

    def test_invalid_stale_and_reassign_keep_files_unchanged(self):
        first = self.get()['revision']
        selected={'door_open': {'group': COMMON, 'variant': self.one['id']}}
        self.assertEqual(self.save(selected, first)[0], 200)
        files = [self.f.root / MANIFEST, self.f.root / RUNTIME]
        before = tuple(file.read_bytes() for file in files)
        self.assertEqual(self.save({}, first)[0], 400)
        for key, row in (('player_talk', {'group': COMMON}), ('door_open', {'group':'nonexistent'}),
                         ('lock', {'group': COMMON, 'variant':self.unique['id']}),
                         ('fire_ignite', {'group': COMMON, 'variant': True}),
                         ('chest_open', {'group': COMMON, 'volume': True}),
                         ('chest_open', {'group': COMMON, 'volume': 1.1}),
                         ('chest_open', {'group': COMMON, 'volume': float('nan')}),
                         ('chest_open', {'group': COMMON, 'assetId':'901'})):
            with self.subTest(key=key,row=row):
                self.assertEqual(self.save({key:row})[0], 400)
                self.assertEqual(tuple(file.read_bytes() for file in files), before)
        code, error = sounds.write('/api/sounds/reassign',
                                   lambda: {'id':self.one['id'],'owner':'','name':'other'}, self.deps)
        self.assertEqual(code,400)
        self.assertIn('Interactions',error['error'])
        self.assertEqual(tuple(file.read_bytes() for file in files), before)

    def test_level_up_is_sparse_and_independent_from_old_event_saves(self):
        self.assertEqual(self.get()['progression'], {})
        self.env.export()
        self.assertNotIn('progression', self.runtime())
        profile = dict.fromkeys(EVENTS, '')
        def save_level(level):
            payload = dict(mode='events', profile=profile, revision=self.get()['revision'],
                           progression={'level_up':level})
            return sounds.write(PATH,lambda:payload,self.deps)
        binding={'group': ':unpublished:step'}
        code, result=save_level(binding)
        self.assertEqual(code,200,result)
        self.assertIn('level_up: no approved sound',result['warnings'])
        self.assertNotIn('progression',self.runtime())
        self.assertEqual(self.save(profile,mode='events')[0],200)
        self.assertEqual(self.get()['progression'],{'level_up':binding})
        self.assertEqual(save_level({'group':COMMON,'variant':self.unique['id']})[0],400)
        self.assertEqual(save_level({'group':COMMON,'assetId':'901'})[0],400)
        self.assertEqual(save_level({'group':COMMON,'variant':True})[0],400)
        self.assertEqual(self.get()['progression'],{'level_up':binding})
        sha=self.f.catalog.row(self.draft['id'])['sha']
        self.f.catalog._set(sha,'user:10',state='published',asset_id='930',moderation='Approved')
        ids=set();self.env.export(audio_ids=ids)
        self.assertEqual(ids,{'930'})
        self.assertEqual(self.runtime()['cues']['progression|level_up']['variants'][0]['assetId'],'930')
        code,result=sounds.write('/api/sounds/reassign',
            lambda:{'id':self.draft['id'],'owner':'','name':'other'},self.deps)
        self.assertEqual(code,400)
        self.assertIn('Progression',result['error'])

    def test_upgrade_results_use_independent_approved_progression_cues(self):
        meta = self.get()
        self.assertEqual(meta['progression'], {})
        self.assertEqual([row['id'] for section in meta['progressionSections']
                          for row in section['actions']], ['level_up', 'upgrade_success', 'upgrade_fail', 'portal'])
        profile = dict.fromkeys(EVENTS, '')
        def save_progression(progression):
            payload = dict(mode='events', profile=profile, revision=self.get()['revision'],
                           progression=progression)
            return sounds.write(PATH,lambda:payload,self.deps)
        selected = {'level_up':{'group':COMMON},
                    'upgrade_success':{'group':COMMON,'variant':self.one['id'],'volume':.25},
                    'upgrade_fail':{'group':COMMON,'variant':self.two['id'],'volume':.75}}
        code, result = save_progression(selected)
        self.assertEqual(code,200,result)
        self.assertEqual(result['progression'],selected)
        runtime=self.runtime()
        self.assertEqual(set(runtime['progression']),set(selected))
        for event, asset, volume in (('upgrade_success','901',.25),('upgrade_fail','902',.75)):
            cue=runtime['cues'][runtime['progression'][event]]
            self.assertEqual(cue['event'],event)
            self.assertEqual([(v['assetId'],v['volume']) for v in cue['variants']],[(asset,volume)])
        self.assertEqual(self.save(profile,mode='events')[0],200)
        self.assertEqual(self.get()['progression'],selected)
        self.assertEqual(save_progression({'upgrade_canceled':{'group':COMMON}})[0],400)
        self.assertEqual(save_progression({'upgrade_fail':{'group':COMMON,'variant':self.unique['id']}})[0],400)
        self.assertEqual(self.get()['progression'],selected)
        silent = dict(selected, upgrade_success={'group':':unpublished:step'},
                      upgrade_fail={'group':COMMON,'volume':0})
        code, result = save_progression(silent)
        self.assertEqual(code,200,result)
        self.assertEqual(self.runtime()['progression'],{'level_up':'progression|level_up'})
        self.assertIn('upgrade_success: no approved sound', result['warnings'])
        self.assertEqual(save_progression({'upgrade_fail':selected['upgrade_fail']})[0],200)
        self.assertEqual(self.runtime()['progression'],{'upgrade_fail':'progression|upgrade_fail'})
        ids=set();self.env.export(audio_ids=ids)
        self.assertEqual(ids,{'902'})
        self.assertEqual(save_progression({})[0],200)
        self.assertNotIn('progression',self.runtime())

    def test_fishing_bindings_remain_independent_and_silent_until_approved(self):
        before = self.get()
        self.assertEqual(before['fishing'], {})
        ids = [row['id'] for section in before['fishingSections'] for row in section['actions']]
        self.assertEqual(len(set(ids)), 9)
        self.assertEqual(self.save({'door_open': {'group': COMMON}})[0], 200)
        fishing = {'fishing_cast': {'group': COMMON, 'variant': self.two['id'], 'volume': .5},
                   'fishing_wait': {'group': COMMON, 'volume': 0},
                   'fishing_miss': {'group': ':unpublished:step'}}
        code, result = self.save(fishing, mode='fishing')
        self.assertEqual(code, 200, result)
        self.assertEqual(result['fishing'], fishing)
        self.assertEqual(result['interactions'], {'door_open': {'group': COMMON}})
        self.assertEqual(self.runtime()['fishing'], {'fishing_cast': 'fishing|fishing_cast'})
        cue = self.runtime()['cues']['fishing|fishing_cast']
        self.assertEqual([(v['assetId'], v['volume']) for v in cue['variants']], [('902', .5)])
        self.assertIn('fishing_miss: no approved sound', result['warnings'])
        self.assertEqual(self.save({'door_open': {'group':COMMON}}, mode='fishing')[0],400)
        self.assertEqual(self.save({'fishing_miss':{'group':COMMON,'variant':self.unique['id']}},mode='fishing')[0],400)
        self.assertEqual(self.get()['fishing'],fishing)
        sha=self.f.catalog.row(self.draft['id'])['sha']
        self.f.catalog._set(sha,'user:10',state='published',asset_id='930',moderation='Approved')
        ids=set();self.env.export(audio_ids=ids)
        self.assertEqual(ids,{'901','902','930'})
        self.assertIn('fishing_miss',self.runtime()['fishing'])
        self.assertEqual(self.save({},mode='fishing')[0],200)
        self.assertNotIn('fishing',self.runtime())
        self.assertEqual(self.get()['interactions'],{'door_open':{'group':COMMON}})

    def test_environment_asset_torch_loop_is_independent(self):
        meta = self.get()
        self.assertEqual(meta['assetLoops'], {})
        self.assertIn('ground_torch_XX / wall_torch_XX only', meta['assetLoopSections'][0]['label'])
        self.assertEqual(self.save({'door_open': {'group': COMMON}})[0], 200)
        profile = {'torch_burn_loop': {'group': COMMON, 'variant': self.two['id'], 'volume': .4, 'distance': 18}}
        code, result = self.save(profile, mode='asset-loops')
        self.assertEqual(code, 200, result)
        self.assertEqual(result['assetLoops'], profile)
        self.assertEqual(result['interactions'], {'door_open': {'group': COMMON}})
        runtime = self.runtime()
        cue = runtime['cues'][runtime['assetLoops']['torch_burn_loop']]
        self.assertEqual([(v['assetId'], v['volume'], v['distance'], v['pitch']) for v in cue['variants']], [('902', .4, 18, 0)])
        for bad in (0, 301, True, float('nan')):
            self.assertEqual(self.save({'torch_burn_loop': {'group': COMMON, 'distance':bad}}, mode='asset-loops')[0],400)
        self.assertEqual(self.save({'fire_crackle_loop': {'group': COMMON}}, mode='asset-loops')[0],400)
        self.assertEqual(self.get()['assetLoops'], profile)
        self.assertEqual(self.save({}, mode='asset-loops')[0],200)
        self.assertNotIn('assetLoops',self.runtime())
        self.assertEqual(self.get()['interactions'], {'door_open': {'group': COMMON}})

    def test_chromium_actual_sounds_entry(self):
        chrome = os.environ.get('CHROMIUM') or shutil.which('chromium') or next(
            (str(p) for p in (Path('C:/Program Files/Google/Chrome/Application/chrome.exe'),) if p.is_file()), None)
        node = shutil.which('node')
        if not (chrome and node):
            self.skipTest('Chromium and Node are needed')
        self.f.register(name='ripple', event='waterenter', value=5)
        self.f.register(name='ripple', event='waterenter', value=6)
        profile = dict.fromkeys(EVENTS, '')
        profile['waterenter'] = WATER
        self.assertEqual(self.save(profile, mode='events')[0],200)
        original = self.runtime()
        original_water = original['cues'][original['events']['waterenter']]
        before_catalog = self.f.catalog.snapshot(self.f.config)['items']
        calls=[]; projections=[]; deps=self.deps; read_runtime=self.runtime
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_): pass
            def output(self, code, body, encoding='application/json'):
                data=body if isinstance(body,bytes) else json.dumps(body).encode()
                self.send_response(code)
                self.send_header('content-type', encoding)
                self.send_header('content-length', str(len(data)))
                self.end_headers();self.wfile.write(data)
            def do_GET(self):
                parsed=urlparse(self.path)
                if parsed.path.startswith('/api/'):
                    if parsed.path.startswith('/api/sounds'): calls.append(('GET',parsed.path))
                    result=sounds.read(parsed,deps) if parsed.path.startswith('/api/sounds') else None
                    self.output(*(result or (200, {'items':[], 'options':{}, 'locations':[]})))
                    return
                name=parsed.path.strip('/') or 'index.html'
                path=STATIC / name
                if not re.fullmatch(r'[a-zA-Z0-9._-]+', name) or not path.is_file():
                    self.output(404,b'');return
                kind=mimetypes.guess_type(name)[0] or 'application/octet-stream'
                self.output(200,path.read_bytes(),kind+'; charset=utf-8')
            def do_POST(self):
                parsed=urlparse(self.path)
                data=json.loads(self.rfile.read(int(self.headers['content-length'])))
                calls.append(('POST',parsed.path))
                if parsed.path != PATH:
                    self.output(405,{'error':'Only fixture binding saves allowed'})
                    return
                status, result = sounds.write(parsed.path,lambda:data,deps)
                if status == 200: projections.append(read_runtime())
                self.output(status, result)
        with ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
            worker=threading.Thread(target=server.serve_forever,daemon=True);worker.start()
            try:
                subprocess.run([node,'system/verify/sound_interactions_browser.mjs',
                                str(server.server_port),chrome],cwd=ROOT,check=True,timeout=44)
            finally: server.shutdown();worker.join(timeout=3)
        self.assertEqual(calls.count(('POST', PATH)),8)
        self.assertEqual(calls.count(('GET','/api/sounds/preview')),1)
        self.assertEqual({path for method,path in calls if method=='POST'}, {PATH})
        active, cleared, progressed, silent, fished, reset, torched, empty = projections
        self.assertEqual(active['cues'][active['events']['waterenter']], original_water)
        door = active['cues'][active['interactions']['door_open']]
        self.assertEqual(door['event'],'door_open')
        self.assertEqual([(v['assetId'],v['volume']) for v in door['variants']],[('906',.4)])
        self.assertNotIn('fire_ignite', active['interactions'])
        self.assertEqual(cleared,original)
        self.assertEqual(progressed['events'], original['events'])
        self.assertEqual(progressed['progression'], {
            'level_up':'progression|level_up',
            'upgrade_success':'progression|upgrade_success',
            'upgrade_fail':'progression|upgrade_fail',
            'portal':'progression|portal'})
        self.assertEqual([(v['assetId'],v['volume']) for v in
                          progressed['cues']['progression|upgrade_success']['variants']], [('901',.5)])
        self.assertEqual([(v['assetId'],v['volume']) for v in
                          progressed['cues']['progression|upgrade_fail']['variants']], [('902',.8)])
        self.assertEqual([(v['assetId'],v['volume']) for v in progressed['cues']['progression|portal']['variants']], [('902',.6)])
        selected = progressed['cues']['progression|level_up']
        self.assertEqual((selected['group'], selected['event']), (COMMON,'level_up'))
        self.assertEqual([(v['assetId'],v['volume']) for v in selected['variants']], [('902',.7)])
        self.assertEqual(silent, original)
        self.assertEqual(fished['fishing'], {'fishing_cast':'fishing|fishing_cast'})
        self.assertEqual([(v['assetId'],v['volume']) for v in fished['cues']['fishing|fishing_cast']['variants']],[('902',.6)])
        self.assertEqual(reset,original)
        ambient = torched['cues'][torched['assetLoops']['torch_burn_loop']]
        self.assertEqual([(v['assetId'],v['volume'],v['distance']) for v in ambient['variants']],[('902',.3,18)])
        self.assertEqual(empty, original)
        self.assertEqual(self.get()['interactions'], {})
        self.assertEqual(self.get()['events'], {'waterenter': WATER})
        self.assertEqual(self.runtime()['cues'][self.runtime()['events']['waterenter']], original_water)
        self.assertEqual(self.f.catalog.snapshot(self.f.config)['items'], before_catalog)
        self.assertEqual(self.runtime(), original)


if __name__ == '__main__':
    unittest.main()
