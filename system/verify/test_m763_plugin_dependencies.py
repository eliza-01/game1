"""M763: independently built plugins must include transitive sibling imports."""
import importlib.util
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
PLUGIN = ROOT / 'system/studio-plugin'
LANDSCAPE = ROOT / 'system/landscape-plugin'
spec = importlib.util.spec_from_file_location('preflight_m763', PLUGIN / 'validate_luau.py')
preflight = importlib.util.module_from_spec(spec)
spec.loader.exec_module(preflight)


class PluginDependencies(unittest.TestCase):
    def test_both_real_packages(self):
        for plugin in (PLUGIN, LANDSCAPE):
            with self.subTest(plugin=plugin.name):
                self.assertEqual(preflight.check_plugin(plugin), [])

    def test_original_missing_dependencies_detected(self):
        modules = json.loads((LANDSCAPE / 'plugin.project.json').read_text(encoding='utf8'))['tree']['modules']
        for name in ('StudioLocationVisualAppearance', 'StudioRetiredColMeshCleanup'):
            del modules[name]
        problems = '\n'.join(preflight.missing_sibling_dependencies(LANDSCAPE, modules))
        self.assertIn('DecoAssetLoader requires missing packaged sibling StudioLocationVisualAppearance', problems)
        self.assertIn('DecoAssetLoader requires missing packaged sibling StudioRetiredColMeshCleanup', problems)

    def test_transitive_shared_alias_detected(self):
        modules = json.loads((LANDSCAPE / 'plugin.project.json').read_text(encoding='utf8'))['tree']['modules']
        del modules['StudioPlacementAppearanceOverride']
        problems = '\n'.join(preflight.missing_sibling_dependencies(LANDSCAPE, modules))
        self.assertIn('StudioLocationVisualAppearance requires missing packaged sibling StudioPlacementAppearanceOverride', problems)

    def test_missing_source_and_comment(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / 'A.luau').write_text('-- require(script.Parent.CommentOnly)\nlocal B = require(script.Parent.B)\nreturn B\n', encoding='utf8')
            modules = {'A': {'$path': 'A.luau'}, 'B': {'$path': 'B.luau'}}
            problems = preflight.missing_sibling_dependencies(path, modules)
            self.assertEqual(len(problems), 1)
            self.assertIn('B: missing declared module source', problems[0])
            (path / 'B.luau').write_text('return {}\n', encoding='utf8')
            self.assertEqual(preflight.missing_sibling_dependencies(path, modules), [])


if __name__ == '__main__':
    unittest.main()
