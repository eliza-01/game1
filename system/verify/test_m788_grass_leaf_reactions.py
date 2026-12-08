"""M788 settings migration and actual shared Flora modules under Lua doubles."""
import itertools
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from options_store import OptionsStore, normalize_asset_mechanics


def lua_source(path):
    # Only the existing typed syntax in these two modules is lowered for Lua.
    # Any unexpected Luau construct fails parsing instead of being skipped.
    s = path.read_text(encoding='utf-8')
    s = re.sub(r'(?m)^(\s*local \w+):[^\n]+? = ', r'\1 = ', s)
    def signature(m):
        params = re.sub(r': [\w?]+', '', m.group(2))
        return m.group(1) + params + ')'
    s = re.sub(r'(?m)^(\s*(?:local )?function [\w.]+\()([^)]*)\)(?:: (?:\([^)]*\)|[\w?]+))?', signature, s)
    for key, rhs in [('compiledCount', '1'), ('models', '1'), ('volumes', '#records'),
                     ('drawElapsed', 'dt'), ('item.age', 'step'), ('sampleElapsed', 'dt')]:
        s = s.replace(f'{key} += {rhs}', f'{key} = {key} + {rhs}')
    s = s.replace('return if root and root:IsA("BasePart") then root else nil',
                  'return root and root:IsA("BasePart") and root or nil')
    s = s.replace('(if movementHorizontal.Magnitude > 0.05\n            then movementHorizontal.Unit * 0.4 else Vector3.zero)',
                  '(movementHorizontal.Magnitude > 0.05 and movementHorizontal.Unit * 0.4 or Vector3.zero)')
    s = s.replace('if model and not model:IsDescendantOf(Workspace) then continue end',
                  'if not model or model:IsDescendantOf(Workspace) then')
    if path.name == 'FloraContactIndex.luau':
        s = s.replace('    end\n    return nearest, contact', '        end\n    end\n    return nearest, contact')
    return s


class GrassLeavesM788(unittest.TestCase):
    def test_migration_and_independent_switches(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = OptionsStore(Path(tmp))
            previous = store.update({'assetMechanics': {'grass_02': {'windEnabled': False,
                'contactEnabled': False, 'maxBones': 120}, 'gates_01': {'openSeconds': 3}},
                'flora': {'enabled': False, 'leavesPerBurst': 5}})
            previous['assetMechanics']['grass_02'].pop('leafBurstEnabled')
            store.manifest_path.write_text(json.dumps(previous), encoding='utf-8')
            store = OptionsStore(Path(tmp))
            expected = previous
            expected['assetMechanics']['grass_02']['leafBurstEnabled'] = True
            self.assertEqual(store.snapshot(), expected)
            for flags in itertools.product((False, True), repeat=4):
                patch = dict(zip(('enabled', 'windEnabled', 'contactEnabled', 'leafBurstEnabled'), flags))
                result = store.update({'assetMechanics': {'grass_02': patch}})
                for key, val in patch.items():
                    self.assertIs(result['assetMechanics']['grass_02'][key], val)
                self.assertEqual(result['flora'], expected['flora'])
                self.assertEqual(result['assetMechanics']['gates_01'], expected['assetMechanics']['gates_01'])
                self.assertEqual(result['assetMechanics']['grass_02']['maxBones'], 120)
                self.assertEqual(OptionsStore(Path(tmp)).snapshot(), result)
            with self.assertRaises(ValueError):
                normalize_asset_mechanics({'grass_02': {'leafBurstEnabled': 1}})

    def test_ui_order_and_shared_resources(self):
        js = (ROOT / 'system/control-center/static/mechanics.js').read_text(encoding='utf-8')
        fields = js.split("'grass-02': {group:")[1].split(']},')[0]
        switches = re.findall(r"\['(\w+)','[^']+','checkbox'\]", fields)
        self.assertEqual(switches, ['enabled', 'windEnabled', 'contactEnabled', 'leafBurstEnabled'])
        self.assertLess(fields.index("['leafBurstEnabled'"), fields.index("['windDegrees'"))
        index = (ROOT / 'src/client/world/FloraContactIndex.luau').read_text(encoding='utf-8')
        controller = (ROOT / 'src/client/world/FloraLeafBurstController.luau').read_text(encoding='utf-8')
        self.assertIn('key(x, z, record.grass)', index)
        self.assertIn('key(cell(point.X), cell(point.Z), grassOnly == true)', index)
        self.assertEqual(index.count('Workspace:GetDescendants()'), 1)
        self.assertEqual(controller.count('RunService.Heartbeat:Connect'), 1)
        self.assertEqual(controller.count('Pool.Start('), 1)
        self.assertNotIn('Instance.new(', controller)
        self.assertNotIn('FireServer(', controller)
        self.assertNotIn('Touched:', controller)

    def test_shared_flora_actual_logic(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('standalone Lua unavailable')
        with tempfile.TemporaryDirectory() as tmp:
            paths = []
            for name in ('FloraContactIndex', 'FloraLeafBurstController'):
                dest = Path(tmp) / (name + '.lua')
                dest.write_text(lua_source(ROOT / f'src/client/world/{name}.luau'), encoding='utf-8')
                paths.append(str(dest))
            subprocess.run([lua, str(ROOT / 'system/verify/grass_leaves_m788.lua'), *paths],
                           cwd=ROOT, timeout=15, check=True)


if __name__ == '__main__':
    unittest.main()
