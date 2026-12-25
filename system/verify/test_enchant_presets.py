"""Contract tests for named upgrade presets, isolated from the real catalog."""
import copy
import shutil
import sys
import tempfile
import unittest
import uuid
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"system/control-center"))
from mechanics import enchant

class EnchantPresetsTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        for file in (enchant.SCHEMA,enchant.SOURCE,enchant.SCHEMA_OUTPUT,enchant.OUTPUT):
            (self.root/file).parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(ROOT/file,self.root/file)
        self.catalog=enchant.load(self.root)
        self.base=copy.deepcopy(self.catalog["presets"][0]["settings"])

    def test_create_update_delete_and_original_preserved(self):
        r=enchant.mutate(dict(action="save",name="Fixture red",settings=dict(self.base,flameColor="#ff3322",flamePalette=["#ff3322"]),expectedRevision=self.catalog["revision"]),self.root)
        id=r["savedId"]
        self.assertEqual(self.base,enchant.load(self.root)["presets"][0]["settings"])
        r=enchant.mutate(dict(action="save",id=id,name="Fixture edited",settings=dict(self.base,particleSize=160,glowSpeed=-.4,particleSpeed=100,particleSpeedAuto=False,flameBlink=True,flameBlinkHz=2.5),expectedRevision=r["catalog"]["revision"]),self.root)
        self.assertEqual(160,r["catalog"]["presets"][-1]["settings"]["particleSize"])
        self.assertEqual(-.4,r["catalog"]["presets"][-1]["settings"]["glowSpeed"])
        self.assertEqual(100,r["catalog"]["presets"][-1]["settings"]["particleSpeed"])
        self.assertFalse(r["catalog"]["presets"][-1]["settings"]["particleSpeedAuto"])
        self.assertTrue(r["catalog"]["presets"][-1]["settings"]["flameBlink"])
        self.assertEqual(2.5,r["catalog"]["presets"][-1]["settings"]["flameBlinkHz"])
        r=enchant.mutate(dict(action="delete",id=id,expectedRevision=r["catalog"]["revision"]),self.root)
        self.assertEqual(len(self.catalog["presets"]),len(r["catalog"]["presets"]))
        enchant.verify(self.root)

    def test_nonce_and_revision(self):
        payload=dict(action="save",nonce=str(uuid.uuid4()),name="Fixture",settings=self.base,expectedRevision=self.catalog["revision"])
        first=enchant.mutate(payload,self.root)
        self.assertEqual(first,enchant.mutate(payload,self.root))
        self.assertEqual(self.catalog["revision"]+1,enchant.load(self.root)["revision"])
        with self.assertRaisesRegex(ValueError,"nonce already used"):
            enchant.mutate(dict(payload,name="Different"),self.root)
        with self.assertRaisesRegex(ValueError,"changed elsewhere"):
            enchant.mutate(dict(payload,nonce=str(uuid.uuid4()),name="Different new draft"),self.root)

    def test_lost_receipt_retry_does_not_duplicate_or_overwrite(self):
        old=self.catalog["revision"]
        payload=dict(action="save",name="Receipt probe",settings=self.base,expectedRevision=old)
        first=enchant.mutate(payload,self.root)
        retry=enchant.mutate(dict(payload,nonce=str(uuid.uuid4())),self.root)
        self.assertEqual(first["savedId"],retry["savedId"])
        self.assertEqual(first["catalog"]["revision"],retry["catalog"]["revision"])
        same=enchant.mutate(dict(payload,id=first["savedId"]),self.root)
        self.assertEqual(first["catalog"],same["catalog"])
        with self.assertRaisesRegex(ValueError,"changed elsewhere"):
            enchant.mutate(dict(payload,id=first["savedId"],settings=dict(self.base,glowSpeed=.2)),self.root)
        self.assertEqual(first["catalog"],enchant.load(self.root))
        enchant.verify(self.root)

    def test_weapon_assignments_and_chance(self):
        manifest=self.root/'assets/manifests/items.json'
        manifest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(ROOT/'assets/manifests/items.json',manifest)
        preset=self.catalog['presets'][0]['id']
        original=copy.deepcopy(self.catalog['upgrade']['bindings'])
        slug=next(row['slug'] for row in __import__('json').loads(manifest.read_text(encoding='utf-8'))['items']
                  if row['kind']=='weapon' and row['slug'] not in original)
        r=enchant.mutate(dict(action='assign',weaponSlug=slug,rank=2,presetId=preset,expectedRevision=self.catalog['revision']),self.root)
        self.assertEqual(dict(original,**{slug:{'2':preset}}),r['catalog']['upgrade']['bindings'])
        with self.assertRaisesRegex(ValueError,'assigned'):
            enchant.mutate(dict(action='delete',id=preset,expectedRevision=r['catalog']['revision']),self.root)
        with self.assertRaisesRegex(ValueError,'Weapon not registered'):
            enchant.mutate(dict(action='assign',weaponSlug='wood',rank=2,presetId=preset,expectedRevision=r['catalog']['revision']),self.root)
        chances=list(self.catalog['upgrade']['successByRank']);chances[2]=41.5
        r=enchant.mutate(dict(action='settings',successByRank=chances,failureRank=3,expectedRevision=r['catalog']['revision']),self.root)
        self.assertEqual(chances,r['catalog']['upgrade']['successByRank'])
        self.assertEqual(3,r['catalog']['upgrade']['failureRank'])
        with self.assertRaises(ValueError):
            enchant.mutate(dict(action='settings',successByRank=chances[:-1],failureRank=2,expectedRevision=r['catalog']['revision']),self.root)
        with self.assertRaises(ValueError):
            enchant.mutate(dict(action='settings',successByRank=chances,failureRank=21,expectedRevision=r['catalog']['revision']),self.root)
        r=enchant.mutate(dict(action='assign',weaponSlug=slug,rank=2,presetId=None,expectedRevision=r['catalog']['revision']),self.root)
        self.assertEqual(original,r['catalog']['upgrade']['bindings'])
        enchant.verify(self.root)

    def test_result_presentation(self):
        expected=self.catalog["presentation"]
        self.assertTrue(.2 <= expected["blinkSeconds"] <= 3)
        changed=dict(expected,progressSeconds=2.3,smokeSeconds=1.5,lightMinRank=9)
        r=enchant.mutate(dict(action="visual_settings",presentation=changed,expectedRevision=self.catalog["revision"]),self.root)
        self.assertEqual(changed,r["catalog"]["presentation"])
        self.assertEqual(self.catalog["presets"],r["catalog"]["presets"])
        self.assertEqual(self.catalog["upgrade"],r["catalog"]["upgrade"])
        with self.assertRaises(ValueError):
            enchant.mutate(dict(action="visual_settings",presentation=dict(changed,smokeParticles=100),expectedRevision=r["catalog"]["revision"]),self.root)
        with self.assertRaises(ValueError):
            enchant.mutate(dict(action="visual_settings",presentation=dict(changed,lightMinRank=0),expectedRevision=r["catalog"]["revision"]),self.root)
        enchant.verify(self.root)

    def test_light_preset(self):
        changed=dict(self.base,light=True,lightColorAuto=False,lightColor="#abcdef",lightBrightness=2.6,lightRange=12)
        r=enchant.mutate(dict(action="save",name="Fixture light",settings=changed,expectedRevision=self.catalog["revision"]),self.root)
        self.assertEqual(changed,r["catalog"]["presets"][-1]["settings"])
        enchant.verify(self.root)

    def test_spiral_optional_roundtrip_and_validation(self):
        import json
        contract=enchant.schema(self.root)
        defaults={key:value for key,value in contract["defaults"].items() if key.startswith("spiral")}
        self.assertFalse(defaults["spiral"])
        self.assertTrue(defaults["spiralColorAuto"])
        # Exercise legacy source load independent of the current production rows.
        previous=copy.deepcopy(self.catalog)
        for row in previous["presets"]:
            for key in defaults:
                row["settings"].pop(key,None)
        (self.root/enchant.SOURCE).write_text(json.dumps(previous),encoding="utf-8")
        migrated=enchant.load(self.root)
        self.assertEqual(self.catalog,migrated)
        changed=dict(self.base,spiral=True,spiralCount=8,spiralRadius=1.2,spiralTurns=3.25,
                     spiralSpeed=2.5,spiralSize=.3,spiralColorAuto=False,spiralColor="#aabbcc")
        r=enchant.mutate(dict(action="save",name="Fixture spiral",settings=changed,
                              expectedRevision=migrated["revision"]),self.root)
        self.assertEqual(changed,r["catalog"]["presets"][-1]["settings"])
        self.assertEqual(migrated["presets"],r["catalog"]["presets"][:-1])
        self.assertEqual(migrated["categories"],r["catalog"]["categories"])
        self.assertEqual(migrated["upgrade"],r["catalog"]["upgrade"])
        self.assertEqual(r["catalog"],enchant.load(self.root))
        for key,value in (("spiralCount",0),("spiralCount",9),("spiralCount",2.5),("spiralCount",True),
                          ("spiralRadius",2.1),("spiralTurns",7),("spiralSpeed",0),("spiralSize",.01),
                          ("spiral",1),("spiralColorAuto",1),("spiralColor","red")):
            with self.assertRaises(ValueError):
                enchant.mutate(dict(action="save",name="Invalid spiral",settings=dict(changed,**{key:value}),
                                    expectedRevision=r["catalog"]["revision"]),self.root)
        partial=dict(changed);partial.pop("spiralCount")
        with self.assertRaisesRegex(ValueError,"Complete"):
            enchant.mutate(dict(action="save",name="Missing count",settings=partial,
                                expectedRevision=r["catalog"]["revision"]),self.root)
        self.assertEqual(r["catalog"],enchant.load(self.root))
        enchant.verify(self.root)

    def test_pivot_rotation_preset_roundtrip(self):
        self.assertTrue(all(enchant.schema(self.root)['defaults'][key]==0 for key in ('rotationX','rotationY','rotationZ')))
        changed=dict(self.base,rotationX=2,rotationY=-34,rotationZ=180)
        r=enchant.mutate(dict(action="save",name="Fixture tilt",settings=changed,expectedRevision=self.catalog["revision"]),self.root)
        self.assertEqual(changed,r['catalog']['presets'][-1]['settings'])
        self.assertEqual(self.catalog['presets'],r['catalog']['presets'][:-1])
        self.assertEqual(r['catalog'],enchant.load(self.root))
        for invalid in (181,-181,float('nan'),True):
            with self.assertRaises(ValueError):
                enchant.mutate(dict(action='save',name='Invalid tilt',settings=dict(changed,rotationX=invalid),expectedRevision=r['catalog']['revision']),self.root)
        enchant.verify(self.root)

    def test_category_crud_move_cas_and_delete_preserves_presets(self):
        start=self.catalog
        create=enchant.mutate(dict(action="category_create",name="Blue flames",expectedRevision=start["revision"]),self.root)
        cid=create["savedCategoryId"]
        self.assertEqual(start["presets"],create["catalog"]["presets"])
        self.assertEqual(start["upgrade"],create["catalog"]["upgrade"])
        with self.assertRaisesRegex(ValueError,"changed elsewhere"):
            enchant.mutate(dict(action="category_create",name="Stale",expectedRevision=start["revision"]),self.root)
        with self.assertRaisesRegex(ValueError,"already exists"):
            enchant.mutate(dict(action="category_create",name="BLUE FLAMES",expectedRevision=create["catalog"]["revision"]),self.root)
        preset=start["presets"][0]
        moved=enchant.mutate(dict(action="save",id=preset["id"],name=preset["name"],settings=preset["settings"],categoryId=cid,expectedRevision=create["catalog"]["revision"]),self.root)
        self.assertEqual(dict(preset,categoryId=cid),moved["catalog"]["presets"][0])
        self.assertEqual(start["upgrade"],moved["catalog"]["upgrade"])
        renamed=enchant.mutate(dict(action="category_rename",name="Ice",categoryId=cid,expectedRevision=moved["catalog"]["revision"]),self.root)
        self.assertEqual(renamed["catalog"]["presets"],moved["catalog"]["presets"])
        self.assertIn(dict(id=cid,name="Ice"),renamed["catalog"]["categories"])
        with self.assertRaisesRegex(ValueError,"category not found"):
            enchant.mutate(dict(action="save",id=preset["id"],name=preset["name"],settings=preset["settings"],categoryId="fxcat_wrong",expectedRevision=renamed["catalog"]["revision"]),self.root)
        removed=enchant.mutate(dict(action="category_delete",categoryId=cid,expectedRevision=renamed["catalog"]["revision"]),self.root)
        self.assertEqual(dict(preset,categoryId=None),removed["catalog"]["presets"][0])
        self.assertEqual(start["presets"][1:],removed["catalog"]["presets"][1:])
        self.assertEqual(start["upgrade"],removed["catalog"]["upgrade"])
        self.assertEqual(start["categories"],removed["catalog"]["categories"])
        enchant.verify(self.root)

    def test_catalog_supports_over_100_presets_and_new_uncategorized(self):
        import json
        current=enchant.load(self.root)
        current["presets"]=[dict(id=f"enchant_{i:04d}",name=f"Preset {i}",settings=self.base,categoryId=None) for i in range(110)]
        current["upgrade"]["bindings"]={}
        (self.root/enchant.SOURCE).write_text(json.dumps(current),encoding="utf-8")
        enchant.export(self.root)
        r=enchant.mutate(dict(action="save",name="Preset 110",settings=self.base,expectedRevision=current["revision"]),self.root)
        self.assertEqual(111,len(r["catalog"]["presets"]))
        self.assertIsNone(r["catalog"]["presets"][-1]["categoryId"])
        enchant.verify(self.root)

    def test_extended_blade_and_glow_length_limits(self):
        changed=dict(self.base,length=300,glowLength=250)
        r=enchant.mutate(dict(action="save",name="Fixture extended blade",settings=changed,expectedRevision=self.catalog["revision"]),self.root)
        self.assertEqual(changed,r["catalog"]["presets"][-1]["settings"])
        self.assertEqual(r["catalog"],enchant.load(self.root))
        self.assertEqual(self.catalog["presets"],r["catalog"]["presets"][:-1])
        for key in ("length","glowLength"):
            for invalid in (0,-5,300.01):
                with self.assertRaises(ValueError):
                    enchant.mutate(dict(action="save",name="Invalid length",settings=dict(changed,**{key:invalid}),expectedRevision=r["catalog"]["revision"]),self.root)
        enchant.verify(self.root)

    def test_palette_roundtrip_and_validation(self):
        palette=["#aabbcc","#dd5522","#03ffea"]
        changed=dict(self.base,flameColor=palette[0],flamePalette=palette,flameColorMode="random")
        r=enchant.mutate(dict(action="save",name="Fixture palette",settings=changed,expectedRevision=self.catalog["revision"]),self.root)
        id=r["savedId"]
        for mode in ("queue","replace","basic"):
            changed=dict(changed,flameColorMode=mode)
            r=enchant.mutate(dict(action="save",id=id,name="Fixture palette",settings=changed,expectedRevision=r["catalog"]["revision"]),self.root)
            self.assertEqual(changed,r["catalog"]["presets"][-1]["settings"])
        self.assertEqual(self.catalog["presets"],r["catalog"]["presets"][:-1])
        self.assertEqual(self.catalog["categories"],r["catalog"]["categories"])
        for invalid in (dict(changed,flamePalette=[]),dict(changed,flamePalette=palette*3),dict(changed,flamePalette=["#bad"]),dict(changed,flamePalette=["#ffffff"]),dict(changed,flameColorMode="invalid")):
            with self.assertRaises(ValueError):
                enchant.mutate(dict(action="save",name="Invalid palette",settings=invalid,expectedRevision=r["catalog"]["revision"]),self.root)
        enchant.verify(self.root)

    def test_reorder_category_exact_scoped_permutation_and_cas(self):
        import json
        fixture=enchant.load(self.root)
        fixture["categories"]=[dict(id="fxcat_0001",name="Blue"),dict(id="fxcat_0002",name="Red")]
        fixture["presets"]=[dict(id=f"enchant_{i:04d}",name=f"Preset {i}",settings=self.base,categoryId=category)
                            for i,category in enumerate(("fxcat_0001",None,"fxcat_0002","fxcat_0001",None,"fxcat_0002","fxcat_0001"))]
        fixture["upgrade"]["bindings"]={"rusty_sword":{"1":"enchant_0000","2":"enchant_0003"}}
        (self.root/enchant.SOURCE).write_text(json.dumps(fixture),encoding="utf-8");enchant.export(self.root)
        payload=dict(action="reorder_category",categoryId="fxcat_0001",presetIds=["enchant_0006","enchant_0000","enchant_0003"],expectedRevision=fixture["revision"])
        r=enchant.mutate(payload,self.root)
        self.assertEqual(["enchant_0006","enchant_0001","enchant_0002","enchant_0000","enchant_0004","enchant_0005","enchant_0003"],[row["id"] for row in r["catalog"]["presets"]])
        self.assertEqual({row["id"]:row for row in fixture["presets"]},{row["id"]:row for row in r["catalog"]["presets"]})
        self.assertEqual(fixture["upgrade"],r["catalog"]["upgrade"]);self.assertEqual(fixture["categories"],r["catalog"]["categories"])
        with self.assertRaisesRegex(ValueError,"changed elsewhere"): enchant.mutate(payload,self.root)
        same=enchant.mutate(dict(payload,expectedRevision=r["catalog"]["revision"]),self.root)
        self.assertEqual(r["catalog"],same["catalog"])
        for invalid in (["enchant_0000","enchant_0000","enchant_0003"],["enchant_0001","enchant_0000","enchant_0003"],["enchant_0000"],None):
            with self.assertRaises(ValueError):enchant.mutate(dict(payload,presetIds=invalid,expectedRevision=r["catalog"]["revision"]),self.root)
        with self.assertRaises(ValueError):enchant.mutate(dict(payload,categoryId="*",expectedRevision=r["catalog"]["revision"]),self.root)
        uncategorized=enchant.mutate(dict(action="reorder_category",categoryId="",presetIds=["enchant_0004","enchant_0001"],expectedRevision=r["catalog"]["revision"]),self.root)
        self.assertEqual(["enchant_0006","enchant_0004","enchant_0002","enchant_0000","enchant_0001","enchant_0005","enchant_0003"],[row["id"] for row in uncategorized["catalog"]["presets"]])
        enchant.verify(self.root)

    def test_invalid_is_atomic(self):
        for bad in (dict(self.base,particleRate=99),dict(self.base,glowSpeed=5.1),dict(self.base,flameBlinkHz=5.1),dict(self.base,flameColor="not-color"),dict(self.base,lightColor="bad"),dict(self.base,lightBrightness=9),dict(self.base,lightRange=25),dict(self.base,lightColorAuto=1),dict(self.base,unwanted=True)):
            with self.assertRaises(ValueError):
                enchant.mutate(dict(action="save",name="Bad",settings=bad,expectedRevision=self.catalog["revision"]),self.root)
        self.assertEqual(self.catalog,enchant.load(self.root))
        enchant.verify(self.root)

if __name__=="__main__":unittest.main()
