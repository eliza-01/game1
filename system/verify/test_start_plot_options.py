"""Start Plot options use the ordinary save and generated registry."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from options_store import OptionsStore

L1='house_level1_01'
L2='house_level2_01'
L3='house_level3_01'


class StartPlotOptions(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        parent=self.root/'assets/manifests'
        parent.mkdir(parents=True)
        for n in ('options.json','real-estate-placements.json','real-estate.json'):
            shutil.copyfile(ROOT/'assets/manifests'/n,parent/n)
        self.placements=parent/'real-estate-placements.json'
        self.re=self.root/'assets/manifests/real-estate.json'
        self.placements.write_text(json.dumps({'items':[
            {'plotIndex':39,'houseSlug':L1}, {'plotIndex':40,'houseSlug':L1},
            {'plotIndex':39,'houseSlug':L2}, {'plotIndex':41,'houseSlug':L2},
            {'plotIndex':39,'houseSlug':L3}
        ]}),encoding='utf8')
        self.re.write_text(json.dumps({'items':[
            {'slug':L1,'model_asset_id':'123','status':'PUBLISHED','house_level':1,'variant':'01'},
            {'slug':L2,'model_asset_id':'456','status':'PUBLISHED','house_level':2,'variant':'01'},
            {'slug':L3,'model_asset_id':'789','status':'UPDATE_AVAILABLE','house_level':3,'variant':'01'}
        ]}),encoding='utf8')
        body=json.loads((parent/'options.json').read_text(encoding='utf8'))
        body.pop('startPlot',None)
        body['characterCreation']['enabled']=False
        (parent/'options.json').write_text(json.dumps(body),encoding='utf8')
        self.store=OptionsStore(self.root)

    def test_inherited_and_explicit_old_defaults_do_not_write(self):
        before=self.store.manifest_path.read_bytes(),self.store.registry_path.read_bytes()
        view=self.store.snapshot_with_debug()
        self.assertEqual(view['startPlot'],{'selectionEnabled':False,'debugEnabled':True,'debugPlotIndex':0,'debugHouseSlug':L2})
        self.assertTrue(view['startPlotInherited'])
        self.assertEqual((self.store.manifest_path.read_bytes(),self.store.registry_path.read_bytes()),before)
        payload=self.store.snapshot()
        payload['startPlot']={'selectionEnabled': True,'debugEnabled':True,'debugPlotIndex':39}
        self.store.manifest_path.write_text(json.dumps(payload),encoding='utf8')
        self.store=OptionsStore(self.root)
        self.assertEqual(self.store.snapshot_with_debug()['startPlot']['debugHouseSlug'],L2)
        self.assertNotIn('debugHouseSlug =',self.store.registry_path.read_text(encoding='utf8'))
        manifest=self.store.manifest_path.read_bytes()
        mtime=self.store.registry_path.stat().st_mtime_ns
        OptionsStore(self.root).snapshot_with_debug()
        self.assertEqual((self.store.manifest_path.read_bytes(),self.store.registry_path.stat().st_mtime_ns),(manifest,mtime))

    def test_published_starter_intersection_and_house_switch(self):
        view=self.store.snapshot_with_debug()
        self.assertEqual(view['startPlotChoices']['houses'],[
            {'slug':L1,'level':1,'variant':'01','plots':[39,40]},
            {'slug':L2,'level':2,'variant':'01','plots':[39]},
        ])
        self.store.update({'startPlot':{'debugHouseSlug':L1,'debugPlotIndex':40,'selectionEnabled':True}})
        self.assertEqual(OptionsStore(self.root).snapshot_with_debug()['startPlotChoices']['debug'],[39,40])
        self.assertIn(f'debugHouseSlug = "{L1}"',self.store.registry_path.read_text(encoding='utf8'))
        data=self.store.manifest_path.read_bytes(),self.store.registry_path.read_bytes()
        for bad in ({'debugHouseSlug':L2},{'debugHouseSlug':L3}, {'debugPlotIndex':41},
                    {'debugHouseSlug':'/forged'}, {'debugHouseSlug':False}, {'debugPlotIndex':True}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.store.update({'startPlot':bad})
            self.assertEqual(data,(self.store.manifest_path.read_bytes(),self.store.registry_path.read_bytes()))
        self.store.update({'startPlot':{'debugHouseSlug':L2,'debugPlotIndex':39}})
        self.assertEqual(OptionsStore(self.root).snapshot_with_debug()['startPlotChoices']['debug'],[39])

    def test_debug_disabled_preserves_choice_and_ordinary_modes(self):
        self.store.update({'startPlot':{'debugHouseSlug':L1,'debugPlotIndex':40,'selectionEnabled':True}})
        self.store.update({'startPlot':{'debugEnabled':False,'selectionEnabled':False}})
        self.store.update({'characterCreation':{'enabled':True}})
        actual=OptionsStore(self.root).snapshot()
        self.assertEqual(actual['startPlot'],{'debugHouseSlug':L1,'debugPlotIndex':40,'debugEnabled':False,'selectionEnabled':False})
        self.assertTrue(actual['characterCreation']['enabled'])

    def test_missing_legacy_binding_does_not_break_other_options(self):
        self.store.update({'startPlot':{'debugHouseSlug':L1,'debugPlotIndex':40}})
        for raw in ('{bad json', '{"items":null}','[]'):
            self.re.write_text(raw,encoding='utf8')
            view=self.store.snapshot_with_debug()
            self.assertEqual(view['startPlotChoices']['houses'],[])
            self.assertEqual(view['startPlot']['debugHouseSlug'],L1)
            self.store.update({'playerJump':{'heightMultiplier':1.5}})
            self.assertEqual(self.store.snapshot()['playerJump']['heightMultiplier'],1.5)


if __name__=='__main__':
    unittest.main()
