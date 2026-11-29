from diagnostic_payloads import require_payloads
from pathlib import Path
import json, struct, re, unittest
ROOT=Path(__file__).resolve().parents[2]
class M670(unittest.TestCase):
    def test_atlas_rect_contract(self):
        p=ROOT/'assets/authoring/ui'
        data=json.loads((p/'interface_gameplay_01_640x512_atlas.json').read_text())
        require_payloads(self, ROOT, ["assets/authoring/ui/interface_gameplay_01_640x512_atlas.png"])
        png=(p/data['image']).read_bytes()
        self.assertEqual(png[:8],b'\x89PNG\r\n\x1a\n')
        self.assertEqual(struct.unpack('>IIBB',png[16:26]),(640,512,8,6))
        self.assertEqual((data['width'],data['height'],data['cell'],data['padding']),(640,512,128,4))
        names=['run','coins','sword','bow','dagger','bigsword','door_open','door_closed','lock_closed','lock_open']
        for i,key in enumerate(f'{style}.{name}' for style in ('badge','slot') for name in names):
            self.assertEqual(data['sprites'][key],{'offset':[i%5*128,i//5*128],'size':[128,128]})
        self.assertEqual(len(data['sprites']),20)
    def test_debug_is_independent(self):
        icons=(ROOT/'src/client/dev/StudioDebugIcons.luau').read_text()
        self.assertNotIn('HudIcons',icons)
        for key in ('TL','CS','HS','CD','HP','UI','GP','AG','LD','AP'):
            self.assertRegex(icons,rf'\b{key} = \{{ label = ')
        dock=(ROOT/'src/client/dev/StudioDebugDock.luau').read_text()
        self.assertIn('Game1DebugDockExpanded',dock)
        self.assertIn('DBG +',dock)
