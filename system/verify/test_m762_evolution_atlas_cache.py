"""Offline source/contract tests only; native API/replication require the M762 probe."""
from pathlib import Path
import hashlib
import json
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT/'src/server/monster/MonsterEvolutionAtlasCache.luau'
PROBE = ROOT/'src/server/dev/MonsterEvolutionAtlasProbe.luau'
PROCESSOR = ROOT/'src/shared/monster/TintAtlasProcessor.luau'

class EvolutionAtlasCacheM762(unittest.TestCase):
    def test_exact_single_shared_transform(self):
        manifest = json.loads((ROOT/'system/studio-plugin/plugin.project.json').read_text())
        alias = manifest['tree']['modules']['StudioTintAtlasProcessor']['$path']
        self.assertEqual((ROOT/'system/studio-plugin'/alias).resolve(),PROCESSOR)
        self.assertFalse((ROOT/'system/studio-plugin/modules/StudioTintAtlasProcessor.luau').exists())
        body = PROCESSOR.read_text().split('    local im,size,data=entry.im',1)[1].split('return pixelTransform',1)[0]
        self.assertEqual(hashlib.sha256(('    local im,size,data=entry.im'+body).encode()).hexdigest(),'954b9c5a9880d6926bc22729e858a56fec115a1c00656663ebd6f878bd4f02cf')
        self.assertIn('require(Shared.monster.TintAtlasProcessor)',CACHE.read_text())

    def test_recipe_contract_matches_authoring(self):
        import ast
        source = (ROOT/'system/control-center/services/monster_evolution.py').read_text()
        server = CACHE.read_text()
        ranges = ast.literal_eval(re.search(r'ranges = (\{.*?\})\s*flags =',source,re.S).group(1))
        luau_ranges = {name:(float(low),float(high)) for name,low,high in re.findall(r'(\w+)=\{(-?[\d.]+),(-?[\d.]+)\}',server)}
        self.assertEqual(ranges,luau_ranges)
        self.assertEqual(set(re.findall(r'(\w+)=true',server.split('local flags = ',1)[1].splitlines()[0])),{'gray','sepia','invert'})
        for fragment in ('table.sort(keys)','source.sha256','source.revision','%.17g','values.white>values.black','values.poster%1==0'):
            self.assertIn(fragment,server)

    def test_prepare_is_bounded_and_single_flight(self):
        text = CACHE.read_text()
        for fragment in ('MAX_PENDING = 4','MAX_ENTRIES = 16','MAX_BYTES = 16 * 1024 * 1024',
                         'local job = pending[key]','pending[key] = job','if not draining then',
                         'task.defer(drain)','if not job.done then job.signal.Event:Wait()',
                         'pending[job.key] = nil','job.signal:Fire()','ready[job.key] = content',
                         'stats.rgbaBytes+amount<=MAX_BYTES'):
            self.assertIn(fragment,text)
        self.assertEqual(text.count('CreateDataModelContentAsync('),1)
        self.assertNotIn('Heartbeat',text)
        self.assertNotIn('RemoteEvent',text.replace('No RemoteEvent',''))

    def test_opaque_gate_and_cleanup(self):
        text = CACHE.read_text()
        self.assertIn('Enum.CreateContentResult.Success',text)
        self.assertIn('Enum.ContentSourceType.Opaque',text)
        self.assertLess(text.index('if image then image:Destroy() end'),text.index('if not ok then error(content,0) end'))
        self.assertNotIn('CreateAssetAsync',text)
        self.assertNotIn('PromptCreate',text)

    def test_probe_does_not_change_live_monsters(self):
        text = PROBE.read_text()
        for marker in ('Access.ServerEnabled()','RunService:IsServer()','mesh:Clone()',
                       'copy.CanCollide=false','copy.CanQuery=false','copy.CanTouch=false',
                       'A_Original','B_OpaqueTexture','C_OpaqueSurface','visual="NOT_RUN"',
                       'generated-before.generated<=1','completed:Destroy()',
                       'repeatCache=state2','sourceHasPBR=sa~=nil','folder:Destroy()'):
            self.assertIn(marker,text)
        self.assertNotIn('workspace.Monsters',text)
        self.assertNotIn('CreateAssetAsync',text)
        for path in (ROOT/'src/server').rglob('*.luau'):
            if path not in (CACHE,PROBE,ROOT/'src/server/monster/MonsterTintRuntime.luau'):
                self.assertNotIn('MonsterEvolutionAtlasCache',path.read_text(encoding='utf-8-sig'),str(path))
                self.assertNotIn('MonsterEvolutionAtlasProbe',path.read_text(encoding='utf-8-sig'),str(path))

    def test_drafts_remain_closed(self):
        text = (ROOT/'system/control-center/services/monster_evolution.py').read_text()
        self.assertIn("'runtimeReady': False",text)
        self.assertNotIn('MonsterEvolutionAtlasProbe',(ROOT/'src/server/init.server.luau').read_text())

if __name__ == '__main__': unittest.main()
