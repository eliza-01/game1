"""M659 source contracts and executable production registry/grid oracle."""
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class SpatialSocketsM659(unittest.TestCase):
    def test_actual_lua_grid_and_registry(self):
        lua = next((shutil.which(name) for name in ('texlua', 'lua5.4', 'lua5.3', 'lua') if shutil.which(name)), None)
        if not lua:
            self.skipTest('Lua interpreter unavailable; source contracts still checked')
        result = subprocess.run([lua, str(ROOT / 'system/verify/socket_spatial_m659.lua'), str(ROOT)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('OK', result.stdout)

    def test_shared_registry_and_no_global_periodic_scan(self):
        registry = read('src/client/world/SocketSpatialRegistry.luau')
        self.assertEqual(registry.count('Workspace:GetDescendants()'), 1)
        self.assertNotIn('Heartbeat:Connect', registry)
        self.assertIn('Workspace.DescendantAdded:Connect', registry)
        self.assertIn('owner.DescendantRemoving:Connect', registry)
        self.assertIn('PerformanceProbe.Wrap("World.SocketSpatialQuery", query)', registry)
        for name, kind in [('HouseSocketPromptController', 'interaction'), ('HouseFireplaceController', 'fireplace')]:
            source = read(f'src/client/world/{name}.luau')
            self.assertIn('WaitForChild("SocketSpatialRegistry")', source)
            self.assertIn('Registry.Query(', source)
            self.assertIn(f'"{kind}"', source)
            self.assertNotIn('Workspace:GetDescendants()', source)
            self.assertIn('Registry.Use(', source)
            self.assertIn('Registry.Aim(', source)

    def test_diagnostics_and_technical_catalog(self):
        snapshot = read('src/client/dev/PerformanceSnapshot.luau')
        self.assertIn('Options.WorldSocketsEnabled()', snapshot)
        self.assertIn('WaitForChild("SocketSpatialRegistry")).Stats()', snapshot)
        self.assertIn('socket-spatial-registry', read('system/control-center/mechanics/catalog.py'))
        self.assertIn('spatial-envelope-grid', read('system/control-center/mechanics/house.py'))
        self.assertIn('M660', read('docs/workflows/M659_M660_SPATIAL_RUNTIME_SPEC_RU.md'))
