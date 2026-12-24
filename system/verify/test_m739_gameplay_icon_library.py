"""Upload, publication, revision-checked assignments, compiled data and read routes."""
import base64
import io
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from types import SimpleNamespace
from urllib.parse import urlsplit
from unittest.mock import patch
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import gameplay_icon_library as lib
from services.gameplay_icon_runtime import export, runtime_image_id
from services.texture_atlas_registry import AtlasRegistry
from api.read_world import route as read
from api.write_world import route as write
from opencloud_assets import UploadResult

NAME='interface_test_02_128x64_atlas'

class M739(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory();self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.folder=self.root/'assets/authoring/ui';self.folder.mkdir(parents=True)
        (self.root/'.control-center').mkdir()
        for name in ('hud_icon_glyphs.luau',lib.GAMEPLAY_ATLAS+'.json'):
            shutil.copy2(ROOT/'assets/authoring/ui'/name,self.folder/name)
        self.atlas = lib.read_map(self.root, lib.GAMEPLAY_ATLAS)
        Image.new('RGBA',(self.atlas['width'],self.atlas['height']),(255,255,255,128)).save(self.folder/(lib.GAMEPLAY_ATLAS+'.png'))
        self.registry=AtlasRegistry(self.root)
        variant=self.registry.register_file(str(self.folder/(lib.GAMEPLAY_ATLAS+'.png')))
        with self.registry.connect() as db:
            db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=?,moderation_state=? WHERE id=?',('12345',variant['source_sha256'],'Approved',variant['id']))
        export(self.registry)
        self.target=self.root/'src/client/HudIconArt.luau'
        self.deps={name:None for name in ('deco_layouts','locations','monster_spawns','npc_place_spawn','npc_register_spawn','npc_spawns','options_store','request_active_studio_save','run_timeline_editor_bridge','sync_monster_to_studio','timelines')}
        self.deps.update(location_assets=SimpleNamespace(atlases=self.registry,export=lambda:None),real_estate=SimpleNamespace(export=lambda:None),publication_credentials=lambda _: {'apiKey':'fake','creatorType':'User','creatorId':'1'})

    def upload(self,**kwargs):
        png=Image.new('RGBA',(128,64));ImageDraw.Draw(png).rectangle((5,5,55,55),fill=(255,255,255,255))
        buf=io.BytesIO();png.save(buf,format='PNG')
        payload={'filename':NAME+'.png','cell':64,'png':base64.b64encode(buf.getvalue()).decode(),**kwargs}
        return write('/api/interface-icons/import',lambda:payload,self.deps)

    def get(self):
        status,value=read(urlsplit('/api/interface-icons/library'),self.deps,None);self.assertEqual(status,200,value);return value

    def publish(self):
        status,result=read(urlsplit('/api/interface-icons/gameplay?atlas='+NAME),self.deps,None);self.assertEqual(status,200,result)
        plan=result['review']
        with patch('services.texture_atlas_registry.create_image_asset',return_value='operations/example') as upload, patch('services.texture_atlas_registry.wait_for_operation',return_value=UploadResult('operations/example','98765','1','Approved')):
            status,result=write('/api/texture-atlases/publish-reviewed',lambda:{'sourcePath':plan['sourcePath'],'sha256':plan['sha256'],'expectedVariantId':0,'expectedPublishedId':'','approveReplacement':False},self.deps)
            self.assertEqual(status,200,result);self.assertEqual(result['exportWarnings'],[]);upload.assert_called_once()
        return result

    def save(self, assignments, revision=None):
        return write('/api/interface-icons/assignments',lambda:{'assignments':assignments,'revision':revision or self.get()['revision']},self.deps)

    def test_import_slices_and_rejects_bad_inputs(self):
        status,data=self.upload();self.assertEqual(status,200,data)
        self.assertEqual(data['atlases'][1]['atlas']['sprites'],{'r01.c01':{'offset':[0,0],'size':[64,64]}})
        self.assertIsNone(data['atlases'][1]['publication'])
        self.assertEqual(self.upload()[0],200)
        for args in ({'filename':'../bad.png'},{'filename':'interface_test_02_64x64_atlas.png'},{'cell':17},{'png':'not base64'},{'cell':128}):
            self.assertEqual(self.upload(**args)[0],400,args)
        self.assertEqual(self.upload(cell=32)[0],400) # no overwrite even with different grid

    def test_publication_assignment_and_reset(self):
        self.assertEqual(self.upload()[0],200)
        ref={'atlas':NAME,'sprite':'r01.c01'}
        old=self.target.read_bytes()
        self.assertEqual(self.save({'Attack':ref})[0],400)
        self.assertEqual(old,self.target.read_bytes())
        self.publish()
        before=self.get()['revision']
        self.assertEqual(self.save({'Attack':ref,'Skill1':ref,'Jump':{'atlas':lib.GAMEPLAY_ATLAS,'sprite':'badge.coins'}})[0],200)
        text=self.target.read_text();self.assertIn('["Attack"] = table.freeze({Image = "rbxassetid://98765", Rect = table.freeze({0, 0, 64, 64})})',text)
        coin = self.atlas['sprites']['badge.coins']
        rect = ', '.join(map(str, coin['offset'] + coin['size']))
        self.assertIn(f'["Jump"] = table.freeze({{Image = "rbxassetid://12345", Rect = table.freeze({{{rect}}})}})',text)
        self.assertIn('["Skill1"]',text);self.assertEqual(runtime_image_id(self.root),'12345')
        self.assertEqual(self.registry.binding('interface','gameplay:'+NAME)['published_id'],'98765')
        self.assertEqual(self.save({},before)[0],400)
        self.assertEqual(self.save({'Attack':{'atlas':NAME,'sprite':'empty'}})[0],400)
        self.assertEqual(self.save({'unknown':ref})[0],400)
        self.assertEqual(self.save({})[0],200)
        self.assertEqual(old,self.target.read_bytes());self.assertIsNone(self.registry.binding('interface','gameplay:'+NAME))

    def test_stale_runtime_refused_after_assignment_or_changed_image(self):
        self.assertEqual(self.upload()[0],200);self.publish()
        ref={'atlas':NAME,'sprite':'r01.c01'}
        self.assertEqual(self.save({'Attack':ref})[0],200)
        (self.folder/lib.CONFIG).write_text('{}')
        with self.assertRaises(ValueError):runtime_image_id(self.root)
        (self.folder/lib.CONFIG).write_text(json.dumps({'Attack':ref}))
        Image.new('RGBA',(128,64),'red').save(self.folder/(NAME+'.png'))
        with self.assertRaises(ValueError):runtime_image_id(self.root)

    def test_jewelry_slots_are_assignable_without_prebound_art(self):
        overview=self.get()
        keys=next(g['keys'] for g in overview['controlGroups'] if g['id']=='equipment')
        self.assertIn('GearAmulet',keys); self.assertIn('GearRing',keys)
        for key in ('GearAmulet','GearRing'):
            self.assertIsNone(overview['defaults'][key]); self.assertNotIn(key,overview['assignments'])
        src=self.target.read_text('utf-8')
        self.assertIn('GearAmulet = {',src); self.assertIn('GearRing = {',src)
        self.assertNotIn('["GearAmulet"] = table.freeze',src)
        refs={'GearAmulet':{'atlas':lib.GAMEPLAY_ATLAS,'sprite':'slot.hair_accessory'},
              'GearRing':{'atlas':lib.GAMEPLAY_ATLAS,'sprite':'slot.gloves'}}
        with patch('services.texture_atlas_registry.create_image_asset') as upload:
            self.assertEqual(self.save(refs)[0],200)
            upload.assert_not_called()
        for key,value in refs.items():
            self.assertEqual(self.get()['assignments'][key],value)
            self.assertIn('["'+key+'"] = table.freeze',self.target.read_text('utf-8'))
        self.assertEqual(runtime_image_id(self.root),'12345')

    def test_same_atlas_remap_does_not_publish(self):
        with patch('services.texture_atlas_registry.create_image_asset') as upload:
            self.assertEqual(self.save({'Attack':{'atlas':lib.GAMEPLAY_ATLAS,'sprite':'badge.bow'}})[0],200)
            upload.assert_not_called()
        self.assertEqual(runtime_image_id(self.root),'12345')
        self.assertEqual(self.get()['assignments']['Attack']['sprite'],'badge.bow')

    def test_adventure_atlas_source_pixels_and_publish_assign_roundtrip(self):
        name='interface_adventure_01_768x512_atlas'
        for ext in ('.png','.json'):
            shutil.copyfile(ROOT/'assets/authoring/ui'/(name+ext),self.folder/(name+ext))
        source=self.get()
        atlas=next(a for a in source['atlases'] if a['name']==name)
        self.assertIsNone(atlas['publication'])
        data=atlas['atlas']
        self.assertEqual((data['width'],data['height'],data['cell']),(768,512,128))
        self.assertEqual(len(data['sprites']),22)
        refs={k:{'atlas':name,'sprite':v} for k,v in data['recommendedBindings'].items()}
        self.assertEqual(refs['skill.house_teleport']['sprite'],'skill.house_teleport')
        self.assertNotEqual(refs['skill.town_teleport'],refs['skill.house_teleport'])
        self.assertNotIn('Attack',refs)  # Only the existing automatic button changes.
        self.assertEqual(refs['WeaponShop']['sprite'],'shop.weapons')
        self.assertEqual(self.save(refs)[0],400)
        packed_map=lib.read_map(self.root,name)
        self.assertEqual(packed_map['sprites']['item.gold'],{'offset':[0,0],'size':[128,128]})
        expected_crop={'offset':[27,30],'size':[73,73]}
        self.assertEqual(data['sprites'],{**packed_map['sprites'],'item.gold':expected_crop})
        png_path=self.folder/(name+'.png')
        png_before=png_path.read_bytes()
        with Image.open(png_path) as packed:
            for sprite,rect in packed_map['sprites'].items():
                x,y=rect['offset'];w,h=rect['size']
                with Image.open(ROOT/'assets/icons/atlas4'/(sprite+'_01.png')) as icon:
                    self.assertEqual(packed.crop((x,y,x+w,y+h)).tobytes(),icon.tobytes(),sprite)
            alpha=packed.getchannel('A').crop((0,0,128,128))
            crop_alpha=alpha.crop((27,30,100,103))
            self.assertEqual(sum(alpha.histogram()[2:]),sum(crop_alpha.histogram()[2:]))
            self.assertEqual(crop_alpha.point(lambda v: 255 if v>5 else 0).getbbox(),(3,2,70,71))
        status,result=read(urlsplit('/api/interface-icons/gameplay?atlas='+name),self.deps,None)
        self.assertEqual(status,200,result)
        self.assertEqual(result['atlas']['sprites']['item.gold'],expected_crop)
        plan=result['review']
        with patch('services.texture_atlas_registry.create_image_asset',return_value='operations/example'), patch('services.texture_atlas_registry.wait_for_operation',return_value=UploadResult('operations/example','98765','1','Approved')):
            status,result=write('/api/texture-atlases/publish-reviewed',lambda:dict(sourcePath=plan['sourcePath'],sha256=plan['sha256'],expectedVariantId=0,expectedPublishedId='',approveReplacement=False),self.deps)
            self.assertEqual(status,200,result)
        with patch('services.texture_atlas_registry.create_image_asset') as upload:
            self.assertEqual(self.save(refs)[0],200)
            upload.assert_not_called()
        text=self.target.read_text('utf-8')
        for key in refs:
            self.assertIn(f'["{key}"] = table.freeze({{Image = "rbxassetid://98765"',text)
        self.assertIn('["Coins"] = table.freeze({Image = "rbxassetid://98765", Rect = table.freeze({27, 30, 73, 73})})',text)
        self.assertEqual(png_path.read_bytes(),png_before)
        self.assertEqual(self.registry.binding('interface','gameplay:'+name)['published_id'],'98765')
        self.assertEqual(runtime_image_id(self.root),'12345')

    def test_display_crop_is_validated_relative_to_its_own_cell(self):
        self.assertEqual(self.upload()[0],200)
        file=self.folder/(NAME+'.json')
        source=json.loads(file.read_text())
        # A non-origin cell proves runtime extraction adds the packed offset.
        source['sprites']['sample']={'offset':[64,0],'size':[64,64]}
        source['presentationCrops']={'sample':{'offset':[4,6],'size':[54,54]}}
        file.write_text(json.dumps(source))
        self.assertEqual(lib.read_map(self.root,NAME)['sprites']['sample']['offset'],[64,0])
        self.assertEqual(lib.read_map(self.root,NAME,presentation=True)['sprites']['sample'],
                         {'offset':[68,6],'size':[54,54]})
        for crops in (
            {'missing':{'offset':[0,0],'size':[20,20]}},
            {'sample':{'offset':[-1,0],'size':[20,20]}},
            {'sample':{'offset':[50,0],'size':[20,20]}},
            {'sample':{'offset':[0,0],'size':[20,21]}},
            {'sample':{'offset':[0,0],'size':[0,0]}},
            {'sample':{'offset':['0',0],'size':[20,20]}},
        ):
            source['presentationCrops']=crops
            file.write_text(json.dumps(source))
            with self.assertRaises(ValueError,msg=str(crops)):
                lib.read_map(self.root,NAME,presentation=True)

    def test_local_white_settings_mask_keeps_exact_alpha_of_current_atlas_art(self):
        atlas=ROOT/'assets/authoring/ui/interface_adventure_01_768x512_atlas.png'
        rect=json.loads(atlas.with_suffix('.json').read_text('utf-8'))['sprites']['button.settings']
        x,y=rect['offset'];w,h=rect['size']
        with Image.open(atlas) as image, Image.open(ROOT/'assets/icons/atlas4/button.settings_white_01.png') as mask:
            sprite=image.crop((x,y,x+w,y+h))
            self.assertEqual((mask.format,mask.mode,mask.size),('PNG','RGBA',(128,128)))
            self.assertEqual(mask.getchannel('A').tobytes(),sprite.getchannel('A').tobytes())
            self.assertEqual(mask.getextrema()[:3],((255,255),(255,255),(255,255)))

    def test_browser_editor(self):
        import shutil as sh
        chromium=sh.which('chromium') or sh.which('chromium-browser') or sh.which('google-chrome')
        try: from playwright.sync_api import sync_playwright
        except ImportError: self.skipTest('Playwright unavailable')
        if not chromium: self.skipTest('Chromium unavailable')
        static=ROOT/'system/control-center/static'
        html=(static/'index.html').read_text(encoding='utf-8')
        section=html.split('<div id="interface-view" hidden>',1)[1].split('</section>',1)[0]+'</section>'
        # Only the existing Interface component; use the actual API handlers and UI scripts.
        css=(static/'asset-manager.css').read_text(encoding='utf-8')+(static/'interface-icons.css').read_text(encoding='utf-8')
        js=(static/'interface-icons.js').read_text(encoding='utf-8')
        html='<html><head><style>'+css+'</style></head><body>'+section+'<div id="interface-monsters-panel" hidden></div><div id="interface-buffs-panel" hidden></div><script>window.request=async(url,options)=>{const [status,d]=await fixtureRequest(url,options?.method||"GET",options?.body||"{}");if(status>=400)throw Error(d.error);return d;};</script><script>'+js+'</script></body></html>'
        png=Image.new('RGBA',(128,64));ImageDraw.Draw(png).rectangle((5,5,55,55),fill=(255,255,255,255)); buf=io.BytesIO();png.save(buf,format='PNG')
        errors=[]
        with sync_playwright() as pw:
            browser=pw.chromium.launch(executable_path=chromium,headless=True,args=['--no-sandbox'])
            page=browser.new_page(viewport={'width':1200,'height':900})
            page.on('pageerror',lambda error:errors.append(str(error)))
            def serve(url,method,body):
                parsed=urlsplit(url)
                if method=='GET':return read(parsed,self.deps,None)
                with patch('services.texture_atlas_registry.create_image_asset',return_value='operations/example'), patch('services.texture_atlas_registry.wait_for_operation',return_value=UploadResult('operations/example','98765','1','Approved')):
                    return write(parsed.path,lambda:json.loads(body),self.deps)
            page.expose_function('fixtureRequest',serve);page.set_default_timeout(6000);page.set_content(html)
            page.locator('#gameplay-atlas-tiles button').first.wait_for()
            page.get_by_role('button',name='badge.bow',exact=True).click()
            self.assertIn('1 unsaved',page.locator('#gameplay-atlas-dirty').inner_text())
            page.locator('#gameplay-atlas-control-search').fill('jump')
            page.locator('#gameplay-atlas-controls button').click()
            page.get_by_role('button',name='badge.coins',exact=True).click()
            self.assertIn('2 unsaved',page.locator('#gameplay-atlas-dirty').inner_text())
            page.locator('#gameplay-atlas-save').click();page.wait_for_function("document.querySelector('#gameplay-atlas-dirty').textContent==='All changes saved'")
            self.assertEqual(self.get()['assignments']['Attack']['sprite'],'badge.bow')
            self.assertEqual(self.get()['assignments']['Jump']['sprite'],'badge.coins')
            page.get_by_text('+ Import new atlas',exact=True).click()
            page.locator('#gameplay-atlas-file').set_input_files({'name':NAME+'.png','mimeType':'image/png','buffer':buf.getvalue()})
            page.locator('#gameplay-atlas-cell').select_option('64');page.locator('#gameplay-atlas-import').click()
            page.wait_for_function(f"document.querySelector('#gameplay-atlas-library').value==='{NAME}' && !document.querySelector('#gameplay-atlas-publish').disabled")
            self.assertTrue(page.get_by_role('button',name='r01.c01',exact=True).is_disabled())
            page.locator('#gameplay-atlas-publish').click()
            page.wait_for_function("!document.querySelector('#gameplay-atlas-tiles button').disabled")
            page.get_by_role('button',name='r01.c01',exact=True).click();page.locator('#gameplay-atlas-save').click()
            page.wait_for_function("document.querySelector('#gameplay-atlas-dirty').textContent==='All changes saved'")
            self.assertEqual(self.get()['assignments']['Jump'],{'atlas':NAME,'sprite':'r01.c01'})
            page.locator('#gameplay-atlas-reset').click();page.locator('#gameplay-atlas-discard').click()
            page.wait_for_function("document.querySelector('#gameplay-atlas-dirty').textContent==='All changes saved'")
            self.assertIn('r01.c01',page.locator('#gameplay-atlas-selection').inner_text())
            page.locator('#gameplay-atlas-reset').click();page.locator('#gameplay-atlas-save').click()
            page.wait_for_function("document.querySelector('#gameplay-atlas-dirty').textContent==='All changes saved'")
            self.assertNotIn('Jump',self.get()['assignments'])
            self.assertEqual(errors,[])
            browser.close()

if __name__=='__main__':unittest.main()
