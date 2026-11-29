"""Exercise publication -> actual stable client module without production PNG payload."""
from pathlib import Path
import json
import shutil
import sys
import tempfile
import unittest
from PIL import Image
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.gameplay_icon_runtime import export, render
from services.interface_icon_catalog import GAMEPLAY_ATLAS
from services.texture_atlas_registry import AtlasRegistry

class M679(unittest.TestCase):
    def test_actual_projection_matches_authoring(self):
        import re
        code = (ROOT / 'src/client/HudIconArt.luau').read_text(encoding='utf8')
        match = re.search(r'Image = "(?:rbxassetid://([1-9][0-9]*))?"', code)
        self.assertIsNotNone(match)
        self.assertEqual(code, render(ROOT, match.group(1) or ''))
        self.assertEqual(code.count('art.Atlas ='), 1)
        self.assertEqual(code.count('return table.freeze(art)'), 1)

    def test_publication_refreshes_same_module_and_invalidates_changed_png(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / 'assets/authoring/ui'
            folder.mkdir(parents=True)
            (root / '.control-center').mkdir()
            for name in ('hud_icon_glyphs.luau', GAMEPLAY_ATLAS+'.json'):
                shutil.copy2(ROOT / 'assets/authoring/ui' / name, folder / name)
            png = folder / (GAMEPLAY_ATLAS+'.png')
            Image.new('RGBA', (640,512), (255,255,255,128)).save(png)
            registry = AtlasRegistry(root)
            target = root / 'src/client/HudIconArt.luau'
            self.assertEqual(export(registry), '')
            self.assertIn('Image = ""', target.read_text())
            variant = registry.register_file(str(png))
            with registry.connect() as db:
                db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=? WHERE id=?', ('12345', variant['source_sha256'],variant['id']))
            self.assertEqual(export(registry), '12345')
            self.assertEqual(target.read_text(), render(root, '12345'))
            stamp = target.stat().st_mtime_ns
            self.assertEqual(export(registry), '12345')
            self.assertEqual(target.stat().st_mtime_ns, stamp)
            self.assertFalse((root / 'src/shared/interface/GameplayIconRegistry.luau').exists())
            Image.new('RGBA',(640,512),'red').save(png)
            self.assertEqual(export(registry), '')
            self.assertIn('Image = ""', target.read_text())
