"""M800i independent native source maps, safe migration and browser drafts."""
import unittest
import shutil
import test_m795_sound_sections as workspace
import test_m800g_material_categories as previous
from services.sound_environment import SoundEnvironment, encoded
from services import sound_materials as materials


class SourceMigration(unittest.TestCase):
    def test_legacy_shared_map_migrates_without_rewriting_bindings(self):
        f=previous.MaterialCategories('test_defaults_match_runtime');f.setUp();self.addCleanup(f.doCleanups)
        old={**f.legacy,'materialCategories':{'Limestone':'sand','Grass':''}}
        f.path.write_text(encoded(old));before=f.path.read_bytes()
        snap=f.read()
        for source in materials.NATIVE_SOURCES:
            self.assertEqual(snap['materialCategories'][source]['Limestone'],'sand')
            self.assertEqual(snap['materialCategories'][source]['Grass'],'')
        f.env.export();self.assertEqual(f.path.read_bytes(),before)
        self.assertEqual(f.runtime()['materialCategories'],{source:old['materialCategories'] for source in materials.NATIVE_SOURCES})
        snap['materialCategories']['parts']['Limestone']='stone'
        code,result=f.write(materialCategories=snap['materialCategories']);self.assertEqual(code,200,result)
        expected={'terrain':{'Limestone':'sand','Grass':''},'parts':{'Grass':''}}
        self.assertEqual(f.env.load()['materialCategories'],expected)
        self.assertEqual(f.runtime()['materialCategories'],expected)
        self.assertEqual(f.env.load()['combat'],old['combat'])
        self.assertEqual(f.env.load()['materials'],{'surface':{'ground':':boots_earth:step'}})
        before=f.path.read_bytes()
        self.assertEqual(f.write(materialCategories={'Limestone':'sand'})[0],400)
        self.assertEqual(f.path.read_bytes(),before)
        self.assertEqual(f.write()[0],200)
        self.assertEqual(f.env.load()['materialCategories'],expected)


@unittest.skipUnless(workspace.sync_playwright and shutil.which('chromium'),'Requires Chromium and Playwright')
class SourceBrowser(unittest.TestCase):
    def test_switch_search_save_and_independent_reset(self):
        b=workspace.SoundSectionsBrowser('test_library_all_owners_and_registration');b.setUp();self.addCleanup(b.doCleanups);p=b.page
        b.go('environment-materials');p.locator('[data-env-field="surface:ground"]').wait_for()
        p.locator('.sound-material-categories summary').click()
        source=p.locator('[data-category-source]');search=p.locator('[data-category-search]');lime=p.locator('[data-native-category=Limestone]')
        search.fill('limestone');lime.select_option('sand')
        source.select_option('parts');self.assertEqual(search.input_value(),'limestone');self.assertEqual(lime.input_value(),'stone');lime.select_option('wood')
        b.go('library');b.go('environment-materials');p.locator('.sound-material-categories[open]').wait_for()
        self.assertEqual(source.input_value(),'parts');self.assertEqual(lime.input_value(),'wood')
        source.select_option('terrain');self.assertEqual(lime.input_value(),'sand')
        def save():
            p.locator('#sounds-environment-save').click();p.wait_for_function("document.querySelector('#sounds-environment-status').textContent.startsWith('Saved')")
        save();env=SoundEnvironment(b.f.root,b.f.catalog,lambda:b.f.config)
        self.assertEqual(env.load()['materialCategories'],{'terrain':{'Limestone':'sand'},'parts':{'Limestone':'wood'}})
        self.assertTrue(p.locator('.sound-material-categories').evaluate('(e)=>e.open'))
        p.locator('[data-category-reset]').click();self.assertEqual(lime.input_value(),'stone');source.select_option('parts');self.assertEqual(lime.input_value(),'wood')
        save();self.assertEqual(env.load()['materialCategories'],{'parts':{'Limestone':'wood'}})
        p.locator('[data-category-reset]').click();save();self.assertNotIn('materialCategories',env.load());self.assertEqual(b.errors,[])

if __name__=='__main__':unittest.main()
