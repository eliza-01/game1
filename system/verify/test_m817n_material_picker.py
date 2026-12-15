"""M817n: shared visual material picker, no change to authored values."""
import shutil
import unittest
from pathlib import Path
try:
    from playwright.sync_api import sync_playwright
except ImportError:
    sync_playwright = None

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'


class MaterialPickerWiring(unittest.TestCase):
    def test_all_visual_material_consumers(self):
        names = ('deco-assets.js', 'mesh-authoring.js', 'location-asset-workflow.js',
                 'real-estate.js', 'monster-mesh-appearance.js', 'character-assemblies.js')
        html = (STATIC/'index.html').read_text(encoding='utf8')
        for name in names:
            self.assertIn('game1MaterialPicker?.mount(', (STATIC/name).read_text(encoding='utf8'), name)
            self.assertLess(html.index('material-picker.js'), html.index(name))
        self.assertIn('material-picker.css', html)


@unittest.skipUnless(sync_playwright and shutil.which('chromium'), 'Requires Playwright and Chromium')
class MaterialPickerBrowser(unittest.TestCase):
    def setUp(self):
        pw = sync_playwright().start(); self.addCleanup(pw.stop)
        browser = pw.chromium.launch(executable_path=shutil.which('chromium'), args=['--no-sandbox']); self.addCleanup(browser.close)
        self.page = browser.new_page(viewport={'width': 480, 'height': 350})
        self.page.set_default_timeout(4000)
        self.errors = []
        self.page.on('pageerror', lambda e: self.errors.append(str(e)))
        self.html = '''<label>Roblox Material<select id="a"><option>Plastic</option><option>Wood</option><option>Brick</option><option value="ForceField" disabled>ForceField · requires texture</option><option>Glass</option></select></label><dialog id="modal"><select id="b"><option>Plastic</option><option>Glass</option><option>Brick</option></select></dialog>'''
        self.load()

    def load(self):
        self.page.set_content(self.html)
        # The offline Chromium harness forbids navigation; preserve a browser-local
        # storage double across page rebuilds, using the exact Web Storage API.
        self.page.evaluate("""() => {if(!window.testStorage){const items=new Map();window.testStorage={getItem:k=>items.get(k)??null,setItem:(k,v)=>items.set(k,String(v))};Object.defineProperty(window,'localStorage',{value:window.testStorage,configurable:true});}}""")
        self.page.add_style_tag(path=STATIC/'material-picker.css')
        self.page.add_script_tag(path=STATIC/'material-picker.js')
        self.page.evaluate('''() => {window.changes=0; for(const s of document.querySelectorAll('select')){s.addEventListener('change',()=>changes++);game1MaterialPicker.mount(s);}}''')

    def menu(self, selector):
        control = self.page.locator(selector).locator('..')
        control.locator('.game1-material-trigger').click()
        return control.locator('.game1-material-popup')

    def names(self, menu):
        return menu.locator('.game1-material-choice').all_text_contents()

    def test_order_favorite_restore_and_no_save(self):
        menu = self.menu('#a')
        self.assertEqual(self.names(menu), ['Brick','ForceField · requires texture','Glass','Plastic','Wood'])
        self.assertTrue(menu.get_by_role('button',name='ForceField · requires texture',exact=True).is_disabled())
        menu.get_by_role('button',name='Add Wood to favorites').click()
        menu.get_by_role('button',name='Add Glass to favorites').click()
        self.assertEqual(self.names(menu), ['Glass','Wood','Brick','ForceField · requires texture','Plastic'])
        self.assertEqual(self.page.locator('#a').input_value(), 'Plastic')
        self.assertEqual(self.page.evaluate('changes'), 0)
        menu.get_by_role('button',name='Remove Wood from favorites').click()
        self.assertEqual(self.names(menu), ['Glass','Brick','ForceField · requires texture','Plastic','Wood'])
        self.assertEqual(self.page.evaluate('changes'), 0)
        menu.get_by_role('button',name='Brick',exact=True).click()
        self.assertEqual(self.page.locator('#a').input_value(),'Brick')
        self.assertEqual(self.page.evaluate('changes'), 1)
        self.assertFalse(menu.is_visible())
        self.load()
        menu = self.menu('#a')
        self.assertEqual(self.names(menu)[0],'Glass')
        self.assertEqual(self.errors, [])

    def test_shared_preference_modal_and_programmatic_refresh(self):
        menu = self.menu('#a')
        menu.get_by_role('button',name='Add Brick to favorites').click()
        self.page.keyboard.press('Escape')
        self.page.evaluate("document.querySelector('#modal').showModal(); document.querySelector('#b').value='Glass';game1MaterialPicker.refresh(document.querySelector('#b'))")
        menu = self.menu('#b')
        self.assertEqual(self.names(menu),['Brick','Glass','Plastic'])
        self.assertEqual(menu.get_by_role('button',name='Glass',exact=True).get_attribute('aria-pressed'),'true')
        box=menu.bounding_box();self.assertGreaterEqual(box['y'],0);self.assertLessEqual(box['y']+box['height'],351)
        menu.get_by_role('button',name='Remove Brick from favorites').click()
        self.assertEqual(self.page.evaluate('changes'),0)
        self.page.keyboard.press('Escape')
        self.assertTrue(self.page.locator('#modal').is_visible())
        self.assertFalse(menu.is_visible())
        self.page.evaluate("document.querySelector('#modal').close()")
        menu=self.menu('#a');self.assertEqual(self.names(menu)[0],'Brick')
        self.assertEqual(menu.get_by_role('button',name='Add Brick to favorites').count(),1)
        self.assertEqual(self.errors, [])

    def test_real_renderers_share_favorites_without_touching_drafts(self):
        import re
        html=(STATIC/'index.html').read_text(encoding='utf8')
        html=re.sub(r'<script src="[^"]*"></script>','',html)
        html=re.sub(r'<link rel="stylesheet" href="[^"]*">','',html)
        self.page.set_viewport_size({'width':1280,'height':900})
        self.page.set_content(html)
        self.page.evaluate('''() => {window.$=id=>document.getElementById(id);window.esc=v=>String(v??'');window.toast=()=>{};window.game1ConsumerAtlasEditor={sections:()=>[]};}''')
        for name in ('asset-manager.css','real-estate.css','deco-assets.css','material-picker.css'):
            self.page.add_style_tag(path=STATIC/name)
        for name in ('material-picker.js','mesh-authoring.js','monster-mesh-appearance.js','real-estate.js'):
            self.page.add_script_tag(path=STATIC/name)
        self.page.evaluate('''() => {
          window.materials=['Plastic','Wood','Glass','Brick'].map(id=>({id,label:id}));
          realEstateState.data={items:[],visualMaterials:materials};
          realEstateState.inspect={analysis:{meshes:[{name:'walls'}]},textures:[]};
          realEstateRenderTextures();
          document.getElementById('real-estate-view').hidden=false;
          document.querySelector('#real-estate-mesh-textures details').open=true;
          const host=document.createElement('div');host.id='fixture-monster';document.body.append(host);
          window.monsterDraft={body:{appearanceMode:'material',visualMaterial:'Plastic',visualColor:'#FFFFFF'}};window.monsterChanges=0;
          game1MonsterMeshAppearance.render(host,{meshParts:['body']},materials,monsterDraft,[],false,()=>monsterChanges++);
          host.querySelector('details').open=true;
          const location=document.createElement('div');location.id='fixture-location';document.body.append(location);
          window.locationDraft={panel:{appearanceMode:'material',visualMaterial:'Plastic',visualColor:'#FFFFFF'}};window.locationChanges=0;
          location.innerHTML=game1MeshAuthoring.inspectionView({meshes:[{name:'panel'}]},locationDraft,'location-mesh',{materials,atlases:[]},new Set(['panel']));
          game1MeshAuthoring.wire(location,locationDraft,()=>locationChanges++,false,{materials,atlases:[]});
        }''')
        menu=self.menu('#real-estate-material-walls')
        menu.get_by_role('button',name='Add Wood to favorites').click()
        self.assertEqual(self.page.evaluate('realEstateState.appearance.walls.visualMaterial'),'Plastic')
        self.page.keyboard.press('Escape')
        menu=self.menu('#fixture-monster [data-field="visualMaterial"]')
        self.assertEqual(self.names(menu)[0],'Wood')
        self.assertEqual(self.page.evaluate('monsterChanges'),0)
        menu.get_by_role('button',name='Wood',exact=True).click()
        self.assertEqual(self.page.evaluate('monsterDraft.body.visualMaterial'),'Wood')
        self.assertEqual(self.page.evaluate('monsterChanges'),1)
        menu=self.menu('#fixture-location [data-mesh-visual="visualMaterial"]')
        self.assertEqual(self.names(menu)[0],'Wood')
        menu.get_by_role('button',name='Remove Wood from favorites').click()
        self.assertEqual(self.page.evaluate('locationChanges'),0)
        self.assertEqual(self.page.evaluate('locationDraft.panel.visualMaterial'),'Plastic')
        menu.get_by_role('button',name='Glass',exact=True).click()
        self.assertEqual(self.page.evaluate('locationDraft.panel.visualMaterial'),'Glass')
        self.assertEqual(self.page.evaluate('locationChanges'),1)
        self.assertEqual(self.errors,[])
