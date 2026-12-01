"""M726: browser deletion requires a live Studio acknowledgement, with rollback."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shutil
import socket
import subprocess
import time
import unittest
from unittest.mock import patch
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

import test_m560_studio_monster_spawns as fixtures
import studio_bridge

ROOT = Path(__file__).resolve().parents[2]


class SpawnDeletion(unittest.TestCase):
    setUp = fixtures.StudioSpawnTests.setUp

    def prepare(self):
        a = self.store.studio_apply(self.payload)['record']
        self.store.studio_apply({**self.payload, 'spawnId': 'spawn-987654321abc'})
        self.request = {'spawnId': a['spawnId'], 'expectedUpdatedAtUtc': a['updatedAtUtc']}
        return self.files()

    def files(self):
        return self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()

    def simulated(self, action, **kwargs):
        self.assertEqual(action, 'database-delete')
        self.assertEqual(kwargs['place_id'], 42)
        result = dict(action=action, entityKind='monster', spawnId=kwargs['spawn_id'], placeId=42,
                      mapKey='main', staged=True, markerCount=1, operationId=kwargs['operation_id'])
        kwargs['commit_result'](result)
        return result

    def test_confirmed_removes_only_requested_zone(self):
        before = self.prepare()
        self.store.bridge = self.simulated
        self.assertTrue(self.store.database_delete(self.request)['ok'])
        self.assertNotEqual(before, self.files())
        for data in self.files():
            self.assertNotIn(self.request['spawnId'].encode(), data)
            self.assertIn(b'spawn-987654321abc', data)
        with self.assertRaises(ValueError):
            self.store.database_delete(self.request)

    def test_offline_stale_and_wrong_ack_never_delete(self):
        before = self.prepare()
        for fail in (lambda *a, **k: (_ for _ in ()).throw(studio_bridge.StudioBridgeError('offline')),
                     lambda *a, **k: {},
                     lambda *a, **k: k['commit_result']({'action':'database-delete','placeId':43,'staged':True}),
                     lambda *a, **k: k['commit_result']({'action':'database-delete','entityKind':'monster','spawnId':k['spawn_id'],'placeId':42,'mapKey':'main','staged':True,'markerCount':0,'operationId':k['operation_id']})):
            self.store.bridge = fail
            with self.assertRaises((ValueError, RuntimeError)):
                self.store.database_delete(self.request)
            self.assertEqual(before, self.files())
        with self.assertRaises(ValueError):
            self.store.database_delete({**self.request, 'expectedUpdatedAtUtc':'stale'})
        self.assertEqual(before, self.files())

    def test_registry_write_failure_rolls_back(self):
        before = self.prepare()
        self.store.bridge = self.simulated
        with patch.object(self.store, '_write_registry', side_effect=OSError('disk error')):
            with self.assertRaises(OSError): self.store.database_delete(self.request)
        self.assertEqual(before, self.files())

    def test_real_bridge_commit_and_reject(self):
        for reject in (False, True):
            with self.subTest(reject=reject):
                # Separate fixture for each run, no mutation of the project.
                before = self.prepare()
                with socket.socket() as sock:
                    sock.bind(('127.0.0.1', 0)); port = sock.getsockname()[1]
                url = f'http://127.0.0.1:{port}'
                headers = {'X-Game1-Token':studio_bridge.TOKEN, 'Content-Type':'application/json'}
                self.store.bridge = studio_bridge.run_monster_spawn_bridge
                with patch.object(studio_bridge, 'PORT', port), ThreadPoolExecutor(max_workers=1) as pool:
                    future = pool.submit(self.store.database_delete, self.request)
                    for attempt in range(100):
                        try:
                            with urlopen(Request(url+'/command', headers=headers), timeout=1) as response:
                                command=json.load(response)
                            break
                        except URLError:
                            if future.done(): future.result()
                            time.sleep(.02)
                    else: self.fail('Bridge did not start')
                    self.assertEqual(before,self.files())
                    result={**command,'staged':True,'markerCount':1}
                    if reject: result['placeId']=43
                    req=Request(url+'/monster-spawn-result', data=json.dumps(result).encode(),headers=headers)
                    if reject:
                        with self.assertRaises(HTTPError) as err: urlopen(req, timeout=5)
                        self.assertEqual(err.exception.code,409)
                        err.exception.close()
                        with self.assertRaises(studio_bridge.StudioBridgeError): future.result(timeout=5)
                        self.assertEqual(before,self.files())
                    else:
                        with urlopen(req,timeout=5) as response: self.assertEqual(response.status,200)
                        self.assertTrue(future.result(timeout=5)['ok'])
                        self.assertNotIn(self.request['spawnId'].encode(),self.files()[0])
                # Remove the second fixture zone for the next iteration.
                catalog=self.store._load()
                catalog['records'].clear(); self.store._commit(catalog)

    def test_real_bridge_no_studio(self):
        before = self.prepare()
        with socket.socket() as sock:
            sock.bind(('127.0.0.1', 0)); port = sock.getsockname()[1]
        def short_bridge(action, **kwargs):
            kwargs['timeout_seconds'] = .05
            return studio_bridge.run_monster_spawn_bridge(action, **kwargs)
        self.store.bridge = short_bridge
        with patch.object(studio_bridge, 'PORT', port):
            with self.assertRaises(studio_bridge.StudioBridgeError): self.store.database_delete(self.request)
        self.assertEqual(before, self.files())

    @unittest.skipUnless(shutil.which('texlua'), 'Lua interpreter not installed')
    def test_studio_staging(self):
        subprocess.run(['texlua',str(ROOT/'system/verify/spawn_deletion_m726.lua'),str(ROOT)],check=True)

    def test_wiring(self):
        ui=(ROOT/'system/control-center/static/game-balance.js').read_text(encoding='utf-8')
        self.assertIn('/api/monster-spawns/database-delete',ui)
        self.assertIn('if(busy||spawnChanges.has(r.spawnId))return',ui)
        self.assertLess(ui.index("if(!result.ok||result.spawnId!==r.spawnId)"),ui.index('spawnData.records=spawnData.records.filter'))
        self.assertIn('/api/monster-spawns/database-delete',(ROOT/'system/control-center/api/write_world.py').read_text(encoding='utf-8'))
