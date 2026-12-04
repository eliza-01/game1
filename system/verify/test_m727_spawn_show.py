"""Read-only Database Show, strict Studio identity and UI wiring."""
from pathlib import Path
import shutil
import subprocess
import unittest
from concurrent.futures import ThreadPoolExecutor
import json
import socket
import time
from unittest.mock import patch
from urllib.request import Request, urlopen
from urllib.error import URLError
import test_m560_studio_monster_spawns as fixtures
import studio_bridge

ROOT = Path(__file__).resolve().parents[2]

class SpawnShow(unittest.TestCase):
    setUp = fixtures.StudioSpawnTests.setUp

    def prepare(self):
        self.record = self.store.studio_apply(self.payload)['record']
        self.store.studio_apply({**self.payload, 'spawnId':'spawn-987654321abc'})
        self.args = {'spawnId': self.record['spawnId']}
        return self.files()

    def files(self):
        return self.store.manifest_path.read_bytes(), self.store.registry_path.read_bytes()

    def ack(self, action, **kwargs):
        self.assertEqual(action, 'select')
        self.assertEqual(kwargs['spawn_id'], self.record['spawnId'])
        self.assertEqual(kwargs['place_id'], 42)
        self.assertEqual(kwargs['map_key'], 'main')
        return dict(action=action, operationId=kwargs['operation_id'], spawnId=kwargs['spawn_id'],
                    placeId=42, mapKey='main', entityKind='monster', selected=True, markerPath='Workspace.system.Game1Authoring.MonsterSpawns.Toad')

    def test_select_and_reject_bad_ack_without_writes(self):
        before = self.prepare()
        self.store.bridge = self.ack
        self.assertTrue(self.store.select(self.args)['ok'])
        for bad in ({'placeId':43}, {'mapKey':'other'}, {'spawnId':'spawn-other'}, {'selected':False},
                    {'entityKind':'npc'}, {'markerPath':''}, {'operationId':'old'}, {'action':'delete'}):
            with self.subTest(bad=bad):
                self.store.bridge = lambda *a, **k: {**self.ack(*a, **k), **bad}
                with self.assertRaises(RuntimeError): self.store.select(self.args)
                self.assertEqual(before, self.files())
        with self.assertRaises(ValueError): self.store.select({'spawnId':'missing'})
        def offline(*a, **k): raise studio_bridge.StudioBridgeError('offline')
        self.store.bridge = offline
        with self.assertRaises(studio_bridge.StudioBridgeError): self.store.select(self.args)
        self.assertEqual(before, self.files())

    def test_real_bridge(self):
        before = self.prepare()
        self.store.bridge = studio_bridge.run_monster_spawn_bridge
        with socket.socket() as sock:
            sock.bind(('127.0.0.1',0)); port = sock.getsockname()[1]
        url=f'http://127.0.0.1:{port}'; headers={'X-Game1-Token':studio_bridge.TOKEN, 'Content-Type':'application/json'}
        with patch.object(studio_bridge,'PORT',port), ThreadPoolExecutor(max_workers=1) as pool:
            future=pool.submit(self.store.select,self.args)
            for _ in range(100):
                try:
                    with urlopen(Request(url+'/command',headers=headers),timeout=1) as response: command=json.load(response)
                    break
                except URLError:
                    if future.done(): future.result()
                    time.sleep(.02)
            else: self.fail('Bridge did not start')
            self.assertEqual((command['action'],command['placeId'],command['mapKey'],command['spawnId']),('select',42,'main',self.args['spawnId']))
            result={**command,'selected':True,'markerPath':'Workspace.system.Game1Authoring.MonsterSpawns.Toad'}
            with urlopen(Request(url+'/monster-spawn-result',headers=headers,data=json.dumps(result).encode()),timeout=5) as response:
                self.assertEqual(response.status,200)
            self.assertTrue(future.result(timeout=5)['ok'])
        self.assertEqual(before,self.files())

    @unittest.skipUnless(shutil.which('texlua'), 'Lua interpreter not installed')
    def test_studio_lookup_and_focus(self):
        subprocess.run(['texlua',str(ROOT/'system/verify/spawn_show_m727.lua'),str(ROOT)],check=True)

    def test_wiring(self):
        ui=(ROOT/'system/control-center/static/game-balance.js').read_text(encoding='utf-8')
        self.assertIn("show.onclick=()=>showSpawnZone(r)",ui)
        show=ui.split('async function showSpawnZone(r)',1)[1].split('async function deleteSpawnZone',1)[0]
        self.assertIn('/api/monster-spawns/select',show)
        self.assertNotIn('spawnChanges.clear()',show)
        self.assertIn('/api/monster-spawns/select',(ROOT/'system/control-center/api/write_world.py').read_text(encoding='utf-8'))
        commands=(ROOT/'system/studio-plugin/modules/StudioActorSpawnCommands.luau').read_text(encoding='utf-8')
        self.assertIn('SpawnSelection.find(folder, data)',commands)
        self.assertIn('Stop Play before showing zones',commands)
        self.assertIn('Open the zone\'s Place before showing',commands)
