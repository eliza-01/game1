"""Loopback regression for source reload and draining active HTTP requests."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from urllib.error import HTTPError, URLError
from urllib.request import urlopen


ROOT = Path(__file__).resolve().parents[2]
FIXTURE = '''
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from host_agent_lifecycle import AgentServer, source_snapshot, supervise

if sys.argv[1:] == ['--supervise']:
    supervise(Path(__file__))
else:
    baseline = source_snapshot()
    from revision import VALUE
    directory = Path(__file__).parent
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == '/slow':
                (directory / 'started').touch()
                while not (directory / 'release').exists():
                    time.sleep(0.05)
            stale = self.server.stale_for_build(self.path)
            self.send_response(409 if stale else 200)
            self.end_headers()
            self.wfile.write(VALUE.encode())
    with AgentServer(('127.0.0.1', int((directory / 'port').read_text())), Handler, baseline) as server:
        server.serve_worker()
'''


class HostAgentLifecycle(unittest.TestCase):
    def test_reload_waits_for_request_and_rejects_stale_build(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            shutil.copyfile(ROOT / 'system/control-center/host_agent_lifecycle.py', root / 'host_agent_lifecycle.py')
            script = root / 'fake_agent.py'
            script.write_text(FIXTURE, encoding='utf-8')
            module = root / 'revision.py'
            module.write_text("VALUE = 'first'\n", encoding='utf-8')
            # Anchor both equal-length revisions in the same integer second.
            stamp = int(time.time()) * 1_000_000_000
            os.utime(module, ns=(stamp, stamp))
            with socket.socket() as reservation:
                reservation.bind(('127.0.0.1', 0))
                port = reservation.getsockname()[1]
            (root / 'port').write_text(str(port), encoding='ascii')

            def read(path='/'):
                with urlopen(f'http://127.0.0.1:{port}{path}', timeout=10) as response:
                    return response.read().decode()

            def wait_for(predicate):
                deadline = time.monotonic() + 10
                while time.monotonic() < deadline:
                    try:
                        if predicate():
                            return
                    except (URLError, ConnectionError):
                        pass
                    time.sleep(0.05)
                self.fail('Timed out waiting for the Host Agent')

            with subprocess.Popen([sys.executable, str(script), '--supervise']) as supervisor:
                try:
                    wait_for(lambda: read() == 'first')
                    with ThreadPoolExecutor(max_workers=1) as request:
                        slow = request.submit(read, '/slow')
                        try:
                            wait_for((root / 'started').exists)
                            module.write_text("VALUE = 'fresh'\n", encoding='utf-8')
                            os.utime(module, ns=(stamp, stamp + 100_000_000))
                            with self.assertRaises(HTTPError) as rejected:
                                read('/api/lod-manager/preflight')
                            self.assertEqual(rejected.exception.code, 409)
                            with rejected.exception:
                                pass
                            time.sleep(2.5)
                            self.assertFalse(slow.done())
                            with self.assertRaises((URLError, ConnectionError)):
                                read()
                        finally:
                            (root / 'release').touch()
                        self.assertEqual(slow.result(timeout=10), 'first')
                    wait_for(lambda: read('/api/lod-manager/preflight') == 'fresh')
                finally:
                    supervisor.terminate()
                    supervisor.wait(timeout=10)
