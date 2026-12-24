import unittest, sys, json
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
        self.assertEqual(Counter(x["rarity"] for x in data["species"]),{t:(4 if t in ("uncommon","immortal") else 3) for t in WEAPON_RARITIES})
        by_id={x["id"]:x for x in data["species"]}
        tiers={tier:[x['id'] for x in data['species'] if x['rarity']==tier] for tier in WEAPON_RARITIES}
        self.assertEqual(tiers['uncommon'],['fish_pike','fish_trout','fish_catfish','fish_salmon'])
        self.assertEqual(tiers['rare'],['fish_clownfish','fish_tuna','fish_flounder'])
        self.assertEqual(tiers['mystic'],['fish_whale_shark','fish_pufferfish','fish_hammerhead_shark'])
        self.assertEqual(tiers['immortal'],['fish_swordfish','fish_electric_eel','fish_anglerfish','fish_stingray'])
        self.assertEqual(tiers['hero'],['fish_great_white_shark','fish_piranha','fish_goldfish'])
        items={x['slug']:x for x in json.loads((ROOT/'assets/manifests/items.json').read_text('utf-8'))['items']}
        for species in data['species']:
            item=items[species['id']]
            self.assertEqual((item['kind'],item['subtype'],item['maxStack']),('material','raw',100))
            self.assertFalse(item.get('retired',False))
        self.assertEqual(items['fish_salmon']['id'],80)
        self.assertEqual(items['fish_clownfish']['id'],83)
        self.assertEqual(items['fish_whale_shark']['id'],90)
        self.assertEqual(items['fish_piranha']['id'],92)
        self.assertEqual(items['fish_stingray']['id'],93)
        self.assertEqual(by_id["fish_hammerhead_shark"]["rarity"],"mystic")
        self.assertEqual(by_id["fish_electric_eel"]["rarity"],"immortal")
        self.assertEqual(by_id["fish_goldfish"]["rarity"],"hero")
        self.assertTrue(all(x["model"]=={"kind":"stub"} for x in by_id.values()))
        self.assertEqual(dispatch(urlsplit("/api/fish-species"),{"fish_species":lambda:load(ROOT)},None),(200,data))
if __name__=="__main__":unittest.main()
