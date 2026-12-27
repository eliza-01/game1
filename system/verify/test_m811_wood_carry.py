from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from urllib.parse import urlparse
import json, shutil, subprocess, sys, unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from mechanics import wood_carry as carry
from api import mechanics

class WoodCarryTests(unittest.TestCase):
    def test_profile_and_api(self):
        carry.verify(); original=carry.load()
        with TemporaryDirectory() as tmp:
            root=Path(tmp)
            for path in (carry.SOURCE,carry.OUTPUT):
                (root/path).parent.mkdir(parents=True,exist_ok=True)
                shutil.copyfile(ROOT/path,root/path)
            load,save=carry.load,carry.save
            with patch.object(carry,'load',lambda root_arg=root:load(root_arg)),patch.object(carry,'save',lambda values,expected:save(values,expected,root)):
                status,body=mechanics.route(urlparse('/api/mechanics/wood-carry-settings'))
                self.assertEqual(status,200);self.assertEqual(body['settings'],original)
                new={**original,'BackOffset':1.23,'VerticalGap':.15,'RotationZ':90}
                def write(values,expected=original):return mechanics.write('/api/mechanics/wood-carry-settings',lambda:{'settings':values,'expected':expected},{})
                self.assertEqual(write(new)[0],200);carry.verify(root)
                self.assertEqual(write(new)[0],409)
                self.assertEqual(write({**new,'BackOffset':-1},new)[0],400)
                self.assertEqual(write({**new,'HorizontalGap':True},new)[0],400)
                self.assertEqual(load(root),new)
                (root/carry.OUTPUT).write_text('stale')
                with self.assertRaisesRegex(ValueError,'stale'):carry.verify(root)
    def test_layout_lua(self):
        node=shutil.which('node')
        if node:
            subprocess.run([node,str(ROOT/'system/verify/wood_carry_runtime.mjs')],cwd=ROOT,check=True,timeout=20)
        else:
            lua=shutil.which('texlua') or shutil.which('lua')
            if not lua:self.skipTest('Luau/Node and Lua unavailable')
            subprocess.run([lua,str(ROOT/'system/verify/wood_carry_m811.lua')],cwd=ROOT,check=True,timeout=10)
    def test_authority_and_model_contract(self):
        manifest=json.loads((ROOT/'assets/manifests/location-assets.json').read_text())
        row=next(x for x in manifest['items'] if x['slug']=='firewood_02')
        self.assertEqual(row['status'],'PUBLISHED')
        self.assertIn('firewood',row['meshOptions'])
        service=(ROOT/'src/server/inventory/WoodCarryService.luau').read_text()
        self.assertIn('joint.Attachment0=pelvis',service)
        self.assertIn('part.CanCollide=false;part.CanTouch=false;part.CanQuery=false',service)
        self.assertNotIn('Heartbeat',service);self.assertNotIn('RemoteEvent',service)
        self.assertIn('CharacterAdded:Connect',service)
        self.assertIn('row.modelAssetId',service)
        inventory=(ROOT/'src/server/inventory/ItemInventoryService.luau').read_text()
        notify=inventory.split('function Service.Notify(',1)[1].split('local function apply(',1)[0]
        apply=inventory.split('local function apply(',1)[1].split('function Service.Grant(',1)[0]
        self.assertIn('pcall(Carry.SetCount',notify)
        self.assertLess(apply.index('inventory.Apply(changes, existingTransfer)'),apply.index('pcall(Service.Notify'))
        self.assertLess(apply.index('if not ok then'),apply.index('pcall(Service.Notify'))
        self.assertIn('quantity = quantity + row.quantity',inventory)
