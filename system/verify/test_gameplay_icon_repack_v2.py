"""Offline integrity checks for the reviewed Eyesland UI atlas repack."""
import hashlib
import io
import json
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services import gameplay_icon_library as icons
from services.interface_icon_catalog import gameplay_catalog

FOLDER = ROOT / 'assets/authoring/ui'


def packed_box(rect):
    x,y = rect['offset']
    w,h = rect['size']
    return x,y,x+w,y+h


class GameplayIconRepackV2(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.review = json.loads((FOLDER/'gameplay_icon_repack_v2.json').read_bytes())
        cls.families = cls.review['families']
        cls.registry = SimpleNamespace(root=ROOT, catalog=lambda *_: [])

    def test_exact_pngs_and_complete_alpha_cell_maps(self):
        for family, count in (('hud',28),('inventory',50),('abilities',19)):
            with self.subTest(family=family):
                name = self.families[family]
                mapping = icons.read_map(ROOT,name)
                png = (FOLDER/mapping['image']).read_bytes()
                self.assertEqual(hashlib.sha256(png).hexdigest(),self.review['sha256'][name])
                self.assertEqual(mapping['category'],family)
                self.assertEqual(mapping['cell'],128)
                self.assertEqual(count,len(mapping['sprites']))
                self.assertEqual(set(mapping['sprites']),set(mapping['spriteGroups']))
                self.assertTrue(set(mapping['standaloneSprites']) <= set(mapping['sprites']))
                self.assertNotIn('frame.badge',mapping['standaloneSprites'])
                with Image.open(io.BytesIO(png)) as im:
                    self.assertEqual(('PNG','RGBA',(mapping['width'],mapping['height'])), (im.format,im.mode,im.size))
                    self.assertLessEqual(max(im.size),1024)
                    alpha=im.getchannel('A')
                    actual={
                        (x,y) for y in range(0,im.height,128) for x in range(0,im.width,128)
                        if alpha.crop((x,y,x+128,y+128)).getbbox()
                    }
                    expected={tuple(rect['offset']) for rect in mapping['sprites'].values()}
                    self.assertEqual(expected,actual)
                    self.assertEqual(len(expected),count)

    def test_pixel_provenance_matches_every_unchanged_cell(self):
        previous = {name: icons.read_map(ROOT,name) for name in self.review['moves']}
        latest = {name: icons.read_map(ROOT,name) for name in self.families.values()}
        reused, masters = 0,0
        for old, rects in self.review['moves'].items():
            self.assertEqual(set(rects),set(previous[old]['sprites']))
            old_path = FOLDER/previous[old]['image']
            self.assertEqual(hashlib.sha256(old_path.read_bytes()).hexdigest(),self.review['sourceAtlasSha256'][old])
            with Image.open(old_path) as source:
                for key, ref in rects.items():
                    origin = self.review['sources'][ref['sprite']]
                    if 'master' in origin:
                        masters+=1
                        continue
                    self.assertEqual((origin['atlas'],origin['sprite']),(old,key))
                    new_map=latest[ref['atlas']]
                    with Image.open(FOLDER/new_map['image']) as packed:
                        self.assertEqual(source.crop(packed_box(previous[old]['sprites'][key])).tobytes(),
                                         packed.crop(packed_box(new_map['sprites'][ref['sprite']])).tobytes(),key)
                    reused+=1
        self.assertEqual((reused,masters),(75,21))
        self.assertEqual(self.review['sources']['button.emotes']['master'],'button.emotes_05.png')
        self.assertEqual(self.review['sources']['button.hotbar_page']['master'],'button.hotbar_page_01.png')

    def test_authoring_reviews_and_recommended_binding_parity(self):
        proposals={}
        for name in self.families.values():
            visible = gameplay_catalog(self.registry,name)
            self.assertTrue(visible['review']['valid'])
            self.assertIsNone(visible['publication'])
            self.assertEqual(visible['review']['sha256'],self.review['sha256'][name])
            atlas=visible['atlas']
            for state, sprite in atlas['recommendedBindings'].items():
                self.assertNotIn(state,proposals)
                self.assertIn(sprite,atlas['sprites'])
                proposals[state]={'atlas':name,'sprite':sprite}
        self.assertEqual(proposals,self.review['candidateAssignments'])
        self.assertEqual(len(proposals),90)
        for state,ref in self.review['baselineAssignments'].items():
            self.assertEqual(proposals[state],self.review['moves'][ref['atlas']][ref['sprite']])
        for state in ('meal','potato','Save','Skill1','Skill2','Skill3','Skill4'):
            self.assertNotIn(state,proposals)
        self.assertEqual(proposals['Attack'],proposals['WeaponMenu'])
        self.assertEqual(proposals['Attack'],proposals['sword'])
        self.assertNotEqual(proposals['skill.house_teleport'],proposals['skill.town_teleport'])
        self.assertEqual(proposals['Coins']['sprite'],'item.gold')
        gold_atlas=proposals['Coins']['atlas']
        data=icons.read_map(ROOT,gold_atlas)
        x,y=data['sprites']['item.gold']['offset']
        self.assertEqual(icons.read_map(ROOT,gold_atlas,presentation=True)['sprites']['item.gold'],
                         {'offset':[x+27,y+30],'size':[73,73]})


if __name__ == '__main__':
    unittest.main()

