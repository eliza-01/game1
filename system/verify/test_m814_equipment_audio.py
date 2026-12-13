"""M814 offline acceptance: real migration, actual API/compiler, permission IDs."""
import json
from pathlib import Path
import unittest
import test_m748_sound_timelines as fixture
from services.sound_catalog import SoundCatalog, EVENTS
from services.sound_equipment import TYPES
from services.sound_environment import SoundEnvironment, MANIFEST as ENV, RUNTIME
from services.sound_mixer import SoundMixer, DEFAULTS, MANIFEST as MIX
from migrations.m814_equipment_audio import migrate
from sqlite_connection import connect
from api import write_world


class EquipmentMigration(unittest.TestCase):
    def setUp(self):
        self.f=fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.root=self.f.root;self.db=self.f.catalog.db
    def old(self, name='sword', value=7, event='equip'):
        row=self.f.register(name=name,event=event,value=value)
        with connect(self.db) as c:
            c.execute('UPDATE sound_variants SET event=?,filename=?,events=? WHERE id=?',('weaponswitch',f'{name}_weaponswitch_01.wav','["weaponswitch"]',row['id']))
        return row
    def write(self,path,value):
        p=self.root/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(json.dumps(value))
    def read(self,table):
        with connect(self.db) as c:return [tuple(row) for row in c.execute('SELECT * FROM '+table)]
    def test_migration_idempotence_and_runtime_permission_gate(self):
        row=self.old();self.f.catalog.permissions.save({'universe':'42','automatic':False})
        with connect(self.db) as c:c.execute('INSERT INTO asset_permission_receipts VALUES (?,?,?,?,?)',('42','907','granted','test',1))
        self.write(ENV,{'schemaVersion':1,'zones':{},'events':{},'weaponSwitch':{'sword':':sword:weaponswitch','axe':':sword:weaponswitch'}})
        gains=dict(DEFAULTS, Combat=.704, Event_step=.42, Event_equip=.797, Event_weaponswitch=.61);gains.pop('Event_unequip')
        self.write(MIX,{'schemaVersion':2,'gains':gains})
        preserved={t:self.read(t) for t in ('sound_publications','sound_variant_revisions','asset_permission_receipts','sound_content')}
        with self.assertRaisesRegex(ValueError,'M814'):SoundCatalog(self.root,self.f.anim)
        self.assertEqual(migrate(self.root),1);self.assertEqual(migrate(self.root),0)
        for table,rows in preserved.items(): self.assertEqual(self.read(table),rows)
        self.assertEqual(self.f.catalog.row(row['id'])['filename'],'sword_equip_01.wav')
        env=SoundEnvironment(self.root,self.f.catalog,lambda:self.f.config);self.assertEqual(env.load()['equipment'],{'equip':{'sword':':sword:equip','axe':':sword:equip'}})
        mixer=SoundMixer(self.root,self.f.catalog.lock);g=mixer.load();self.assertEqual((g['Combat'],g['Event_step'],g['Event_equip'],g['Event_unequip']),(.704,.42,.61,1))
        class Build:
            def preflight(self,payload):return {'ok':True}
            prepare=preflight
        deps={'sounds':self.f.catalog,'publication_config':lambda:self.f.config,'sound_timelines':self.f.timeline,'lod_manager':Build()}
        for stage in ('preflight','prepare'):
            code,result=write_world.route('/api/lod-manager/'+stage,lambda:{},deps)
            self.assertEqual(code,200,result);self.assertEqual(result['audioPermissions']['confirmed'],1)
        compiled=json.loads((self.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0]);self.assertEqual(compiled['cues']['equip|:sword:equip']['variants'][0]['assetId'],'907')
        self.assertNotIn('weaponSwitch',compiled)
    def test_hands_binding_migrates_to_unequip(self):
        self.old('hands');self.write(ENV,{'schemaVersion':1,'zones':{},'events':{},'weaponSwitch':{'hands':':hands:weaponswitch'}})
        migrate(self.root);env=SoundEnvironment(self.root,self.f.catalog,lambda:self.f.config)
        self.assertEqual(env.load()['equipment']['unequip'],dict.fromkeys(TYPES,':hands:equip'))
        self.assertEqual(migrate(self.root),0)
    def test_collision_and_timeline_refuse_without_mutation(self):
        self.old();self.f.register(name='sword',event='equip',value=8)
        before=self.read('sound_variants')
        self.write(ENV,{'schemaVersion':1,'zones':{},'events':{}})
        with self.assertRaisesRegex(ValueError,'collision'):migrate(self.root)
        self.assertEqual(self.read('sound_variants'),before)
        self.write('assets/manifests/sound-timelines.json',{'schemaVersion':1,'project':'game1','clips':{'test':{'markers':[{'event':'equip'}]}},'events':{}})
        with self.assertRaisesRegex(ValueError,'remove equipment animation markers'):migrate(self.root)
        self.assertEqual(self.read('sound_variants'),before)
    def test_no_duplicate_event_contract_and_warning_on_unapproved(self):
        self.assertNotIn('weaponswitch',EVENTS)
        self.assertNotIn('equip',self.f.timeline.snapshot()['actorTimedEvents'])
        self.f.register(name='sword',event='unequip',value=7,approve=False)
        env=SoundEnvironment(self.root,self.f.catalog,lambda:self.f.config)
        env.save(dict(mode='events',revision=env.snapshot()['revision'],profile={e:'' for e in ('wind','dawn','nightfall','waterenter','waterexit')},equipment={'unequip':{'sword':':sword:unequip'}}))
        self.f.catalog.permissions.save({'universe':'42','automatic':False})
        class Build:
            def preflight(self,payload):return {'ok':True}
        code,result=write_world.route('/api/lod-manager/preflight',lambda:{},{'sounds':self.f.catalog,'publication_config':lambda:self.f.config,'sound_timelines':self.f.timeline,'lod_manager':Build()})
        self.assertEqual(code,200,result);self.assertTrue(any('Unequip sword' in w for w in result['soundWarnings']))
