import unittest, sys
from pathlib import Path
from collections import Counter
from urllib.parse import urlsplit
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.fish_species import load
from services.rarity_contract import WEAPON_RARITIES
from api.read_dispatch import dispatch
class FishSpeciesTests(unittest.TestCase):
    def test_registered_species(self):
        data=load(ROOT)
        self.assertEqual(Counter(x["rarity"] for x in data["species"]),{t:3 for t in WEAPON_RARITIES})
        by_id={x["id"]:x for x in data["species"]}
        self.assertEqual(by_id["fish_hammerhead_shark"]["rarity"],"mystic")
        self.assertEqual(by_id["fish_electric_eel"]["rarity"],"immortal")
        self.assertEqual(by_id["fish_goldfish"]["rarity"],"hero")
        self.assertTrue(all(x["model"]=={"kind":"stub"} for x in by_id.values()))
        self.assertEqual(dispatch(urlsplit("/api/fish-species"),{"fish_species":lambda:load(ROOT)},None),(200,data))
if __name__=="__main__":unittest.main()
