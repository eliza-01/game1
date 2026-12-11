"""M797: real catalog and zone stores, API, Chromium and client Lua module regressions."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest
from urllib.parse import urlparse

import test_m795_sound_sections as workspace
from api import sounds
from location_store import LocationStore
from services.sound_environment import SoundEnvironment, DEFAULT, RUNTIME, source_digest

ROOT=Path(__file__).resolve().parents[2]
ZONE='location-123456789abc'
OTHER='location-234567890abc'
PART={'shape':'Block','size':[20,10,20],'worldCFrame':[0,0,0,1,0,0,0,1,0,0,0,1]}

def setup_zones(root):
    store=LocationStore(root,lambda action,**kw:{'placeId':42,'synchronized':True,'markerPath':'Workspace.system.Game1Authoring.Locations.zone'})
    for key,name in ((ZONE,'Village'),(OTHER,'Forest')):
        store.register({'locationId':key,'name':name,'placeId':42,'parts':[PART]})
    return store

class EnvironmentTest(unittest.TestCase):
    def setUp(self):
        self.f=workspace.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.store=setup_zones(self.f.root)
        self.deps=dict(sounds=self.f.catalog,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)
        self.env=SoundEnvironment(self.f.root,self.f.catalog,lambda:self.f.config)
        self.music=self.f.register(event='music',name='village',value=1)
        self.f.register(event='ambient',name='forest',value=2,approve=False)
        self.f.register(event='ambient',name='forest',value=3)
        self.f.register(event='wind',name='gust',value=4)
        self.f.register(owner='guardian_01',event='music',name='private',value=5)
    def read(self):
        code,result=sounds.read(urlparse('/api/sounds/environment'),self.deps);self.assertEqual(code,200,result);return result
    def write(self,profile,ident=ZONE,revision=None,mode='zone'):
        return sounds.write('/api/sounds/environment',lambda:dict(mode=mode,id=ident,profile=profile,revision=revision or self.read()['revision']),self.deps)
    def runtime(self):
        return json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
    def test_roundtrip_shared_groups_approval_and_revision(self):
        before=self.read();self.assertEqual(len(before['locations']),2);self.assertNotIn('guardian_01:private:music',{g['id'] for g in before['groups']})
        p=dict(DEFAULT,music=':village:music',day=':forest:ambient',night=':forest:ambient',priority=5,volume=.6)
        code,saved=self.write(p,revision=before['revision']);self.assertEqual(code,200,saved);self.assertEqual(saved['zones'][ZONE],p)
        self.assertEqual(self.write(p,OTHER,revision=before['revision'])[0],400)
        self.assertEqual(self.write(p,OTHER)[0],200)
        rt=self.runtime();self.assertEqual(len(rt['cues']),2);self.assertEqual(rt['zones'][ZONE]['music'],rt['zones'][OTHER]['music'])
        day=rt['cues'][rt['zones'][ZONE]['day']];self.assertEqual([v['assetId'] for v in day['variants']],['903']);self.assertEqual(day['variants'][0]['pitch'],0)
        self.assertEqual(rt['sourceDigest'],source_digest(self.env.load(),self.env.zones()))
        self.assertEqual(self.write(dict(p,priority=2.5))[0],400)
        self.assertEqual(self.write(dict(p,music='guardian_01:private:music'))[0],400)
        self.assertEqual(self.write(dict(p,day=':village:music'))[0],400)
        self.assertEqual(self.write(dict(p,intervalMax=2))[0],400)
        self.assertEqual(self.write(dict(p,volume=float('nan')))[0],400)
        self.assertEqual(self.write(p,'location-999999999999')[0],400)
        self.assertEqual(self.runtime(),rt)
    def test_events_atomic_and_publication_refresh(self):
        events=dict(wind=':gust:wind',dawn='',nightfall='',waterenter='',waterexit='')
        self.assertEqual(self.write(events,mode='events')[0],200)
        rt=self.runtime();self.assertIn('wind',rt['events'])
        self.assertEqual(self.write(dict(events,dawn=':gust:wind'),mode='events')[0],400)
        self.assertEqual(self.runtime(),rt)
        # Changes to a used group refresh the same compiled projection through existing API.
        self.assertEqual(self.write(dict(DEFAULT,music=':village:music'))[0],200)
        code,_=sounds.write('/api/sounds/save',lambda:dict(id=self.music['id'],events=[],profile={'volume':.25}),self.deps);self.assertEqual(code,200)
        self.assertEqual(self.runtime()['cues']['music|:village:music']['variants'][0]['volume'],.25)
        code,_=sounds.write('/api/sounds/reassign',lambda:dict(id=self.music['id'],owner='',name='other'),self.deps);self.assertEqual(code,400)
        self.f.config['creatorId']='99';warnings=self.env.export();self.assertTrue(warnings);self.assertEqual(self.runtime()['cues'],{})
        self.f.config['creatorId']='10';self.env.export();self.assertEqual(len(self.runtime()['cues']),2)
    def test_delete_retains_explicit_orphan_and_ignores_geometry(self):
        p=dict(DEFAULT,music=':village:music');self.assertEqual(self.write(p)[0],200)
        self.store.delete({'locationId':ZONE});warnings=self.env.export()
        self.assertTrue(any('zone missing' in w for w in warnings));self.assertNotIn(ZONE,self.runtime()['zones']);self.assertIn(ZONE,self.read()['zones'])
        self.assertEqual(self.write(None)[0],200);self.assertNotIn(ZONE,self.read()['zones'])
        self.assertEqual(self.store.snapshot()['recordCount'],1)
        self.assertEqual(self.runtime()['cues'],{})
    def test_actual_zone_http_adapter_and_preflight(self):
        from api import write_world
        self.assertEqual(self.write(dict(DEFAULT,music=':village:music'))[0],200)
        dependencies={**self.deps,'locations':self.store}
        dependencies.update({k:None for k in ('deco_layouts','location_assets','monster_spawns','npc_place_spawn','npc_register_spawn','npc_spawns','options_store','publication_credentials','request_active_studio_save','run_timeline_editor_bridge','sync_monster_to_studio','timelines')})
        code,result=write_world.route('/api/locations/delete',lambda:{'locationId':ZONE},dependencies)
        self.assertEqual(code,200,result);self.assertTrue(result['soundWarnings']);self.assertNotIn(ZONE,self.runtime()['zones'])
        code,result=write_world.route('/api/locations/register',lambda:{'locationId':ZONE,'name':'Restored village','placeId':42,'parts':[PART]},dependencies)
        self.assertEqual(code,200,result);self.assertIn(ZONE,self.runtime()['zones'])
        class Build:
            def preflight(_,payload): return {'ok':True}
        dependencies['lod_manager']=Build()
        (self.f.root/RUNTIME).write_text('stale')
        # M803i: export remains fresh, but an approved bound Audio ID needs a confirmed grant.
        code,error=write_world.route('/api/lod-manager/preflight',lambda:{},dependencies)
        self.assertEqual(code,400);self.assertIn('Universe ID',error['error'])
        self.f.catalog.permissions.save({'universe':'42','automatic':False})
        from unittest.mock import patch
        with patch('opencloud_assets.grant_universe_use',side_effect=lambda u,ids,**kw:{'successAssetIds':list(map(int,ids))}):
            permissions=self.f.catalog.permissions
            permissions.grant(permissions.catalog_ids(self.f.catalog.snapshot(self.f.config)['items']),{'apiKey':'test'},expected_universe='42')
        code,result=write_world.route('/api/lod-manager/preflight',lambda:{},dependencies)
        self.assertEqual(code,200,result);self.assertTrue(result['ok']);self.assertEqual(result['audioPermissions']['universe'],'42')
        self.assertIn(ZONE,self.runtime()['zones'])

    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/sound_environment_m797.lua')],cwd=ROOT,check=True,timeout=15)

@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class EnvironmentBrowser(unittest.TestCase):
    def setUp(self):
        self.f=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');self.f.setUp();self.addCleanup(self.f.doCleanups);self.page=self.f.page
        self.f.locations=setup_zones(self.f.f.root)
        self.f.f.register(event='music',name='village',value=7)
        self.f.f.register(event='ambient',name='forest',value=8)
        self.f.f.register(event='wind',name='gust',value=9)
    def tearDown(self): self.assertEqual(self.f.errors,[])
    def test_zones_events_and_draft_roundtrip(self):
        p=self.page;self.f.go('environment-zones');p.locator('[data-env-field=music]').wait_for()
        p.locator('#sounds-environment-zone').select_option(ZONE)
        p.locator('[data-env-field=music]').select_option(':village:music')
        p.locator('[data-env-field=day]').select_option(':forest:ambient')
        p.locator('[data-env-field=priority]').fill('8')
        self.f.go('library');self.f.go('environment-zones');p.locator('[data-env-field=priority]').wait_for()
        self.assertEqual(p.locator('[data-env-field=priority]').input_value(),'8')
        p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        env=SoundEnvironment(self.f.f.root,self.f.f.catalog,lambda:self.f.f.config)
        self.assertEqual(env.load()['zones'][ZONE]['priority'],8)
        self.f.go('environment-events');p.locator('[data-env-field=wind]').wait_for();p.locator('[data-env-field=wind]').select_option(':gust:wind')
        p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        self.assertEqual(env.load()['events'],{'wind':':gust:wind'})
        self.f.go('environment-zones');p.locator('[data-env-field=music]').wait_for();self.assertEqual(p.locator('[data-env-field=music]').input_value(),':village:music')
        p.once('dialog',lambda dialog:dialog.accept());p.locator('#sounds-environment-clear').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        self.assertNotIn(ZONE,env.load()['zones']);self.assertEqual(self.f.locations.snapshot()['recordCount'],2)
        self.assertFalse(any(path.endswith('/publish') for _,path in self.f.calls))

if __name__=='__main__':unittest.main()
