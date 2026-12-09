"""M796a: volume store lifecycle, real loopback bridge and marker contract."""
import concurrent.futures
import json
from pathlib import Path
import socket
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
from urllib.request import Request, urlopen
from urllib.error import HTTPError, URLError

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
import studio_bridge
from location_store import LocationStore

PARTS = [dict(shape="Block", size=[10,20,10], worldCFrame=[0,2,0,1,0,0,0,1,0,0,0,1])]


class ZoneStoreTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(); self.addCleanup(tmp.cleanup)
        self.calls = []
        self.fail = None
        self.store = LocationStore(Path(tmp.name), self.bridge)

    def bridge(self, action, **kw):
        self.calls.append((action, kw))
        if self.fail == action:
            raise studio_bridge.StudioBridgeError('Studio offline')
        if self.fail == 'unconfirmed':
            return {}
        return dict(placeId=42, parts=PARTS, captured=True, synchronized=True,
                    markerPath='Workspace.system.Game1Authoring.Locations.zone', deleted=False,
                    syncedLocationIds=[r['locationId'] for r in kw.get('records', [])])

    def new(self):
        draft = self.store.capture({'name': 'Forest'})['draft']
        self.assertEqual(self.store.snapshot()['recordCount'], 0)
        self.assertEqual(draft['placeId'], 42)
        return draft

    def test_capture_save_select_restore_delete(self):
        draft = self.new()
        row = self.store.register(draft)['record']
        self.assertEqual(row['syncState'], 'synced')
        self.assertTrue(self.store.validate()['registryCurrent'])
        self.store.select(row)
        self.assertEqual(self.calls[-1][1]['place_id'], 42)
        self.assertEqual(self.store.restore()['recordCount'], 1)
        self.store.delete(row)
        self.assertEqual(self.calls[-1][1]['place_id'], 42)
        self.assertEqual(self.store.snapshot()['recordCount'], 0)
        self.assertTrue(self.store.validate()['registryCurrent'])

    def test_failed_delete_keeps_manifest_and_registry_retry_is_safe(self):
        row = self.store.register(self.new())['record']
        before = (self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes())
        for fail in ('delete', 'unconfirmed'):
            self.fail = fail
            with self.assertRaises((ValueError, studio_bridge.StudioBridgeError)):
                self.store.delete(row)
            self.assertEqual(before, (self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()))
        self.fail = None
        self.assertTrue(self.store.delete(row)['ok'])

    def test_save_unchanged_rechecks_studio_and_recovers_stale(self):
        draft = self.new()
        self.fail = 'unconfirmed'
        self.assertEqual(self.store.register(draft)['record']['syncState'], 'error')
        self.fail = None
        self.assertEqual(self.store.register(draft)['record']['syncState'], 'synced')
        self.fail = 'upsert'
        self.assertEqual(self.store.register(draft)['record']['syncState'], 'error')
        self.assertEqual([a for a, _ in self.calls].count('upsert'), 3)

    def test_invalid_volume_never_commits(self):
        draft = self.new(); draft['parts'] = []
        with self.assertRaises(ValueError):
            self.store.register(draft)
        self.assertEqual(self.store.snapshot()['recordCount'], 0)
        self.assertTrue(self.store.validate()['registryCurrent'])


class LoopbackTest(unittest.TestCase):
    def test_real_transport_rejects_mismatched_results(self):
        with socket.socket() as sock:
            sock.bind(('127.0.0.1', 0)); port = sock.getsockname()[1]
        loc = 'location-123456789abc'
        def request(path, data=None):
            req = Request(f'http://127.0.0.1:{port}'+path,
                          data=None if data is None else json.dumps(data).encode(),
                          headers={'X-Game1-Token': studio_bridge.TOKEN, 'Content-Type':'application/json'})
            try:
                with urlopen(req, timeout=2) as res:
                    return res.status, json.load(res)
            except HTTPError as exc:
                return exc.code, json.load(exc)
        with patch.object(studio_bridge, 'PORT', port), concurrent.futures.ThreadPoolExecutor() as pool:
            future = pool.submit(studio_bridge.run_location_authoring_bridge, 'delete',
                                 operation_id='zone-test', location_id=loc, place_id=42, timeout_seconds=5)
            for _ in range(100):
                try:
                    status, cmd = request('/command'); break
                except URLError:
                    time.sleep(.02)
            else:
                self.fail('Bridge did not listen')
            self.assertEqual(status, 200)
            self.assertEqual(request('/command')[0], 409)
            reply = {**cmd, 'synchronized':True, 'deleted':False}
            for delta in ({'action':'upsert'}, {'locationId':'location-999999999999'},
                          {'placeId':41}, {'operationId':'other'}, {'schemaVersion':1},
                          {'synchronized':False}):
                self.assertEqual(request('/location-authoring-result', {**reply, **delta})[0], 400)
                self.assertFalse(future.done())
            self.assertEqual(request('/location-authoring-result', reply)[0], 200)
            self.assertEqual(future.result(timeout=3), reply)


class PluginContract(unittest.TestCase):
    def test_capture_and_delete_contract(self):
        modules = ROOT/'system/studio-plugin/modules'
        visibility = (modules/'StudioMarkerVisibility.luau').read_text(encoding='utf8')
        commands = (modules/'LocationCommands.luau').read_text(encoding='utf8')
        self.assertIn('Game1LocationMarker', visibility)
        self.assertNotIn('PreviewForLocationId', visibility)
        self.assertIn('Selection:Get()', commands)
        self.assertIn('item.CFrame:GetComponents()', commands)
        self.assertNotIn('plugin:Activate', commands)
        delete = commands.split('elseif action == "delete" then',1)[1].split('elseif action == "sync"',1)[0]
        self.assertIn('SystemFolders.Plan(Workspace)', delete)
        self.assertIn('clearCopies(', delete)
        self.assertNotIn('locationFolder()', delete)
        self.assertIn('expectedPlaceId > 0 and expectedPlaceId ~= game.PlaceId', commands)


if __name__ == '__main__': unittest.main()
