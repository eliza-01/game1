
"""Disposable PostgreSQL, actual NPC authoring endpoints and spawn-store guard tests."""
from collections import defaultdict
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
from shutil import copy2
import subprocess
import sys
import tempfile
from threading import Thread

ROOT = Path(os.environ.get('DOT_TEST_CODE_ROOT') or Path(__file__).resolve().parents[2])
SOURCE = Path(os.environ.get('DOT_TEST_SOURCE_ROOT') or ROOT)
sys.path[:0] = [str(ROOT/'system/control-center'), str(SOURCE/'system/verify')]
from api import quest_dialogs, write_world
from localization.postgres_catalog import LocalizationCatalog
from services.quest_dialog_catalog import QuestDialogCatalog
from monster_spawn_store import MonsterSpawnStore
from services.item_catalog import MANIFEST as ITEMS
from studio_economy_isolated import temporary_postgres

QUEST = 'assets/manifests/quest-dialogs.model.json'
SPAWNS = 'assets/manifests/npc-spawns.json'
LOCALE = 'assets/manifests/game-localization.json'
REGISTRY = 'src/server/npc/NpcSpawnRegistry.luau'
LUA_LOCALE = 'src/shared/localization/GameTextCatalog.luau'


def request_body(snap, role_id=None, name_en='Guard', name_ru='Стражник', title_en='North Gate', title_ru='Северные ворота'):
    return {'revision': snap['revision'], 'roleId': role_id, 'nameEn': name_en, 'nameRu': name_ru,
            'titleEn': title_en, 'titleRu': title_ru}


def main():
    report = Path(os.environ['DOT_ROLES_TEST_OUTPUT']) if 'DOT_ROLES_TEST_OUTPUT' in os.environ else None
    with temporary_postgres() as database, tempfile.TemporaryDirectory(prefix='game1-dot-npc-role-api-') as name:
        assert database.port != 43824
        root = Path(name)
        for f in (QUEST, SPAWNS, LOCALE, ITEMS):
            path = root/f
            path.parent.mkdir(parents=True, exist_ok=True)
            copy2(SOURCE/f, path)
        local = LocalizationCatalog(root)
        local.database = database
        local.initialize()
        def bridge(_action, **_kw):
            return {'ok': True}
        spawn = MonsterSpawnStore(root, None, None, bridge, kind='npc')
        spawn.readiness = lambda slug: {'ready': True}
        spawn._monster = lambda slug: {'slug': slug, 'name_en': slug}
        catalog = QuestDialogCatalog(root, local.snapshot, role_localization=local, npc_spawns=spawn)
        def snapshot():
            code, payload = quest_dialogs.read('/api/quest-dialogs', {'quest_dialogs':catalog})
            assert code == 200 and payload['roleEditor'], (code, payload)
            return payload
        def call(route, payload, expected=200):
            result = quest_dialogs.write('/api/quest-dialogs/'+route, lambda: payload, {'quest_dialogs':catalog})
            assert result[0] == expected, result
            return result[1]
        def row(snap, key):
            return next(p for p in snap['rolePlacements'] if p['spawnId']==key)
        def assign(snap, key, role, expected=200):
            return call('roles/assign', {'revision':snap['revision'], 'spawnId':key,
                         'spawnRevision':row(snap,key)['revision'], 'roleId':role}, expected)
        def deletion(spawn_id):
            deps = defaultdict(lambda: None, npc_spawns=spawn)
            code, result = write_world.route('/api/npc-spawns/delete', lambda: {'spawnId':spawn_id}, deps)
            assert code == 200 and result['ok'], (code, result)
            return result
        def collect(folder):
            for f in (QUEST, SPAWNS, LOCALE, REGISTRY, LUA_LOCALE):
                path=folder/f
                path.parent.mkdir(parents=True,exist_ok=True)
                copy2(root/f,path)
        initial = snapshot()
        old_model = catalog.read()
        jimm = next(p for p in initial['rolePlacements'] if p['behaviorRoleId']=='jimm')['spawnId']
        guards = [p for p in initial['rolePlacements'] if p['assetSlug']=='guard_02']
        a,b = (p['spawnId'] for p in guards[:2])
        # Failure after staging locales: no semantic or derived write may stick.
        old = catalog._persist
        catalog._persist = lambda _: (_ for _ in ()).throw(OSError('test projected write failure'))
        call('roles/save', request_body(initial), expected=500)
        catalog._persist = old
        assert snapshot()==initial
        local.verify()
        created = call('roles/save', request_body(initial)); id_a = created['savedRoleId']
        second = call('roles/save', request_body(created, name_ru='',title_en='',title_ru='')); id_b = second['savedRoleId']
        assert id_a!=id_b and second['roles'][id_b]['titleKey']==''
        name_a=second['roles'][id_a]['nameKey']; name_b=second['roles'][id_b]['nameKey']
        assert second['texts'][name_b]['translations']=={'en-us':'Guard'}
        assert second['texts'][name_a]['translations']=={'en-us':'Guard','ru-ru':'Стражник'}
        # A later locale is authored in the existing shared DB, not a local overlay.
        with database.connect() as db:
            db.execute("INSERT INTO game_localization_translations VALUES (%s,'de-de','Wache')",(name_a,))
        local.export()
        edited = call('roles/save', request_body(second,id_a,title_en='East Gate',title_ru='Восточные ворота'))
        assert edited['texts'][name_a]['translations']['de-de']=='Wache'
        local.verify()
        unchanged = call('roles/save', request_body(edited,id_a,title_en='East Gate',title_ru='Восточные ворота'))
        assert unchanged['revision']==edited['revision']
        assert row(unchanged, jimm)['roleId']=='jimm'
        call('roles/save', request_body(initial,id_a), expected=400)
        updated_a = assign(edited,a,id_a)
        assign(edited,a,id_b,400)
        updated_b = assign(updated_a,b,id_b)
        assert row(updated_b,a)['roleId']==id_a and row(updated_b,b)['roleId']==id_b
        assert row(updated_b,jimm)['behaviorRoleId']=='jimm'
        assert (catalog.read()['questDefinitions']==old_model['questDefinitions']
                and catalog.read()['dialogs']==old_model['dialogs'] and catalog.read()['shops']==old_model['shops'])
        if report:
            collect(report/'role-fixture')
        detached = assign(updated_b,a,None)
        assert row(detached,a)['roleId'] is None and row(detached,a)['hasExplicitRole']
        assert row(detached,b)['roleId']==id_b
        # Removing the placement drops the binding, not its reusable role; idempotent on reload.
        deleted = deletion(b)
        assert deleted['ok'] and all(p['spawnId']!=b for p in snapshot()['rolePlacements'])
        assert id_b in snapshot()['roles']
        manifest = json.loads((SOURCE/SPAWNS).read_text(encoding='utf-8'))
        later = spawn.register({**manifest['records'][b], 'roleId':id_a})  # placement path cannot set a role
        assert later['ok'] and row(snapshot(),b)['roleId'] is None
        assign(updated_b,b,id_b,400)
        jimm_disabled = assign(snapshot(),jimm,None)
        assert row(jimm_disabled,jimm)['roleId'] is None and row(jimm_disabled,jimm)['behaviorRoleId']=='jimm'
        if report:
            collect(report/'detached-fixture')
        assert deletion(jimm)['ok']
        assert 'jimm' in snapshot()['roles'] and not snapshot()['shopPublication']['shops']['village_blacksmith']['active']
        assert spawn.register(manifest['records'][jimm])['ok']
        recreated = snapshot()
        assert row(recreated,jimm)['roleId'] is None and row(recreated,jimm)['behaviorRoleId'] is None
        assert not recreated['shopPublication']['shops']['village_blacksmith']['active']
        if report:
            collect(report/'recreated-fixture')
        print('PASS PostgreSQL actual routes: 2 clone roles, same EN text, fallback, preserved later locale, no-op/revision, remove/recreate, legacy shop, rollback')
        js=os.environ.get('DOT_ROLES_BROWSER')
        if not js:
            return

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass
            def output(self, result):
                code, payload = result
                body=json.dumps(payload,ensure_ascii=False).encode()
                self.send_response(code)
                self.send_header('Content-Type','application/json; charset=utf-8')
                self.send_header('Connection','close')
                self.end_headers(); self.wfile.write(body)
            def do_GET(self):
                self.output(quest_dialogs.read(self.path, {'quest_dialogs':catalog}) or (404, {}))
            def do_POST(self):
                self.output(quest_dialogs.write(self.path,lambda:json.loads(self.rfile.read(int(self.headers['content-length']))),
                                                 {'quest_dialogs':catalog}) or (404, {}))
        # Restore starting fixture for browser via *fresh* scratch clone records, never over live files.
        with ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
            Thread(target=server.serve_forever,daemon=True).start()
            environment={**os.environ,'DOT_ROLES_FIXTURE_HTTP':f'http://127.0.0.1:{server.server_port}',
                         'DOT_ROLES_GUARD_A':a, 'DOT_ROLES_GUARD_B':b}
            try:
                subprocess.run(['node',js],env=environment,check=True)
            finally:
                server.shutdown()

if __name__ == '__main__':
    main()

