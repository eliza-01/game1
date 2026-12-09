"""M800j: catalog / manifest / browser and actual equipment audio modules."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest
import test_m795_sound_sections as workspace
from services.sound_environment import SoundEnvironment, EVENTS, SWITCH_TYPES, RUNTIME, MANIFEST
from weapon_store import WEAPON_TYPES

ROOT=Path(__file__).resolve().parents[2]

class WeaponSwitch(unittest.TestCase):
    def setUp(self):
        self.f=workspace.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.env=SoundEnvironment(self.f.root,self.f.catalog,lambda:self.f.config)
    def save(self,**kwargs):
        return self.env.save(dict(mode='events',revision=self.env.snapshot()['revision'],profile={e:'' for e in EVENTS},**kwargs))
    def runtime(self):return json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
    def test_binding_validation_approval_and_reassign(self):
        self.assertEqual(SWITCH_TYPES,('hands',*WEAPON_TYPES))
        a=self.f.register(name='sword',event='weaponswitch',value=10)
        b=self.f.register(name='bow',event='weaponswitch',value=11,approve=False)
        self.f.register(name='old',event='equip',value=12)
        self.f.register(name='private',event='weaponswitch',owner='guardian_01',value=13)
        snap=self.save(weaponSwitch={'sword':':sword:weaponswitch','bow':':bow:weaponswitch','hands':''})
        self.assertEqual(snap['weaponSwitchTypes'],list(SWITCH_TYPES))
        self.assertEqual(self.runtime()['weaponSwitch'],{'sword':'weaponswitch|:sword:weaponswitch'})
        self.assertEqual(self.runtime()['cues']['weaponswitch|:sword:weaponswitch']['event'],'weaponswitch')
        self.assertTrue(any('Weapon switch bow' in w for w in snap['warnings']))
        with self.assertRaises(ValueError):self.env.assert_reassign(self.f.catalog.row(a['id']))
        before=(self.f.root/MANIFEST).read_bytes()
        for invalid in ({'invalid':':sword:weaponswitch'},{'sword':':old:equip'},{'sword':'guardian_01:private:weaponswitch'},{'sword':1}):
            with self.assertRaises(ValueError):self.save(weaponSwitch=invalid)
            self.assertEqual((self.f.root/MANIFEST).read_bytes(),before)
        self.save();self.assertEqual((self.f.root/MANIFEST).read_bytes(),before) # old environment page/API
        row=self.f.catalog.row(b['id']);self.f.catalog._set(row['sha'],'user:10',state='published',asset_id='911',moderation='Approved');self.env.export()
        self.assertIn('bow',self.runtime()['weaponSwitch'])
        self.save(weaponSwitch={});self.assertNotIn('weaponSwitch',self.runtime());self.assertNotIn('weaponSwitch',self.env.load())
    def test_actual_lua(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/weapon_switch_m800j.lua')],cwd=ROOT,check=True,timeout=15)
    def test_commit_wiring(self):
        equip=(ROOT/'src/server/weapon/WeaponEquipService.luau').read_text();selection=(ROOT/'src/server/weapon/WeaponSelectionService.luau').read_text()
        self.assertIn('ApplyModifiers(character, row.statModifiers or {})\n    SwitchAudio.Commit',equip)
        self.assertIn('Equip(character, previous, nil, nil, true)',selection)
        self.assertEqual(equip.split('function WeaponEquipService.Equip(',1)[1].split('-- Common actor equipment',1)[0].count('Unequip(character, true)'),4)
        self.assertIn('InitializeSwitchAudio(character)',(ROOT/'src/server/character/CharacterService.luau').read_text())
        self.assertIn('WaitForChild("WeaponSwitchSound")',(ROOT/'src/client/init.client.luau').read_text())

@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class SwitchBrowser(unittest.TestCase):
    def test_switch_bindings_and_separate_page_save(self):
        b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');b.setUp();self.addCleanup(b.doCleanups);p=b.page
        b.f.register(name='sword',event='weaponswitch',value=21);b.f.register(name='bow',event='weaponswitch',value=22);b.f.register(name='wind',event='wind',value=23)
        env=SoundEnvironment(b.f.root,b.f.catalog,lambda:b.f.config)
        b.go('gameplay-events');s=p.locator('[data-env-field="weapon:sword"]');s.wait_for()
        self.assertEqual(p.locator('[data-env-field^="weapon:"]').count(),len(SWITCH_TYPES))
        s.select_option(':sword:weaponswitch');p.locator('[data-env-field="weapon:bow"]').select_option(':bow:weaponswitch')
        b.go('environment-events');wind=p.locator('[data-env-field=wind]');wind.wait_for();wind.select_option(':wind:wind')
        def save():
            p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        save();self.assertNotIn('weaponSwitch',env.load());b.go('gameplay-events');s.wait_for();self.assertEqual(s.input_value(),':sword:weaponswitch');save()
        self.assertEqual(env.load()['weaponSwitch'],{'sword':':sword:weaponswitch','bow':':bow:weaponswitch'})
        self.assertEqual(env.load()['events'],{'wind':':wind:wind'});self.assertEqual(b.errors,[])

if __name__=='__main__':unittest.main()
