"""M798: actual shared catalog / timeline stores, bridge contract and browser."""
import shutil
import subprocess
import unittest
from pathlib import Path
from urllib.parse import urlparse

import test_m795_sound_sections as browser
import test_m748_sound_timelines as fixture
from services.sound_subjects import SoundSubjects
from api import sounds
from api.write_dispatch import _refresh_sound_bindings

ROOT=Path(__file__).resolve().parents[2]


def clip(ident, asset, slot, **kw):
    return dict(clip_id=ident, asset_id=str(asset), slot=slot, name=ident, variant=1,
                status='PUBLISHED', revision=1, sha256='a', looped=slot in ('run','walk'), **kw)


class CharacterRows:
    def list(self):
        return [dict(id='human_male',display_name='Human Male',visual_mode='assembly',assembly_resolved={'rig':{'asset_id':'501'}}),
                dict(id='human_female',display_name='Human Female',model_asset_id='502')]


class PlayerAnimations:
    def __init__(self):
        self.run=clip('human_common__run',301,'run',scope='base')
        self.attack=clip('human_male__attack',302,'attack',weapon_set='1hs')
    def snapshot(self, ident):
        return dict(items=[dict(clip('obsolete',399,'run'),overriddenByCommon=True),self.attack] if ident=='human_male' else [],
                    inherited=[dict(self.run,status='COMMON')])


class NpcRows:
    def list(self): return [dict(slug='guard_01',name_en='Guard',model_asset_id='503')]


class NpcAnimations:
    def __init__(self): self.run=clip('npc__guard_01__run',303,'run',weapon_set='1hs')
    def list_for_monster(self, slug): return [self.run] if slug=='guard_01' else []


def add_subjects(f):
    p,n=PlayerAnimations(),NpcAnimations()
    f.catalog.subjects=SoundSubjects(CharacterRows(),p,NpcRows(),n)
    return p,n


class ActorSoundM798(unittest.TestCase):
    def setUp(self):
        self.f=fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.p,self.n=add_subjects(self.f)
        self.deps=dict(sounds=self.f.catalog,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)
    def save(self,key,marker):
        return sounds.write('/api/sounds/timeline-save',lambda:dict(key=key,duration=1,markers=[marker]),self.deps)
    def test_owner_identity_common_and_unique_runtime(self):
        common=self.f.register()
        unique=self.f.register(owner='character__human_male',event='attack',name='sword',value=1)
        npc=self.f.register(owner='npc__guard_01',name='boots',value=2)
        self.assertEqual(unique['filename'],'human_male_sword_attack_01.wav')
        self.assertEqual(npc['filename'],'npc_guard_01_boots_step_01.wav')
        owner={o['slug']:o for o in self.f.catalog.snapshot(self.f.config)['owners']}
        self.assertEqual(owner['character__human_male']['subjectType'],'characters')
        snap=self.f.timeline.snapshot();rows={r['key']:r for r in snap['clips']}
        self.assertNotIn('character__human_male|obsolete',rows)
        self.assertEqual(rows['character__human_male|human_common__run']['subjectId'],'human_male')
        for ident in ('human_male','human_female'):
            self.assertEqual(self.save('character__'+ident+'|human_common__run',self.f.marker())[0],200)
        self.assertEqual(self.save('character__human_male|human_male__attack',self.f.marker(event='attack',group='character__human_male:sword:attack'))[0],200)
        self.assertEqual(self.save('npc__guard_01|npc__guard_01__run',self.f.marker(group='npc__guard_01:boots:step'))[0],200)
        self.assertEqual(self.save('character__human_female|human_common__run',self.f.marker(group='npc__guard_01:boots:step'))[0],400)
        self.assertEqual(self.f.save(self.f.marker())['bindings'][self.f.key]['markers'][0]['event'],'step')
        r=self.f.runtime();self.assertEqual(r['guardian_01']['clips']['100']['slot'],'run')
        self.assertEqual(r['character__human_male']['clips']['301']['markers'][0]['variants'][0]['assetId'],'900')
        self.assertEqual(r['character__human_female']['clips']['301']['markers'][0]['variants'][0]['assetId'],'900')
        self.assertEqual(r['npc__guard_01']['clips']['303']['markers'][0]['variants'][0]['assetId'],'902')
        self.assertEqual(r['npc__guard_01']['subjectType'],'npcs')
        self.assertEqual(sounds.write('/api/sounds/reassign',lambda:dict(id=common['id'],owner='npc__guard_01'),self.deps)[0],400)
    def test_republish_review_and_dispatch(self):
        self.f.register();key='character__human_male|human_common__run'
        self.assertEqual(self.save(key,self.f.marker())[0],200)
        self.p.run.update(revision=2,sha256='b')
        code,result=_refresh_sound_bindings('/api/animations/shared',(200,{}),self.deps)
        self.assertEqual(code,200);self.assertIn('review',result['soundExportWarnings'][0]);self.assertEqual(self.f.runtime(),{})
        self.assertEqual(self.save(key,self.f.marker())[0],200)
        self.assertIn('301',self.f.runtime()['character__human_male']['clips'])
        self.n.run['status']='CHANGED'
        self.assertEqual(next(r for r in self.f.timeline.snapshot()['clips'] if r['subjectType']=='npcs')['animationAssetId'],'')
    def test_bridge_preview_uses_real_subject_and_new_tags(self):
        self.f.register(event='release');self.f.register(event='step',value=1)
        key='character__human_male|human_male__attack';before=self.f.combat.manifest_path.read_bytes()
        marker=self.f.marker(event='release',group=':heavy:release')
        def bridge(session,defs):
            self.assertEqual((session['subjectType'],session['subjectId'],session['modelAssetId'],session['animationAssetId']),('characters','human_male','501','302'))
            self.assertEqual(defs[0]['variants'][0]['assetId'],'900')
            return {'duration':1.2}
        result=self.f.timeline.open(dict(key=key,duration=0,markers=[marker]),bridge)
        self.assertEqual(result['session']['duration'],1.2)
        self.assertEqual(self.save(key,marker)[0],200)
        self.assertEqual(self.save(self.f.key,marker)[0],400)
        def npcbridge(session,defs):
            self.assertEqual((session['subjectType'],session['subjectId'],session['modelAssetId']),('npcs','guard_01','503'));return {'duration':1}
        self.f.timeline.open(dict(key='npc__guard_01|npc__guard_01__run',duration=0,markers=[self.f.marker()]),npcbridge)
        self.assertEqual(self.f.combat.manifest_path.read_bytes(),before)
    def test_lua_controller_and_clock(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/actor_sound_m798.lua')],cwd=ROOT,check=True,timeout=15)


@unittest.skipUnless(browser.sync_playwright and shutil.which('chromium'),'Requires Playwright and Chromium')
class ActorSoundBrowser(unittest.TestCase):
    def setUp(self):
        self.b=browser.SoundSectionsBrowser('test_library_all_owners_and_registration');self.b.setUp();self.addCleanup(self.b.doCleanups)
        add_subjects(self.b.f);self.p=self.b.page
        self.p.evaluate('game1SoundsLoad()');self.p.wait_for_function("document.querySelector('#sounds-owner option[value=character__human_male]')")
    def tearDown(self): self.assertEqual(self.b.errors,[])
    def test_character_npc_navigation_save_and_draft(self):
        p=self.p;self.b.go('animations-characters')
        p.locator('#sounds-binding-owner').select_option('character__human_male')
        p.locator('#sound-timeline-clip option[value="character__human_male|human_common__run"]').wait_for(state='attached')
        p.locator('#sound-timeline-clip').select_option('character__human_male|human_common__run')
        p.locator('#sound-timeline-add').click();p.locator('#sound-timeline-duration').fill('1');p.locator('#sound-timeline-duration').press('Tab')
        p.locator('[data-marker] [data-time]').fill('35');p.locator('[data-marker] [data-time]').press('Tab')
        self.b.go('library');self.b.go('animations-characters')
        self.assertEqual(p.locator('[data-marker] [data-time]').input_value(),'35')
        p.locator('#sound-timeline-save').click();p.wait_for_function("document.querySelector('#sound-timeline-status').textContent.startsWith('Saved')")
        self.assertIn('character__human_male|human_common__run',self.b.f.timeline.load()['clips'])
        self.b.go('animations-npcs')
        p.locator('#sound-timeline-clip option[value="npc__guard_01|npc__guard_01__run"]').wait_for(state='attached')
        self.assertEqual(p.locator('#sounds-binding-owner').input_value(),'npc__guard_01')
        self.b.go('animations');p.locator('#sound-timeline-clip option[value="guardian_01|guardian_01__run"]').wait_for(state='attached')
        self.assertTrue(p.locator('#sounds-binding-owner').input_value().startswith('guardian_'))
        self.b.go('gameplay');self.assertTrue(p.locator('#sound-timeline-gameplay').is_visible())
