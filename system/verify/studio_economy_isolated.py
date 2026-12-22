"""Loopback-only Studio fixture on its own disposable PostgreSQL container."""
import argparse
from contextlib import contextmanager
import getpass
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
from threading import Thread
import time
from urllib.error import HTTPError
from urllib.request import ProxyHandler, Request, build_opener
from uuid import UUID, uuid4

import psycopg
from psycopg.rows import dict_row

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from api.economy_runtime import PREFIX, dispatch
from services.economy_catalog import EconomyCatalog
from services.economy_inventory import EconomyInventory
from services.economy_postgres import EconomyDatabase
from services import item_catalog

HOST, HTTP_PORT = '127.0.0.1', 43825
DB_NAME = 'game1_studio_fixture'
DB_USER = 'game1_fixture'
SECRET_NAME = 'GAME1_ISOLATED_ECONOMY_TOKEN'


class FixtureDatabase(EconomyDatabase):
    def __init__(self, port, password):
        super().__init__(ROOT)
        if port in (43821, 43824, HTTP_PORT) or not 1 <= port <= 65535:
            raise RuntimeError('Refusing to use a shared service port')
        self.port = port
        self.password = password

    def connect(self):
        # No DSN argument, environment override, or fallback to the user's database.
        return psycopg.connect(host=HOST, port=self.port, dbname=DB_NAME, user=DB_USER,
                               password=self.password, connect_timeout=3, row_factory=dict_row)


def docker(*command, env=None):
    # This fixture is local even if the desktop has a remote Docker context configured.
    env = dict(os.environ if env is None else env)
    env.pop('DOCKER_HOST', None)
    env.pop('DOCKER_CONTEXT', None)
    endpoint = 'npipe:////./pipe/docker_engine' if os.name == 'nt' else 'unix:///var/run/docker.sock'
    return subprocess.run(['docker', '--host', endpoint, *command], env=env, check=True,
                          capture_output=True, text=True, timeout=30).stdout.strip()


@contextmanager
def temporary_postgres():
    password = secrets.token_urlsafe(32)
    name = 'game1-studio-economy-' + uuid4().hex
    env = dict(os.environ, POSTGRES_PASSWORD=password)
    container = docker('run', '--detach', '--rm', '--pull', 'never', '--name', name,
                       '--publish', f'{HOST}::5432', '--tmpfs', '/var/lib/postgresql/data:rw,nosuid,size=192m',
                       '--env', 'POSTGRES_PASSWORD', '--env', f'POSTGRES_DB={DB_NAME}',
                       '--env', f'POSTGRES_USER={DB_USER}', 'postgres:17', env=env)
    if not re.fullmatch(r'[0-9a-f]{64}', container):
        raise RuntimeError(f'Cannot verify identity of temporary container {name}')
    try:
        binding = docker('port', container, '5432/tcp')
        match = re.fullmatch(r'127\.0\.0\.1:(\d+)', binding)
        if not match:
            raise RuntimeError('Temporary PostgreSQL is not exclusively bound to IPv4 loopback')
        database = FixtureDatabase(int(match[1]), password)
        deadline = time.monotonic() + 35
        while True:
            try:
                with database.connect() as db:
                    if db.info.dbname != DB_NAME:
                        raise RuntimeError('Unexpected fixture database')
                break
            except psycopg.OperationalError:
                if time.monotonic() >= deadline:
                    raise RuntimeError('Temporary PostgreSQL did not become ready') from None
                time.sleep(0.25)
        yield database
    finally:
        # Only the full ID returned by this invocation is eligible for cleanup.
        docker('stop', '--time', '3', container)


class FixtureHTTP(ThreadingHTTPServer):
    allow_reuse_address = False
    allow_reuse_port = False
    daemon_threads = True

    def server_bind(self):
        if hasattr(socket, 'SO_EXCLUSIVEADDRUSE'):
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        super().server_bind()


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(4)
        super().setup()

    def log_message(self, *_):
        pass

    def reply(self, status, payload):
        encoded = json.dumps(payload, ensure_ascii=False).encode('utf-8')
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(encoded)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(encoded)

    def do_POST(self):
        supplied = self.headers.get('Authorization', '').encode('utf-8')
        if self.client_address[0] != HOST or not hmac.compare_digest(supplied, self.server.authorization):
            return self.reply(401, {'error': 'unauthorized'})
        allowed = {PREFIX + 'inventory'}
        if self.server.self_test:
            allowed.add(PREFIX + 'adjust')
        if self.path not in allowed:
            return self.reply(404, {'error': 'not supported in this fixture'})
        try:
            length = int(self.headers.get('Content-Length', '0'))
            if not 0 < length <= 32768:
                return self.reply(413, {'error': 'invalid request size'})
            payload = json.loads(self.rfile.read(length))
            if not self.server.self_test and payload != self.server.owner:
                return self.reply(403, {'error': 'fixture_owner_mismatch'})
            status, result = dispatch(self.path, payload, self.server.inventory)
        except (ValueError, KeyError, TypeError):
            return self.reply(400, {'error': 'invalid request'})
        except (OSError, psycopg.Error):
            return self.reply(503, {'error': 'fixture unavailable'})
        return self.reply(status, result)


def seed_catalog(scratch, database):
    projection = item_catalog.ItemCatalog(ROOT).load()
    templates = [row for row in projection['items'] if not row.get('retired')]
    wood = next(row for row in templates if row['slug'] == 'wood')
    axe = next((row for row in templates if row.get('modelSlug') == 'newbie_axe'
                and row.get('balanceId') == 'weapon_035'), None)
    if axe is None:
        axe = dict(id=max(row['id'] for row in templates) + 1, slug='studio_preview_axe',
                   name='Studio preview axe', description='Disposable Studio fixture', kind='tool',
                   subtype='equipment', iconKey='newbie_axe', weightGrams=1, referencePrice=0, maxStack=1,
                   modelSlug='newbie_axe', balanceId='weapon_035',
                   permissions={flag: False for flag in item_catalog.FLAGS})
        templates.append(axe)
    manifest = scratch / item_catalog.MANIFEST
    manifest.parent.mkdir(parents=True)
    manifest.write_text(item_catalog.encoded(dict(projection, items=templates)), encoding='utf-8')
    config = scratch / 'config/balance/gameplay.json'
    config.parent.mkdir(parents=True)
    shutil.copyfile(ROOT / 'config/balance/gameplay.json', config)
    registry = scratch / 'src/shared/balance/BalanceRegistry.luau'
    registry.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / 'src/shared/balance/BalanceRegistry.luau', registry)
    catalog = EconomyCatalog(scratch, None)
    catalog.database = database
    catalog.initialize()
    return wood['id'], axe['id']


def grant_payload(owner, ids):
    wood, axe = ids
    return {'operationId': str(uuid4()), 'source': 'fixture:studio-isolated', 'owner': owner, 'take': [],
            'give': [{'itemId': wood, 'quantity': 5}, {'itemId': axe, 'quantity': 2}]}


def verify_http(server, token, owner, ids, fixture_output):
    opener = build_opener(ProxyHandler({}))
    worker = Thread(target=server.serve_forever, daemon=True)
    worker.start()

    def post(path, payload, authentic=True):
        headers = {'Content-Type': 'application/json'}
        if authentic:
            headers['Authorization'] = 'Bearer ' + token
        request = Request(f'http://{HOST}:{HTTP_PORT}{PREFIX}{path}',
                          data=json.dumps(payload).encode('utf-8'), headers=headers, method='POST')
        try:
            with opener.open(request, timeout=5) as response:
                return response.status, json.load(response)
        except HTTPError as error:
            with error:
                return error.code, json.load(error)

    try:
        assert post('inventory', owner, authentic=False)[0] == 401
        assert post('inventory', owner) == (200, {'revision': 0, 'items': []})
        operation = grant_payload(owner, ids)
        code, result = post('adjust', operation)
        assert code == 200 and result['ok']
        assert post('adjust', operation) == (200, result)
        code, reopened = post('inventory', owner)
        assert code == 200 and reopened == result['inventories'][owner['characterId']]
        assert reopened['revision'] == 1
        wood, axe = ids
        stacks = [row for row in reopened['items'] if row['itemId'] == wood]
        gear = [row for row in reopened['items'] if row['itemId'] == axe]
        assert [(row['quantity'], row['instanceId']) for row in stacks] == [(5, None)]
        assert len(gear) == 2 and all(row['quantity'] == 1 and UUID(row['instanceId']) for row in gear)
        assert len({row['instanceId'] for row in gear}) == 2
        stranger = dict(owner, accountId=owner['accountId'] + 1)
        assert post('inventory', stranger)[0] == 403  # PostgreSQL's ownership check.
        server.self_test = False  # Exercise the exact server policy used by Studio Play.
        assert post('adjust', operation)[0] == 404
        assert post('inventory', stranger)[0] == 403
        assert post('inventory', owner) == (200, reopened)
        if fixture_output:
            # Optional, contains only disposable test facts (never any token).
            with fixture_output.open('x', encoding='utf-8') as file:
                json.dump({'owner': owner, 'snapshot': reopened, 'gearId': axe, 'woodId': wood}, file)
        print(f'PASS: authenticated loopback {HTTP_PORT} -> disposable PostgreSQL; stack, unique instances, replay, reopen and owner check.')
    finally:
        server.shutdown()
        worker.join(timeout=5)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--self-test', action='store_true')
    mode.add_argument('--serve', action='store_true')
    parser.add_argument('--account-id', type=int)
    parser.add_argument('--character-id')
    parser.add_argument('--fixture-output', type=Path, help='Optional new file for non-secret self-test snapshot')
    args = parser.parse_args()
    if args.self_test:
        if not __debug__:
            parser.error('Self-test requires assertions; do not use python -O')
        if args.account_id is not None or args.character_id is not None:
            parser.error('Self-test uses a disposable identity')
        token = secrets.token_urlsafe(32)
        owner = {'accountId': 12, 'characterId': str(uuid4())}
    else:
        if args.fixture_output is not None or not args.account_id or not 1 <= args.account_id < 2**53:
            parser.error('Serve requires a positive --account-id and a saved --character-id')
        try:
            character = args.character_id if args.character_id == 'legacy' else str(UUID(args.character_id or ''))
        except (ValueError, TypeError):
            parser.error('Serve requires a saved --character-id (UUID or legacy)')
        owner = {'accountId': args.account_id, 'characterId': character}
        token = getpass.getpass(f'{SECRET_NAME} (disposable Local Secret): ')
        if len(token) < 24 or not all(33 <= ord(c) <= 126 for c in token):
            parser.error('Use a new printable secret of at least 24 characters without spaces')

    with FixtureHTTP((HOST, HTTP_PORT), Handler) as server, temporary_postgres() as database:
        with tempfile.TemporaryDirectory(prefix='game1-studio-isolated-') as working:
            scratch = Path(working)
            ids = seed_catalog(scratch, database)
            server.authorization = ('Bearer ' + token).encode('ascii')
            server.inventory = EconomyInventory(database, capacity=30)
            server.self_test, server.owner = args.self_test, owner
            if args.self_test:
                verify_http(server, token, owner, ids, args.fixture_output)
                return
            status, seeded = dispatch(PREFIX + 'adjust', grant_payload(owner, ids), server.inventory)
            if status != 200 or not seeded['ok']:
                raise RuntimeError('Could not seed disposable inventory')
            print(f'Isolated read-only fixture ready at http://{HOST}:{HTTP_PORT}{PREFIX}', flush=True)
            print(f'Temporary Items projection (temporary Place/source copy only): {scratch}', flush=True)
            print('Ctrl+C to stop only this fixture and remove its temporary data.', flush=True)
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass


if __name__ == '__main__':
    main()
