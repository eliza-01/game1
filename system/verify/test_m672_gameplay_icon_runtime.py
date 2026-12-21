from diagnostic_payloads import require_payloads
from pathlib import Path
import sys, tempfile, shutil, json, unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.gameplay_icon_runtime import export
from services.interface_icon_catalog import GAMEPLAY_ATLAS
from services.texture_atlas_registry import AtlasRegistry
from PIL import Image

class M672(unittest.TestCase):
    def test_existing_publication_is_reused_without_upload(self):
        require_payloads(self, ROOT, ["assets/authoring/ui/interface_gameplay_01_640x512_atlas.png"])
        with tempfile.TemporaryDirectory() as t:
            root=Path(t); (root/'.control-center').mkdir()
            folder=root/'assets/authoring/ui'; shutil.copytree(ROOT/'assets/authoring/ui',folder)
            registry=AtlasRegistry(root)
            path=root/'src/client/HudIconArt.luau'
            self.assertEqual(export(registry),'')
            variant=registry.register_file(str(folder/(GAMEPLAY_ATLAS+'.png')))
            with registry.connect() as db:
                db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=? WHERE id=?',('987654321',variant['source_sha256'],variant['id']))
            self.assertEqual(export(registry),'987654321')
            old=path.read_bytes()
            self.assertIn(b'Image = "rbxassetid://987654321"',old)
            data=json.loads((folder/(GAMEPLAY_ATLAS+'.json')).read_text())
            for name,rect in data['sprites'].items():
                self.assertIn(('['+json.dumps(name)+'] = table.freeze({'+', '.join(map(str,rect['offset']+rect['size']))+'})').encode(),old)
            self.assertEqual(registry.binding('interface','gameplay')['variant_id'],variant['id'])
            self.assertEqual(export(registry),'987654321')
            self.assertEqual(old,path.read_bytes())
            Image.new('RGBA',(640,512),'red').save(folder/(GAMEPLAY_ATLAS+'.png'))
            self.assertEqual(export(registry),'')
            self.assertNotIn(b'987654321',path.read_bytes())
    def test_consumers_and_no_duplicate_art(self):
        renderer=(ROOT/'src/client/HudIcons.luau').read_text()
        art=(ROOT/'src/client/HudIconArt.luau').read_text()
        data=json.loads((ROOT/'assets/authoring/ui'/(GAMEPLAY_ATLAS+'.json')).read_text())
        for key in ('badge.sword','badge.run','badge.coins','badge.door_closed','badge.door_open','badge.lock_closed','badge.lock_open','badge.dagger','badge.bigsword','badge.bow'):
            self.assertIn(key,data['sprites']); self.assertIn('"'+key+'"',art)
        for kind in ('dagger','sword','bigsword','bow'):
            self.assertIn('slot.'+kind,data['sprites'])  # retained authoring atlas, not used by HUD
            self.assertNotIn('"slot.'+kind+'"',renderer)
            self.assertIn(f'{kind} = "badge.{kind}"',art)
        for name in ('Attack','Jump','LockClosed','LockOpen','DoorClosed','DoorOpen','dagger','sword','bigsword','bow'):
            self.assertNotRegex(art.split('art.DefaultSprites')[0],rf'\b{name}\s*=')
        for token in ('ImageRectOffset','ImageRectSize','image.Image = id','image.Active = false'):
            self.assertIn(token,renderer)
        self.assertIn('Controls.MountBadge(coin,"Coins"', (ROOT/'src/client/combat/WalletHud.luau').read_text())
        self.assertNotIn('HudIcons',(ROOT/'src/client/dev/StudioDebugIcons.luau').read_text())
