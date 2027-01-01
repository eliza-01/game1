"""Ore profile validation and contact binding stay separate from ordinary stone."""
import sys, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from mechanics import ore
from mechanics.catalog import snapshot
from services import sound_combat
from services.item_catalog import ICON_KEYS

class CrystalOre(unittest.TestCase):
    def test_profile(self):
        ore.verify(ROOT); values=ore.load(ROOT)
        self.assertEqual(values['OrePerHit'],1)
        self.assertEqual(values['HitsToDeplete'],5)
        self.assertEqual((values['NormalOreChance'],values['CrystalOreChance']),(90,10))
        self.assertEqual(ore.validate(dict(values,NormalOreChance=0,CrystalOreChance=0))['NormalOreChance'],0)
        with self.assertRaises(ValueError): ore.validate(dict(values,NormalOreChance=91,CrystalOreChance=10))
        for k,v in [('OrePerHit',0),('ShardsPerHit',13),('HitsToDeplete',True),('NormalOreChance',101),('CrystalOreChance',-1)]:
            with self.assertRaises(ValueError): ore.validate(dict(values,**{k:v}))
        self.assertIn('crystal_ore',ICON_KEYS)
    def test_ore_sound_separate(self):
        data={'blunt':{'ore':':ore:hit','surface':{'stone':':stone:hit'}}}
        self.assertEqual(sound_combat.normalize(data),data)
        compiled=sound_combat.compile_bindings(data,lambda group,event,label:event+'|'+group)
        self.assertEqual(compiled['blunt']['ore'],'hit|:ore:hit')
        self.assertEqual(compiled['blunt']['surface']['stone'],'hit|:stone:hit')
        with self.assertRaises(ValueError):sound_combat.normalize({'slash':{'ore':':ore:hit'}})

if __name__ == '__main__': unittest.main()
