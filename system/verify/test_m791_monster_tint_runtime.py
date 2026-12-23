"""M791: export and repeat save, explicit rarity, real appearance policy with API doubles."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import test_m790_monster_tint_profiles as fixture
import test_m560_studio_monster_spawns as spawns

ROOT=Path(__file__).resolve().parents[2]
evolution=fixture.evolution

class TintRuntimeExport(unittest.TestCase):
    setUp=fixture.TintProfiles.setUp
    payload_for=fixture.TintProfiles.payload_for

    def test_repeat_save_and_projection(self):
        payload=self.payload_for(enabled=True)
        base_registry=(self.root/'src/shared/monster/MonsterRegistry.luau').read_bytes()
        for rev,hue in enumerate((30,70,-90),1):
            payload['expectedRevision']=rev-1
            payload['appearance']['atlases']['body']['parameters']['hue']=hue
            saved=evolution.save(self.store,payload)
            self.assertEqual((saved['revision'],saved['runtimeState']),(rev,'EXPORTED'))
            projected=evolution.read_runtime(self.root)['guardian']['common']
            self.assertEqual(projected['atlases']['body']['parameters']['hue'],hue)
            self.assertEqual(projected['revision'],rev)
            self.assertTrue(projected['atlases']['body']['adjusted'])
        payload['expectedRevision']=3
        self.assertEqual(evolution.save(self.store,payload)['revision'],3)
        self.assertEqual((self.root/'src/shared/monster/MonsterRegistry.luau').read_bytes(),base_registry)
        self.assertNotIn('previews',projected)
        off=evolution.set_enabled(self.store,{'variantId':'guardian_common','expectedRevision':3,'enabled':False})
        self.assertEqual(off['runtimeState'],'OFF')
        self.assertFalse(evolution.read_runtime(self.root)['guardian']['common']['enabled'])
        evolution.remove(self.store,{'variantId':'guardian_common','expectedRevision':4})
        self.assertEqual(evolution.read_runtime(self.root),{})

    def test_stale_source_not_exported_and_legacy_not_eligible(self):
        evolution.save(self.store,self.payload_for(enabled=True))
        evolution.save(self.store,self.payload)
        self.assertEqual(set(evolution.read_runtime(self.root)['guardian']),{'common'})
        with self.store.connect() as db:
            db.execute("UPDATE monster_textures SET asset_id='999',revision=revision+1")
        self.store.export()
        self.assertEqual(evolution.read_runtime(self.root),{})
        self.assertEqual(evolution.catalog(self.store)['items'][0]['runtimeState'],'REVIEW')

    def test_failed_export_recoverable_without_losing_recipe(self):
        with patch.object(evolution.game_balance,'atomic',side_effect=OSError('disk')):
            with self.assertRaisesRegex(ValueError,'Profile saved but runtime export failed'):
                evolution.save(self.store,self.payload_for(enabled=True))
        row=evolution.catalog(self.store)['items'][0]
        self.assertEqual((row['revision'],row['runtimeState']),(1,'PENDING_EXPORT'))
        self.store.export()
        self.assertEqual(evolution.catalog(self.store)['items'][0]['runtimeState'],'EXPORTED')

    def test_studio_retry_and_runtime_contract(self):
        lab=(ROOT/'system/studio-plugin/modules/StudioMonsterTintLab.luau').read_text(encoding='utf-8')
        for marker in ('Preview & save','pendingSave={profile=loadedVariant,epoch=selectionEpoch','not registry.same(values,request.values)','pendingSave=nil; commitProfile()','loadedVariant.revision=saved.revision','change any parameter to edit again','registryBusy=false','Profile operation failed:'):
            self.assertIn(marker,lab)
        self.assertIn('if not canSave() then return end',lab)
        spawn=(ROOT/'src/server/monster/MonsterSpawnerService.luau').read_text(encoding='utf-8')
        self.assertIn('not record.testOwner and not resolved.stub',spawn)
        self.assertIn('TintRuntime.Attach(model, nextVisual)',spawn)

class TintRarity(unittest.TestCase):
    setUp=spawns.StudioSpawnTests.setUp
    def test_explicit_rarity_independent_of_current_profile(self):
        import json
        self.models.rows['toad']={'slug':'toad','name_en':'Toad','status':'PUBLISHED','model_asset_id':'456'}
        self.toad['rarity']='rare'
        self.source.write_text(json.dumps(self.data),encoding='utf8')
        (self.root/'src/shared/balance/BalanceRegistry.luau').write_text(evolution.game_balance.render(self.data),encoding='utf8')
        initial=self.store.studio_apply(self.payload)['record']
        self.assertEqual(initial['rarity'],'rare')
        path=self.root/'src/server/monster/MonsterTintRegistry.luau';path.parent.mkdir(parents=True,exist_ok=True)
        projection={'schemaVersion':1,'profiles':{'toad':{'rare':{'modelAssetId':'456','enabled':False,'revision':1}}}}
        path.write_text('JSONDecode([==['+json.dumps(projection)+']==])',encoding='utf-8')
        saved=self.store.studio_apply({**self.payload,'expectedUpdatedAtUtc':initial['updatedAtUtc']})['record']
        self.assertEqual(saved['rarity'],'rare')
        self.assertNotIn('"rarity"',self.store.registry_path.read_text())
        self.assertFalse(evolution.read_runtime(self.root)['toad']['rare']['enabled'])
        self.assertEqual(self.store.studio_catalog()['records'][0]['rarity'],'rare')
        self.assertEqual(self.store._fingerprint(saved),self.store._fingerprint({**saved,'rarity':'common'}))

class NativeBoundaryDoubles(unittest.TestCase):
    def test_actual_policy_and_lod(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('standalone Lua unavailable; Studio/DEV acceptance separate')
        text=(ROOT/'src/server/monster/MonsterTintRuntime.luau').read_text(encoding='utf-8')
        text=text.replace('if appearance then appearance.ColorMapContent else mesh.TextureContent','appearance and appearance.ColorMapContent or mesh.TextureContent').replace('holderCount += 1','holderCount = holderCount + 1')
        lod=(ROOT/'src/client/actor/MnpcLodController.luau').read_text(encoding='utf-8').split('local function applyTint(record)',1)[1].split('local function createPart',1)[0]
        with tempfile.TemporaryDirectory() as d:
            runtime=Path(d)/'runtime.lua';runtime.write_text(text,encoding='utf-8')
            client=Path(d)/'lod.lua';client.write_text('return function(ReplicatedStorage)\nlocal function applyTint(record)'+lod+'\nreturn applyTint\nend',encoding='utf-8')
            result=subprocess.run([lua,str(ROOT/'system/verify/monster_tint_runtime_m791.lua'),str(runtime),str(client)],capture_output=True,text=True,timeout=10)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
