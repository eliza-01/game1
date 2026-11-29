import importlib.util
import json
from pathlib import Path
from unittest import TestCase
from unittest.mock import patch
from http.server import BaseHTTPRequestHandler, HTTPServer
from threading import Thread

import msgpack

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('rojo_status', ROOT / 'system/tools/rojo_status.py')
rojo = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rojo)
INFO = {'projectName': 'game1', 'sessionId': 'abc', 'serverVersion': '7.7.1'}


class RojoStatus(TestCase):
    def test_msgpack_named_map(self):
        self.assertEqual(rojo.decode_status(msgpack.packb(INFO), 'application/msgpack'), INFO)

    def test_json(self):
        self.assertEqual(rojo.decode_status(json.dumps(INFO).encode(), 'application/json'), INFO)

    def test_invalid(self):
        for payload, kind in [(b'html', 'text/html'), (b'{}', 'application/json'), (b'\xc1', 'application/msgpack')]:
            with self.subTest(kind=kind), self.assertRaises(ValueError):
                rojo.decode_status(payload, kind)

    def test_http_msgpack_bypasses_proxy(self):
        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path != '/api/rojo':
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header('Content-Type', 'application/msgpack')
                self.end_headers()
                self.wfile.write(msgpack.packb(INFO))

            def log_message(self, *_):
                pass

        with HTTPServer(('127.0.0.1', 0), Handler) as server:
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                with patch.dict('os.environ', {'HTTP_PROXY': 'http://127.0.0.1:1', 'NO_PROXY': ''}):
                    self.assertEqual(rojo.read_status(server.server_port), INFO)
            finally:
                server.shutdown()
                thread.join()

    def test_powershell_keeps_owner_guard(self):
        source = (ROOT / 'sync.ps1').read_text().lower()
        self.assertIn('rojo_status.py', source)
        self.assertIn('$info.projectname -eq $name', source)
        self.assertIn('test-rojo-owned $current', source)
        self.assertLess(source.index('if ($healthy -and -not $restart)'), source.index('stop-process'))
