"""M656: bounded, optional diagnostic scopes, no new frame owner."""
from pathlib import Path
import re
import shutil
import subprocess
import unittest
ROOT=Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')
class PerformanceProbeM656(unittest.TestCase):
    def test_actual_probe_with_lua_doubles(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Standalone Lua unavailable; native Roblox still required')
        subprocess.run([lua,str(ROOT/'system/verify/performance_probe_m656.lua'),str(ROOT/'src/client/PerformanceProbe.luau')],check=True,timeout=20)
    def test_shared_gate_and_scopes(self):
        probe=read('src/client/PerformanceProbe.luau')
        self.assertIn('if not enabled then return callback end',probe)
        self.assertIn('Options.ShowPublishedDebugControls()',probe)
        self.assertIn('local MAX_SCOPES = 64',probe)
        self.assertIn('debug.profilebegin(label)',probe)
        self.assertIn('debug.profileend()',probe)
        for forbidden in ('Heartbeat:Connect','RemoteEvent','task.spawn','task.wait('): self.assertNotIn(forbidden,probe)
        sources='\n'.join(f.read_text(encoding='utf-8') for f in (ROOT/'src/client').rglob('*.luau'))
        names=re.findall(r'PerformanceProbe\.Wrap\("([^"]+)"',sources)
        self.assertEqual(len(names),len(set(names)))
        self.assertGreaterEqual(len(names),30)
        self.assertLessEqual(len(names),64)
        for label in ('LOD.Heartbeat','LOD.Mnpc','LOD.Work','LOD.Commit','World.BoneOrbAnimate','World.SwayScan','Animation.TrackLoad','Assets.TypedRequest','Character.Movement'):
            self.assertIn(label,names)
        streamer=read('src/client/world/LocationWorldStreamer.luau')
        self.assertEqual(streamer.count('RunService.Heartbeat:Connect('),1)
        self.assertEqual(sources.count('PerformanceProbe.Frame(dt)'),1)
    def test_boundary_inventory_and_ld_integration(self):
        ui=read('src/client/dev/LodDebugController.luau')
        snapshot=read('src/client/dev/PerformanceSnapshot.luau')
        self.assertIn('not Access.ClientAllowed()',ui)
        self.assertLess(ui.index('initial = Snapshot.Read()'),ui.index('if not Probe.Start()'))
        self.assertLess(ui.index('local report = Probe.Finish()'),ui.index('report.after = Snapshot.Read()'))
        self.assertIn('lodRecording, lodReason = Streamer.StartDiagnostics()',ui)
        self.assertIn('[game1][PERF][capture]',ui)
        self.assertIn('[game1][LOD][capture]',ui)
        self.assertIn('report.after.lod = Streamer.PerformanceState()',ui)
        self.assertIn('runtimeManifest=state.manifest ~= nil',read('src/client/world/LocationWorldStreamer.luau'))
        self.assertIn('Workspace:GetDescendants()',snapshot)
        self.assertNotIn(':Connect(',snapshot)
        self.assertNotIn('RemoteEvent',ui)
if __name__=='__main__': unittest.main()
