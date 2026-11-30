from pathlib import Path
import json
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from options_store import OptionsStore


class MonsterLevelTypography(unittest.TestCase):
    def test_migrate_preserves_device_sizes_and_exports_single_font(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            store = OptionsStore(root)
            saved = store.snapshot()
            for device, name, level in [('desktop', 15, 11), ('mobile', 13, 19)]:
                saved['healthUi'][device]['monster'].update(nameSize=name, levelSize=level)
            path = root / 'assets/manifests/options.json'
            path.write_text(json.dumps(saved), encoding='utf-8')
            migrated = OptionsStore(root).snapshot()
            for device, size in [('desktop', 15), ('mobile', 13)]:
                old = saved['healthUi'][device]['monster'].copy()
                old.pop('levelSize')
                self.assertEqual(migrated['healthUi'][device]['monster'], old)
                self.assertEqual(migrated['healthUi'][device]['monster']['nameSize'], size)
            self.assertEqual(OptionsStore(root).snapshot(), migrated)
            updated = OptionsStore(root).update({'healthUi': {'mobile': {'monster': {'nameSize': 21}}}})
            self.assertEqual(updated['healthUi']['mobile']['monster']['nameSize'], 21)
            self.assertEqual(updated['healthUi']['desktop'], migrated['healthUi']['desktop'])
            with self.assertRaises(ValueError):
                OptionsStore(root).update({'healthUi': {'mobile': {'monster': {'levelSize': 19}}}})
            registry = (root / 'src/shared/GameOptionsRegistry.luau').read_text()
            self.assertEqual(registry.count('levelSize ='), 2)  # unrelated self settings

    def test_controls_and_runtime_use_name_size(self):
        view = (ROOT / 'src/client/combat/HealthBarView.luau').read_text()
        self.assertIn('local levelSize = (monster and titleSize) or spec.levelSize', view)
        self.assertIn('measure(number.Text, levelSize)', view)
        for filename, prefix in [('src/client/dev/HealthUiDebugController.luau', 'monster={'),
                                 ('system/control-center/static/options.js', 'monster:[')]:
            row = next(line for line in (ROOT / filename).read_text().splitlines() if line.strip().startswith(prefix))
            self.assertIn('nameSize', row)
            self.assertNotIn('levelSize', row)
        saved = json.loads((ROOT / 'assets/manifests/options.json').read_text())
        for profile in saved['healthUi'].values():
            self.assertNotIn('levelSize', profile['monster'])
