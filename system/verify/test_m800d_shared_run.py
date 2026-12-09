"""M800d: one authoring timeline and one runtime row per verified human Run."""
import json
from pathlib import Path
import unittest
import shutil
import test_m798_actor_sound as actors
from services import sound_run_bindings
from api.write_dispatch import _refresh_sound_bindings


ROOT = Path(__file__).resolve().parents[2]


def add_runs(p, root, *, extra=False):
    p.bow = actors.clip('bow_run', 311, 'run', weapon_set='bow')
    p.hands = actors.clip('hands_run', 312, 'run', weapon_set='hands')
    p.run['weapon_set'] = '1hs'
    p.run['scope'] = 'weapon'
    snapshot = p.snapshot
    def runs(ident):
        row = snapshot(ident)
        row['items'] += [p.bow, p.hands]
        if extra: row['items'].append(actors.clip('unverified_run', 313, 'run', weapon_set='2hs'))
        return row
    p.snapshot = runs
    path = root / 'src/shared/animation/NativePlayerLowerRegistry.luau'
    path.parent.mkdir(parents=True, exist_ok=True)
    payload = {'layers': {identity+'|run': {'assetId':str(399+i), 'sourceAssetId':'301', 'duration':1.666,
                'consumers': {'bow': {'baseAssetId':'311'}, 'hands':{'baseAssetId':'312'}}}
                for i,identity in enumerate(('human_male','human_female'))}, 'curves':{}}
    path.write_text('return table.freeze(HttpService:JSONDecode([=['+json.dumps(payload)+']=]))\n')
    return path


class SharedRunTest(unittest.TestCase):
    def setUp(self):
        self.f = actors.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.p, self.n = actors.add_subjects(self.f)
        self.f.register()
        self.canon='character__human_male|human_common__run'
        self.bow='character__human_male|bow_run'
        self.hands='character__human_male|hands_run'
        self.female='character__human_female|human_common__run'
    def save(self,key,phase=.2,**kwargs):
        return self.f.timeline.save_clip(dict(key=key,duration=1,markers=[self.f.marker(time=phase)],**kwargs))
    def test_one_row_per_sex_preserve_npc_and_unverified(self):
        add_runs(self.p,self.f.root,extra=True)
        snap=self.f.timeline.snapshot()
        self.assertEqual({r['key'] for r in snap['clips'] if r.get('sharedRun')},{self.canon,self.female})
        self.assertFalse(any(r['key'] in (self.bow,self.hands) for r in snap['clips']))
        self.assertTrue(any(r['clipId']=='unverified_run' for r in snap['clips']))
        self.assertTrue(any(r['subjectType']=='npcs' and r['slot']=='run' for r in snap['clips']))
        self.assertEqual(next(r for r in snap['clips'] if r['key']==self.canon)['duration'],1.666)
        self.save(self.canon,.2);self.save(self.female,.6)
        data=self.f.runtime()
        for owner,phase,lower in [('character__human_male',.2,'399'),('character__human_female',.6,'400')]:
            actor=data[owner];self.assertEqual(list(actor['clips']),['301'])
            self.assertEqual(actor['runAliases'],{'311':'301','312':'301',lower:'301'})
            self.assertEqual(actor['clips']['301']['markers'][0]['time'],phase)
        with self.assertRaisesRegex(ValueError,'shared Run'): self.save(self.bow)
        self.save('character__human_male|unverified_run',.4)
        self.assertIn('313',self.f.runtime()['character__human_male']['clips'])
    def test_migration_without_losing_source_bindings(self):
        path=add_runs(self.p,self.f.root)
        verified=path.read_bytes();path.unlink()
        self.save(self.bow,.7)
        before=self.f.timeline.path.read_bytes()
        path.write_bytes(verified)
        self.f.timeline.export()
        snap=self.f.timeline.snapshot();self.assertEqual(snap['bindings'][self.canon]['markers'][0]['normalizedTime'],.7)
        self.assertEqual(snap['bindings'][self.canon]['animationAssetId'],'301')
        self.assertEqual(self.f.timeline.path.read_bytes(),before)
        self.assertEqual(self.f.runtime()['character__human_male']['clips']['301']['markers'][0]['time'],.7)
        self.save(self.canon,.7)
        self.assertEqual(list(self.f.timeline.load()['clips']),[self.canon])
    def test_conflicts_and_stale_identity_require_confirmation(self):
        path=add_runs(self.p,self.f.root);verified=path.read_bytes();path.unlink()
        self.save(self.bow,.8);self.save(self.canon,.2)
        path.write_bytes(verified)
        snap=self.f.timeline.snapshot();self.assertTrue(next(r for r in snap['clips'] if r['key']==self.canon)['runMergeReview'])
        self.f.timeline.export()
        original=self.f.runtime()['character__human_male']
        self.assertNotIn('runAliases',original)
        self.assertEqual(original['clips']['311']['markers'][0]['time'],.8)
        self.assertEqual(original['clips']['301']['markers'][0]['time'],.2)
        before=self.f.timeline.path.read_bytes()
        with self.assertRaisesRegex(ValueError,'Confirm'):self.save(self.canon,.4)
        self.assertEqual(self.f.timeline.path.read_bytes(),before)
        self.save(self.canon,.4,confirmRunMerge=True)
        self.assertNotIn(self.bow,self.f.timeline.load()['clips'])
        self.p.run.update(revision=2)
        self.f.timeline.export();self.assertEqual(self.f.runtime(),{})
    def test_verification_refresh_and_invalidated_layer(self):
        path=add_runs(self.p,self.f.root);self.save(self.canon)
        path.unlink()
        self.f.timeline.export()
        self.assertNotIn('runAliases',self.f.runtime()['character__human_male'])
        self.assertTrue(any(r['key']==self.bow for r in self.f.timeline.snapshot()['clips']))
        add_runs_dummy=type('Native',(),{'export_runtime':lambda self,config:None})()
        self.f.timeline.native_layers=add_runs_dummy
        self.assertEqual(_refresh_sound_bindings('/api/animations/native-layers/verify',(200,{}),dict(sound_timelines=self.f.timeline))[0],200)
    def test_unavailable_native_does_not_disable_other_sounds(self):
        add_runs(self.p,self.f.root)
        self.save(self.canon)
        self.f.save(self.f.marker())
        class Unavailable:
            def export_runtime(self,config): raise ValueError('proof unavailable')
        self.f.timeline.native_layers=Unavailable()
        warnings=self.f.timeline.export()
        self.assertIn('proof unavailable',warnings[-1])
        self.assertIn('guardian_01',self.f.runtime())
        self.assertNotIn('runAliases',self.f.runtime()['character__human_male'])


@unittest.skipUnless(actors.browser.sync_playwright and shutil.which('chromium'),'Requires Playwright and Chromium')
class SharedRunBrowser(unittest.TestCase):
    def setUp(self):
        self.b=actors.browser.SoundSectionsBrowser('test_library_all_owners_and_registration');self.b.setUp();self.addCleanup(self.b.doCleanups)
        p,_=actors.add_subjects(self.b.f);add_runs(p,self.b.f.root)
        self.p=self.b.page
        self.p.evaluate('game1SoundsLoad()');self.p.wait_for_function("document.querySelector('#sounds-owner option[value=character__human_male]')")
    def tearDown(self): self.assertEqual(self.b.errors,[])
    def test_shared_run_label_and_independent_male_female(self):
        p=self.p;self.b.go('animations-characters')
        for ident,phase in [('human_male',25),('human_female',65)]:
            p.locator('#sounds-binding-owner').select_option('character__'+ident)
            key='character__'+ident+'|human_common__run'
            p.locator('#sound-timeline-clip option[value="'+key+'"]').wait_for(state='attached')
            options=p.locator('#sound-timeline-clip option').all_text_contents()
            self.assertEqual([x for x in options if 'Run · shared lower' in x],['Run · shared lower (1hs / bow / hands)'])
            self.assertFalse(any('bow_run' in x or 'hands_run' in x for x in options))
            p.locator('#sound-timeline-clip').select_option(key)
            p.locator('#sound-timeline-add').click()
            p.locator('[data-marker] [data-time]').fill(str(phase));p.locator('[data-marker] [data-time]').press('Tab')
            p.locator('#sound-timeline-save').click();p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved')")
            self.assertEqual(self.b.f.timeline.load()['clips'][key]['markers'][0]['normalizedTime'],phase/100)
        self.b.go('animations-npcs')
        p.locator('#sound-timeline-clip option[value="npc__guard_01|npc__guard_01__run"]').wait_for(state='attached')
