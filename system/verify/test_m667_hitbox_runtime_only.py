from pathlib import Path
import importlib.util
import json
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('hitbox_registry_m667', ROOT/'system/control-center/services/hitbox_asset_registry.py')
registry = importlib.util.module_from_spec(spec)
spec.loader.exec_module(registry)

class RuntimeOnly(unittest.TestCase):
    def test_inventory_requires_correct_kind(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            manifest = root/'assets/manifests'; manifest.mkdir(parents=True)
            (manifest/'character-archetypes.json').write_text(json.dumps({'archetypes':[{'id':'hero','status':'ASSEMBLY_READY','assembly':{'ready':True}}]}))
            (manifest/'npcs.json').write_text(json.dumps({'items':[{'slug':'guard','status':'PUBLISHED'},{'slug':'draft','status':'DRAFT'}]}))
            (manifest/'monsters.json').write_text(json.dumps({'items':[]}))
            path = root/'src/server/combat/HitboxAssetRegistry.luau'; path.parent.mkdir(parents=True)
            def row(key):
                return {**({'component':{'dependencies':[]}} if key.startswith('component|') else {}),'key':key,'signature':json.dumps([[[['mesh'],'rbxassetid://123',[0]*12,[0]*12,[]]],[],[],[],[],[[0]*12,[0]*12]]),'definition':{'broadRadius':4,'sourceVertexCount':2,'bodyBoxes':[{'kind':'mesh','recordIndex':1,'center':[0,0,0],'size':[1,2,3]}]}}
            path.write_text(registry.render({'schemaVersion':2,'entries':[row('mesh|identity:hero|head:h'),row('mesh|identity:guard|head:h')]}))
            self.assertEqual(registry.inventory(root)['missing'],['component:hero'])
            path.write_text(registry.render({'schemaVersion':2,'entries':[row('component|mesh|identity:hero|head:h'),row('mesh|identity:guard|head:h')]}))
            self.assertEqual(registry.inventory(root),{'required':2,'entries':2,'missing':[]})

    def test_no_oracle_in_game_tree(self):
        for p in (ROOT/'src').rglob('*.luau'):
            text=p.read_text('utf-8')
            for token in ('CreateEditableMeshAsync','GetVertexBones','GetVertexBoneWeights','runtime_migration','root_bounds_fallback'):
                self.assertNotIn(token,text,str(p))
        self.assertFalse((ROOT/'src/server/combat/HitboxDefinitionBuilder.luau').exists())
        self.assertFalse((ROOT/'src/server/combat/HitboxMeshGeometryCache.luau').exists())

    def test_attach_refuses_bad_geometry_before_combat_registration(self):
        text=(ROOT/'src/server/combat/EntityHitboxService.luau').read_text('utf-8')
        attach=text.split('function EntityHitboxService.Attach(',1)[1].split('function EntityHitboxService.QueryDamageablesInBox',1)[0]
        for token in ('if not definition then','if not applied then','authored definition is empty'):
            self.assertLess(attach.index(token),attach.index('index:Register('))
        self.assertIn('entity:SetAttribute("Damageable", false)',text)
        self.assertIn('EntityHitboxService.Detach(entity)',attach)
        self.assertIn('CharacterHitboxComponents.Lookup(binding)\n    else',attach)
        self.assertIn('CombatHitboxError',text)
