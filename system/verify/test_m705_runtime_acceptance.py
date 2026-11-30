from pathlib import Path
import importlib.util
import io
import json
import shutil
import subprocess
import tempfile
import unittest
import zipfile

ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location('qa_export',ROOT/'system/tools/export_runtime_acceptance.py')
exporter=importlib.util.module_from_spec(spec); spec.loader.exec_module(exporter)
KEY='12345678123412341234123456789012'
CODE='123:'+KEY

def report():
    return {'schema':1,'key':KEY,'code':CODE,'universeId':123,'placeId':456,'placeVersion':7,'jobId':'same','runtimeVersion':'test','cases':[{'id':'idle','verdict':'PASS','client':{'performance':{'seconds':30,'heartbeat':{'meanMs':16.7,'maxMs':50}},'logs':{'rows':[{'at':1000,'kind':'MessageOutput','message':'[game1] client'}],'counts':{'native':1}},'before':{'stats':{'memoryMb':100}},'after':{'stats':{'memoryMb':101},'lod':{'runtimeManifest':True}},'durationSufficient':True},'server':{'logs':{'rows':[{'at':999,'kind':'MessageOutput','message':'[game1] server'}]},'heartbeat':{'count':2,'sumMs':40,'maxMs':22}}}]}

class AcceptanceM705(unittest.TestCase):
    def test_service_lifecycle_and_log_cap(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('No Lua CLI')
        subprocess.run([lua,'system/verify/runtime_acceptance_m705.lua'],cwd=ROOT,check=True,timeout=15)
    def test_open_cloud_read_only(self):
        class Opener:
            def open(self,request,timeout):
                assert request.get_method()=='GET' and request.get_header('X-api-key')=='secret'
                assert request.full_url==f'https://apis.roblox.com/cloud/v2/universes/123/data-stores/Game1RuntimeAcceptanceV1/scopes/global/entries/{KEY}'
                return io.BytesIO(json.dumps({'value':report()}).encode())
        self.assertEqual(exporter.fetch(CODE,'secret',Opener()),report())
        for invalid in ('http://anything', '123:../../key', '0:'+KEY,'123:bad'):
            with self.assertRaises(ValueError): exporter.parse_code(invalid)
    def test_zip_contains_raw_and_combined_console(self):
        with tempfile.TemporaryDirectory() as folder:
            path=exporter.export([report()],Path(folder)/'report.zip')
            with zipfile.ZipFile(path) as z:
                self.assertEqual(json.loads(z.read(f'reports/{KEY}.json')),report())
                console=z.read(f'console/{KEY}.txt').decode()
                self.assertLess(console.index('[game1] server'),console.index('[game1] client'))
                summary=z.read('summary.txt').decode()
                self.assertIn('NOT RUN:',summary)
                self.assertIn('memory MB: 100 -> 101',summary)
                self.assertNotIn('secret',summary)
    def test_no_second_profiler_and_no_gameplay_mutation(self):
        def read(p): return (ROOT/p).read_text()
        client=read('src/client/dev/RuntimeAcceptanceCapture.luau')
        self.assertIn('Probe.Start()',client)
        self.assertIn('Probe.Finish()',client)
        self.assertIn('Streamer.StartDiagnostics()',client)
        self.assertNotIn('Heartbeat:Connect',client)
        self.assertNotIn('LoadAnimation',client)
        server=read('src/server/dev/RuntimeAcceptanceService.luau')
        self.assertIn('not Debug.ServerAllowed(player)',server)
        self.assertNotIn('RuntimeAcceptanceAccess',server)
        self.assertFalse((ROOT/'src/server/dev/RuntimeAcceptanceAccess.luau').exists())
        self.assertIn('DataStores:GetDataStore(Protocol.Store):SetAsync(s.report.key,s.report)',server)
        self.assertIn('RunService:IsStudio()',server)
        self.assertIn('Players.PlayerRemoving',server)
        self.assertIn('Protocol.MaxClientBytes',server)
        self.assertIn('Protocol.MaxCaseBytes',server)
        self.assertNotIn('FireAllClients',server)
        self.assertNotIn('SetAttribute',server)
        self.assertIn('if not RunService:IsStudio() and not PerformanceProbe.IsCapturing()',read('src/client/character/animation/CharacterAnimationController.luau'))
        for case in exporter.CASE_IDS:
            self.assertIn(f'id="{case}"',read('src/shared/dev/RuntimeAcceptanceProtocol.luau'))

if __name__=='__main__': unittest.main()
