"""Equipment producer/consumer and existing bounded pool regression (M800j → M814)."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest
import test_m795_sound_sections as workspace
from services.sound_environment import SoundEnvironment, EVENTS, RUNTIME, MANIFEST
from services.sound_equipment import TYPES
from weapon_store import WEAPON_TYPES
ROOT=Path(__file__).resolve().parents[2]

class Equipment(unittest.TestCase):
    def setUp(self):
        self.f=workspace.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.env=SoundEnvironment(self.f.root,self.f.catalog,lambda:self.f.config)
    def save(self,**kwargs):
        return self.env.save(dict(mode='events',revision=self.env.snapshot()['revision'],profile={e:'' for e in EVENTS},**kwargs))
    def runtime(self):return json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
    def test_binding_validation_approval_and_reassign(self):
        self.assertEqual(TYPES,tuple(WEAPON_TYPES))
        a=self.f.register(name='sword',event='equip',value=10)
        b=self.f.register(name='bow',event='unequip',value=11,approve=False)
        self.f.register(name='private',event='equip',owner='guardian_01',value=13)
        snap=self.save(equipment={'equip':{'sword':':sword:equip'},'unequip':{'bow':':bow:unequip'}})
        self.assertEqual(snap['equipmentTypes'],list(TYPES))
        self.assertEqual(self.runtime()['equipment'],{'equip':{'sword':'equip|:sword:equip'}})
        self.assertEqual(self.runtime()['cues']['equip|:sword:equip']['event'],'equip')
        self.assertTrue(any('Unequip bow' in w for w in snap['warnings']))
        with self.assertRaises(ValueError):self.env.assert_reassign(self.f.catalog.row(a['id']))
        before=(self.f.root/MANIFEST).read_bytes()
        for invalid in ({'bad':{}},{'equip':{'hands':':sword:equip'}},{'equip':{'sword':':bow:unequip'}},{'equip':{'sword':'guardian_01:private:equip'}},{'equip':{'sword':1}}):
            with self.assertRaises(ValueError):self.save(equipment=invalid)
            self.assertEqual((self.f.root/MANIFEST).read_bytes(),before)
        with self.assertRaises(ValueError):self.save(weaponSwitch={})
        self.save();self.assertEqual((self.f.root/MANIFEST).read_bytes(),before)
        row=self.f.catalog.row(b['id']);self.f.catalog._set(row['sha'],'user:10',state='published',asset_id='911',moderation='Approved');self.env.export()
        self.assertIn('bow',self.runtime()['equipment']['unequip'])
        self.save(equipment={});self.assertNotIn('equipment',self.runtime());self.assertNotIn('equipment',self.env.load())
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/weapon_switch_m800j.lua')],cwd=ROOT,check=True,timeout=15)
    def test_commit_wiring(self):
        equip=(ROOT/'src/server/weapon/WeaponEquipService.luau').read_text();selection=(ROOT/'src/server/weapon/WeaponSelectionService.luau').read_text()
        self.assertIn('ApplyModifiers(character, row.statModifiers or {})\n    EquipmentAudio.Commit',equip)
        self.assertIn('Equip(character, previous, nil, nil, true)',selection)
        self.assertEqual(equip.split('function WeaponEquipService.Equip(',1)[1].split('-- Common actor equipment',1)[0].count('Unequip(character, true)'),4)
        self.assertIn('InitializeEquipmentAudio(character)',(ROOT/'src/server/character/CharacterService.luau').read_text())
        self.assertIn('WaitForChild("EquipmentSound")',(ROOT/'src/client/init.client.luau').read_text())

@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class EquipmentBrowser(unittest.TestCase):
    def test_equipment_bindings_and_separate_page_save(self):
        b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');b.setUp();self.addCleanup(b.doCleanups);p=b.page
        b.f.register(name='sword',event='equip',value=21);b.f.register(name='bow',event='unequip',value=22);b.f.register(name='wind',event='wind',value=23)
        env=SoundEnvironment(b.f.root,b.f.catalog,lambda:b.f.config)
        b.go('gameplay-events');s=p.locator('[data-env-field="equipment:equip:sword"]');s.wait_for()
        self.assertEqual(p.locator('[data-env-field^="equipment:"]').count(),2*len(TYPES))
        s.select_option(':sword:equip');p.locator('[data-env-field="equipment:unequip:bow"]').select_option(':bow:unequip')
        b.go('environment-events');wind=p.locator('[data-env-field=wind]');wind.wait_for();wind.select_option(':wind:wind')
        def save():
            p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        save();self.assertNotIn('equipment',env.load());b.go('gameplay-events');s.wait_for();self.assertEqual(s.input_value(),':sword:equip');save()
        self.assertEqual(env.load()['equipment'],{'equip':{'sword':':sword:equip'},'unequip':{'bow':':bow:unequip'}})
        self.assertEqual(env.load()['events'],{'wind':':wind:wind'});self.assertEqual(b.errors,[])
