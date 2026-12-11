import base64
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import urlparse

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.sound_catalog import SoundCatalog
from services.sound_timelines import SoundTimelines
from timeline_store import TimelineStore
from api import sounds
from test_m747_sound_catalog import wav


class Monsters:
    def list(self):
        return [{'slug':'guardian_01','name_en':'Guardian','model_asset_id':'400'},
                {'slug':'guardian_02','name_en':'Guardian 2','model_asset_id':'401'}]


class Animations:
    def __init__(self):
        self.clips={slug:[dict(clip_id=slug+'__run',slot='run',variant=0,asset_id='100',name='Run',revision=1,sha256='abc',looped=True),
                          dict(clip_id=slug+'__attack',slot='attack',variant=1,asset_id='200',name='Attack',revision=1,sha256='abc',looped=False)] for slug in ('guardian_01','guardian_02')}
    def snapshot(self): return {'monsters':Monsters().list()}
    def list_for_monster(self,slug): return self.clips.get(slug,[])
    def list_for_character(self,_): return []


class Characters:
    def list(self): return []


class SoundTimelineTest(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)
        self.anim=Animations(); self.monsters=Monsters()
        self.config=dict(configured=True,creatorType='user',creatorId='10')
        self.catalog=SoundCatalog(self.root,self.anim)
        self.combat=TimelineStore(self.root,Characters(),self.anim,self.monsters,self.anim)
        self.combat.save({'clipId':'guardian_01__attack','duration':1.2,'events':{'Hit':{'normalizedTime':.5}}})
        self.timeline=SoundTimelines(self.root,self.catalog,self.monsters,self.combat,lambda:self.config)
        self.owner='guardian_01';self.key=self.owner+'|'+self.owner+'__run'
    def register(self,event='step',owner='',value=0,approve=True,name='heavy',**kwargs):
        item=self.catalog.register(dict(owner=owner,name=name,event=event,wav=base64.b64encode(wav(value=value)).decode(),**kwargs))
        r=self.catalog.row(item['id'])
        if approve:self.catalog._set(r['sha'],'user:10',state='published',asset_id=str(900+value),moderation='Approved')
        return item
    def marker(self,ident='a',event='step',group=':heavy:step',variant='',time=.2,gain=1):
        return dict(id=ident,event=event,group=group,variant=variant,normalizedTime=time,gain=gain)
    def save(self,*markers,**kwargs):
        return self.timeline.save_clip(dict(key=self.key,duration=1,markers=list(markers),**kwargs))
    def runtime(self):
        text=self.timeline.runtime_path.read_text(encoding="utf-8");return json.loads(text.split('[=[',1)[1].split(']=]',1)[0])
    def test_multiple_markers_specific_variant_and_combat_unchanged(self):
        before=self.combat.manifest_path.read_bytes(); a=self.register();self.register(value=1)
        snap=self.save(self.marker('left',time=.2),self.marker('right',variant=a['filename'],time=.7,gain=.5))
        self.assertEqual(len(snap['bindings'][self.key]['markers']),2)
        row=self.runtime()[self.owner]['clips']['100'];self.assertEqual(row['slot'],'run')
        self.assertEqual([m['time'] for m in row['markers']],[.2,.7]);self.assertEqual(len(row['markers'][0]['variants']),2)
        self.assertEqual(row['markers'][1]['variants'][0]['volume'],.5)
        self.assertEqual(self.combat.manifest_path.read_bytes(),before)
        self.assertEqual(next(c for c in snap['clips'] if c['clipId']=='guardian_01__attack')['combatEvents']['Hit']['normalizedTime'],.5)
    def test_auto_variants_approval_and_creator_scoping(self):
        self.register(approve=False); snap=self.save(self.marker())
        self.assertEqual(self.runtime(),{});self.assertTrue(snap['warnings'])
        a=self.register(value=1);self.timeline.export()
        self.assertEqual(len(self.runtime()[self.owner]['clips']['100']['markers'][0]['variants']),1)
        self.register(value=2);self.timeline.export()
        self.assertEqual(len(self.runtime()[self.owner]['clips']['100']['markers'][0]['variants']),2)
        self.config['creatorId']='20';self.timeline.export();self.assertEqual(self.runtime(),{})
    def test_validation_and_independent_gameplay_event(self):
        self.register();self.register(owner='guardian_02',value=1);self.register(event='hit',value=2)
        for markers in ([self.marker(time=1)],[self.marker(time=float('nan'))],[self.marker(),self.marker()],
                        [self.marker(group='guardian_02:heavy:step')],[self.marker(event='hit',group=':heavy:hit')]):
            with self.assertRaises(ValueError): self.save(*markers)
        self.timeline.save_events(dict(owner=self.owner,events=[dict(event='hit',group=':heavy:hit',variant='',gain=1)]))
        self.assertEqual(list(self.runtime()[self.owner]['events']),['hit']);self.assertEqual(self.runtime()[self.owner]['clipRadius'],0)
        self.timeline.save_events(dict(owner=self.owner,events=[]));self.assertEqual(self.runtime(),{})
    def test_sound_session_uses_existing_pose_bridge_and_is_draft_only(self):
        self.register();before=self.combat.manifest_path.read_bytes()
        def bridge(session,defs):
            self.assertEqual(session['mode'],'sound');self.assertEqual(len(defs),2)
            self.assertEqual(len(defs[0]['variants']),1)
            self.combat.update_editor_state(dict(sessionId=session['sessionId'],action='set-event',eventName='a',normalizedTime=.32,duration=1.5))
            return {'duration':1.5}
        result=self.timeline.open(dict(key=self.key,duration=0,markers=[self.marker(),self.marker('b',time=.7)]),bridge)
        session=result['session'];self.assertEqual(session['duration'],1.5);self.assertEqual(session['events']['a']['normalizedTime'],.32)
        self.assertEqual(session['events']['b']['normalizedTime'],.7)
        self.assertFalse(self.timeline.path.exists());self.assertEqual(self.combat.manifest_path.read_bytes(),before)
        with self.assertRaises(ValueError):self.combat.update_editor_state(dict(sessionId=session['sessionId'],action='set-event',eventName='Hit',normalizedTime=.5,duration=1.5))
        self.combat.begin_editor_session('guardian_01__attack')
        with self.assertRaises(ValueError):self.combat.editor_state(session['sessionId'])
    def test_animation_republication_requires_review(self):
        self.register();self.save(self.marker());self.anim.clips[self.owner][0]['asset_id']='101'
        self.assertTrue(self.timeline.export());self.assertEqual(self.runtime(),{})
        self.save(self.marker());self.assertIn('101',self.runtime()[self.owner]['clips'])
        self.anim.clips[self.owner].pop(0);self.assertTrue(self.timeline.export());self.assertEqual(self.runtime(),{})
    def test_routes_and_empty_export(self):
        self.assertEqual(self.timeline.export(),[]);self.assertEqual(self.runtime(),{})
        deps={'sounds':self.catalog,'sound_timelines':self.timeline,'publication_config':lambda:self.config}
        self.register();self.assertEqual(sounds.read(urlparse('/api/sounds/timelines'),deps)[0],200)
        self.assertEqual(sounds.write('/api/sounds/timeline-save',lambda:dict(key=self.key,duration=1,markers=[self.marker()]),deps)[0],200)
        self.assertEqual(sounds.write('/api/sounds/event-save',lambda:dict(owner=self.owner,events=[dict(event='step',group=':heavy:step')]),deps)[0],400)
        self.assertEqual(sounds.write('/api/sounds/timeline-save',lambda:dict(key=self.key,duration=1,markers=[]),deps)[0],200)
        self.assertEqual(self.runtime(),{})
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/sound_cues_m748.lua')],cwd=ROOT,check=True,timeout=15)
    def test_wiring(self):
        def text(name):return (ROOT/name).read_text(encoding="utf-8")
        self.assertIn('GetSoundLowerTrack',text('src/client/monster/MonsterAttackLocomotionController.luau'))
        self.assertIn('DamageSignals.Event:Connect',text('src/server/audio/MonsterSoundEvents.luau'))
        self.assertIn('Game1MonsterRuntime',text('src/server/audio/MonsterSoundEvents.luau'))
        self.assertIn('StudioSoundTimelinePlayback',text('system/studio-plugin/plugin.project.json'))
        self.assertIn('"mode": str(session.get("mode")',text('system/control-center/studio_bridge.py'))
        self.assertRegex(text('system/control-center/static/index.html'),r'sound-timelines\.js\?v=\d+')
        self.assertIn('deps[\'sound_timelines\'].export(audio_ids=audio_ids)',text('system/control-center/api/write_world.py'))
        for path in ('src/client/audio/MonsterSoundController.luau','src/client/audio/SpatialSoundPool.luau'):
            self.assertNotIn('LoadAnimation',text(path));self.assertNotIn('Bone.Transform',text(path))


if __name__=='__main__':unittest.main()
