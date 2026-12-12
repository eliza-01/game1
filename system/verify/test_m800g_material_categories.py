"""M800g: authored category overrides, Ground migration, shared runtime policy."""
import json
from pathlib import Path
import re
import shutil
import unittest
from urllib.parse import urlparse

import test_m795_sound_sections as workspace
from api import sounds
from services import sound_materials as materials
from services.sound_environment import SoundEnvironment, MANIFEST, RUNTIME, encoded

ROOT=Path(__file__).resolve().parents[2]
PATH='/api/sounds/environment'


class MaterialCategories(unittest.TestCase):
    def setUp(self):
        self.f=workspace.fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.f.register(name='boots_earth');self.f.register(name='ground',event='hit',value=2)
        self.f.register(name='stone',event='hit',value=3)
        self.env=SoundEnvironment(self.f.root,self.f.catalog,lambda:self.f.config)
        self.deps=dict(sounds=self.f.catalog,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config)
        self.path=self.f.root/MANIFEST
        self.path.parent.mkdir(parents=True,exist_ok=True)
        self.legacy={'schemaVersion':1,'zones':{},'events':{},'materials':{'surface':{'earth':':boots_earth:step'}},'combat':{'melee':{'surface':{'earth':':ground:hit'}},'bow':{'surface':{'earth':':stone:hit'}}}}
        self.path.write_text(encoded(self.legacy))
    def read(self):
        code,result=sounds.read(urlparse(PATH),self.deps);self.assertEqual(code,200,result);return result
    def write(self,**kwargs):
        return sounds.write(PATH,lambda:dict(mode='materials',profile=self.read()['materials'],revision=self.read()['revision'],**kwargs),self.deps)
    def runtime(self):
        return json.loads((self.f.root/RUNTIME).read_text().split('[=[',1)[1].split(']=]',1)[0])
    def test_defaults_match_runtime(self):
        src=(ROOT/'src/shared/audio/SurfaceSoundMaterial.luau').read_text().split('local ROBLOX = table.freeze({',1)[1].split('})',1)[0]
        native={name:value.strip('"') if value!='false' else '' for name,value in re.findall(r'(\w+)\s*=\s*("[a-z]+"|false)',src)}
        self.assertEqual(len(native),45);self.assertEqual(native,materials.NATIVE_DEFAULTS)
        self.assertEqual(native['Sandstone'],'ground')
    def test_migration_export_and_reset(self):
        initial=self.read();self.assertEqual(initial['materialFamilies'][0],'ground');self.assertNotIn('earth',initial['materialFamilies'])
        self.assertEqual(initial['materials']['surface'],{'ground':':boots_earth:step'})
        self.assertEqual(initial['combat']['pierce']['surface'],{'ground':':stone:hit'})
        self.env.export();self.assertEqual(self.env.load(),self.legacy)
        self.assertEqual(self.runtime()['materials']['surface'],{'ground':'step|:boots_earth:step'})
        self.assertEqual(self.runtime()['combat']['slash']['surface'],{'ground':'hit|:ground:hit'})
        self.assertEqual(self.runtime()['combat']['pierce']['surface'],{'ground':'hit|:stone:hit'})
        full={**initial['materialCategories'], 'terrain':{**initial['materialCategories']['terrain'],'Limestone':'ground','Grass':'','Sandstone':'stone'}, 'parts':{**initial['materialCategories']['parts'],'Limestone':'sand'}}
        code,snap=self.write(materialCategories=full);self.assertEqual(code,200,snap)
        overrides={'terrain':{'Limestone':'ground','Grass':'','Sandstone':'stone'},'parts':{'Limestone':'sand'}}
        self.assertEqual(self.env.load()['materialCategories'],overrides)
        self.assertEqual(self.runtime()['materialCategories'],overrides)
        self.assertEqual(self.env.load()['combat'],self.legacy['combat'])
        self.assertEqual(snap['materialCategories'],full)
        self.env.export();self.assertEqual(self.runtime()['materialCategories'],overrides)
        self.assertEqual(self.write()[0],200);self.assertEqual(self.env.load()['materialCategories'],overrides)
        self.assertEqual(self.write(materialCategories=initial['materialCategoryDefaults'])[0],200)
        self.assertNotIn('materialCategories',self.env.load());self.assertNotIn('materialCategories',self.runtime())
    def test_invalid_and_stale_changes_are_non_destructive(self):
        self.env.export();before=self.path.read_bytes();runtime=self.runtime()
        for bad in ({'Invalid':'ground'},{'Ground':'lava'},[],{'terrain':{}}, {'terrain':{},'parts':{},'extra':{}}, *({'terrain':row,'parts':{}} for row in ({'Invalid':'ground'},{'Ground':'lava'},{'Ground':None},{'Water':'ground'},{'Air':'wood'},[]))):
            self.assertEqual(self.write(materialCategories=bad)[0],400,bad)
        self.assertEqual(self.path.read_bytes(),before);self.assertEqual(self.runtime(),runtime)
        rev=self.read()['revision'];self.assertEqual(self.write(materialCategories={'terrain':{'Sandstone':'sand'},'parts':{}})[0],200)
        code,_=sounds.write(PATH,lambda:dict(mode='materials',profile=self.read()['materials'],revision=rev,materialCategories={'terrain':{'Sandstone':'stone'},'parts':{}}),self.deps)
        self.assertEqual(code,400);self.assertEqual(self.env.load()['materialCategories'],{'terrain':{'Sandstone':'sand'}})
        with self.assertRaises(ValueError):materials.normalize({'surface':{'earth':'a','ground':'b'}})
        self.assertEqual(materials.conflicts({'terrain':{'earth':'a'},'assets':{'ground':'b'}}),{'ground':{'terrain':'a','assets':'b'}})


@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class CategoryBrowser(unittest.TestCase):
    def test_category_edit_persists_across_tabs_save_and_reset(self):
        b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');b.setUp();self.addCleanup(b.doCleanups);p=b.page
        b.go('environment-materials');p.locator('[data-env-field="surface:ground"]').wait_for()
        p.locator('.sound-material-categories summary').click()
        self.assertEqual(p.locator('[data-native-category]').count(),45)
        self.assertTrue(p.locator('[data-native-category=Water]').is_disabled())
        limestone=p.locator('[data-native-category=Limestone]')
        self.assertEqual(p.locator('[data-native-category=Sandstone]').input_value(),'ground')
        limestone.select_option('ground');p.locator('[data-native-category=Grass]').select_option('')
        b.go('library');b.go('environment-materials');p.locator('.sound-material-categories[open]').wait_for()
        self.assertEqual(limestone.input_value(),'ground')
        p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        env=SoundEnvironment(b.f.root,b.f.catalog,lambda:b.f.config)
        self.assertEqual(env.load()['materialCategories'],{'terrain':{'Limestone':'ground','Grass':''}})
        self.assertTrue(p.locator('.sound-material-categories').evaluate('(e)=>e.open'));p.locator('[data-category-reset]').click();self.assertEqual(limestone.input_value(),'stone')
        p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        self.assertNotIn('materialCategories',env.load());self.assertEqual(b.errors,[])

if __name__=='__main__':unittest.main()
