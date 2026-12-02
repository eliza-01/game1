"""M729 deterministic module tests; native Studio acceptance remains separate."""
from pathlib import Path
import shutil
import subprocess
import unittest
ROOT=Path(__file__).resolve().parents[2]

def read(path):
    return (ROOT/path).read_text(encoding='utf-8')

class RuntimePerformanceM729(unittest.TestCase):
    def run_lua(self, name, *args):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify'/name),*map(str,args)],check=True,timeout=20)

    def test_physical_sleep(self):
        self.run_lua('mnpc_demand_m632.lua',ROOT/'src/server/actor/MnpcDemandLifecycle.luau',ROOT/'src/shared/world/MnpcLodPolicy.luau','normal')

    def test_cadence_and_retention(self):
        self.run_lua('runtime_performance_m729.lua',ROOT)

    def test_spatial_lod_and_overhead(self):
        self.run_lua('mnpc_lod_m638.lua',ROOT)
        self.run_lua('overhead_pool_m646.lua',ROOT)

    def test_ownership_and_no_new_server_loop(self):
        scheduler=read('src/server/actor/ActorAIScheduler.luau')
        self.assertEqual(scheduler.count('RunService.Heartbeat:Connect'),1)
        self.assertIn('Demand.Step(current, now, Activity.Enabled)',scheduler)
        sleep=read('src/server/actor/ActorPhysicalSleep.luau')
        self.assertIn('record.callbacks.pauseWander()',sleep)
        self.assertIn('root:SetNetworkOwner(nil)',sleep)
        for forbidden in ('Heartbeat:Connect','RemoteEvent','task.wait','SetAttribute'):
            self.assertNotIn(forbidden,sleep)
        for path in ('src/client/actor/MnpcLodController.luau','src/client/combat/MnpcOverheadController.luau','src/client/character/MobileAutoAimTargeting.luau'):
            self.assertIn('MnpcClientSpatialIndex',read(path))
        self.assertIn('Retention.Expired(self.records, keys, now, 90, 24)',read('src/client/actor/MnpcLodPrototypeCache.luau'))

if __name__=='__main__': unittest.main()
