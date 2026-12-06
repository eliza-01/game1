from copy import deepcopy
import hashlib
import json
from pathlib import Path
import unittest
from test_m760_evolution_drafts import EvolutionDrafts as Fixture

ROOT = Path(__file__).resolve().parents[2]
PLUGIN = ROOT / 'system/studio-plugin'
PARAMETERS = dict(hue=-120,sat=1.3,val=1.1,bright=0,exposure=0,contrast=1,gamma=1,
                  red=1,green=1,blue=1,black=0,white=1,opacity=1,gray=False,sepia=False,
                  invert=False,poster=0,threshold=-1)

class TintLabM761(unittest.TestCase):
    def test_exact_v4_transform_body_preserved(self):
        manifest = json.loads((PLUGIN/'plugin.project.json').read_text())['tree']['modules']
        processor = (PLUGIN/manifest['StudioTintAtlasProcessor']['$path']).read_text()
        body = processor[processor.index('    local im,size,data=entry.im'):processor.index('return pixelTransform')]
        self.assertEqual(hashlib.sha256(body.encode()).hexdigest(), '954b9c5a9880d6926bc22729e858a56fec115a1c00656663ebd6f878bd4f02cf')
        preview = (PLUGIN/'modules/StudioMonsterTintLab.luau').read_text()
        self.assertIn('pixelTransform(entry,p,abortIfNeeded)', preview)
        self.assertNotIn('local function pixelTransform', preview)

    def test_packaging_and_local_migration(self):
        manifest = json.loads((PLUGIN/'plugin.project.json').read_text())['tree']['modules']
        for name in ('StudioMonsterTintLab','StudioTintAtlasProcessor','StudioMonsterEvolutionRegistration'):
            self.assertTrue((PLUGIN/manifest[name]['$path']).is_file())
        bridge = (PLUGIN/'Game1Bridge.server.luau').read_text()
        self.assertIn('require(script.Parent.modules.StudioMonsterTintLab)', bridge)
        installer = (PLUGIN/'install.ps1').read_text()
        self.assertIn('Get-FileHash -LiteralPath $LegacyTint', installer)
        self.assertIn('Move-Item -LiteralPath $LegacyTint -Destination $TintArchive', installer)
        self.assertLess(installer.index('if($GeneratedHash-ne') if 'if($GeneratedHash-ne' in installer else installer.index('if($GeneratedHash -ne'), installer.index('Move-Item -LiteralPath $LegacyTint'))
        self.assertNotIn('Remove-Item -LiteralPath $LegacyTint', installer)

    def test_registration_guard_contract(self):
        text = (PLUGIN/'modules/StudioMonsterEvolutionRegistration.luau').read_text()
        for marker in ('Game1MonsterRig','Game1ModelAssetId','expectedRevision=snapshot.revision',
                       'baseRevision=snapshot.base.baseRevision','observed[id]','same(values,rendered)',
                       'X-Control-Token','/api/monster-evolution','tint-lab-v4-exact'):
            self.assertIn(marker,text)
        self.assertNotIn('CreateAssetAsync',text)
        preview = (PLUGIN/'modules/StudioMonsterTintLab.luau').read_text()
        self.assertIn('lastRenderParams = p',preview)
        self.assertIn('selectionEpoch += 1',preview)
        self.assertIn('lastRenderParams and not atlasDirty and not atlasScheduled',preview)

class RecipeTests(Fixture):
    # The inherited M760 suite is also run against the exact-recipe extension.
    def exact(self):
        payload=deepcopy(self.payload)
        payload['appearance']['processorVersion']='tint-lab-v4-exact'
        payload['appearance']['atlases']['body']['parameters']=dict(PARAMETERS)
        return payload

    def test_exact_roundtrip(self):
        from services import monster_evolution as evolution
        self.assertEqual(evolution.catalog(self.store)['bases'][0]['modelAssetId'],'123')
        saved=evolution.save(self.store,self.exact())
        self.assertEqual(saved['appearance']['atlases']['body']['parameters'],PARAMETERS)
        self.assertFalse(saved['runtimeReady'])
        self.assertEqual(saved['base'],self.store.get('guardian'))

    def test_reject_invalid_exact_recipes(self):
        from services import monster_evolution as evolution
        for key,value in [('gamma',0),('hue',181),('gray',1),('poster',2.5),('white',0),('opacity',1.1),('sat',True),('unknown',1)]:
            payload=self.exact(); payload['appearance']['atlases']['body']['parameters'][key]=value
            with self.subTest(key=key),self.assertRaises(ValueError):
                evolution.save(self.store,payload)
        payload=self.exact(); del payload['appearance']['atlases']['body']['parameters']['red']
        with self.assertRaises(ValueError): evolution.save(self.store,payload)
        payload=self.exact(); payload['appearance']['atlases']['body']['parameters']['black']=.9; payload['appearance']['atlases']['body']['parameters']['white']=.8
        with self.assertRaises(ValueError): evolution.save(self.store,payload)
        self.assertEqual(evolution.catalog(self.store)['items'],[])
