"""Real Windows Rojo exit/restart, file watch, and shutdown using a scratch project."""
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from urllib.request import build_opener, ProxyHandler

try:
    import msgpack
except ImportError:
    msgpack = None

ROOT = Path(__file__).resolve().parents[2]
SUPERVISOR = ROOT / 'system/tools/rojo_supervisor.py'
NOWINDOW = 0x08000000


def until(read, timeout=18):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            result = read()
            if result:
                return result
        except (OSError, ValueError):
            pass
        time.sleep(.09)
    raise AssertionError('No matching state before timeout')


def wire(opener, port, path):
    with opener.open(f'http://127.0.0.1:{port}/api/{path}', timeout=.7) as response:
        payload = response.read()
        return (msgpack.unpackb(payload, raw=False) if response.headers.get_content_type() == 'application/msgpack'
                else json.loads(payload))


def source_in(read_response, expected):
    return any(row.get('Properties', row.get('properties', {})).get('Source') in (expected, {'String': expected})
               or expected in json.dumps(row.get('Properties', row.get('properties', {})))
               for row in read_response.get('instances', {}).values())


@unittest.skipUnless(os.name == 'nt' and msgpack, 'Windows and existing msgpack required')
class SupervisedRojo(unittest.TestCase):
    def test_owned_exit_watches_windows_files_and_stops_cleanly(self):
        outer = (ROOT / '.control-center').resolve()
        with tempfile.TemporaryDirectory(prefix='rojo-supervisor-', dir=outer) as temp:
            path = Path(temp).resolve()
            self.assertTrue(path.is_relative_to(outer))
            project = path / 'default.project.json'
            project.write_text(json.dumps({'name':'eyesland-rojo-fixture', 'tree':{'$className':'DataModel',
                'ReplicatedStorage':{'$className':'ReplicatedStorage', 'Probe':{'$path':'probe.luau'}}}}), encoding='utf-8')
            source = path / 'probe.luau'
            source.write_text('return "before"', encoding='utf-8')
            foreign = socket.socket()
            foreign.bind(('127.0.0.1', 0))
            foreign.listen(2)
            port = foreign.getsockname()[1]
            self.assertNotEqual(port, 34872)
            self.assertNotEqual(port, 34882)
            opener = build_opener(ProxyHandler({}))
            pid_path = path / '.control-center' / f'rojo-managed-{port}.pid'
            log_path = pid_path.with_suffix('.log')
            args = [sys.executable, '-B', str(SUPERVISOR)]
            tail = [str(project), str(port)]
            def current():
                return json.loads(pid_path.read_text(encoding='ascii'))
            def invoke(action):
                return subprocess.run([*args,action,*tail], check=True, timeout=16, capture_output=True,
                                      text=True, creationflags=NOWINDOW)
            def info():
                return wire(opener, port, 'rojo')
            def run():
                return subprocess.Popen([*args,'run',*tail], close_fds=True, creationflags=NOWINDOW,
                                        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            supervisor = run()
            try:
                until(lambda:log_path.exists() and 'leaving its listener alone' in log_path.read_text(encoding='utf-8'))
                # An unrelated listener is not stopped/adopted; duplicate managed launches are refused.
                self.assertEqual(current()['supervisorPid'],supervisor.pid)
                self.assertIsNone(current()['childPid'])
                attempt = subprocess.run([*args,'run',*tail], capture_output=True, text=True, timeout=8,
                                         creationflags=NOWINDOW)
                self.assertNotEqual(attempt.returncode,0)
                self.assertIn('Another supervisor already owns port',attempt.stderr)
                self.assertEqual(foreign.getsockname()[1],port)
                foreign.close()
                one = until(info)
                self.assertEqual(one['projectName'],'eyesland-rojo-fixture')
                self.assertEqual(one['serverVersion'],'7.7.1')
                child = current()['childPid']
                def read():
                    return wire(opener,port,'read/'+one['rootInstanceId'])
                self.assertTrue(source_in(read(),'return "before"'))
                # Test both writable-close saves and metadata events from replace-style generators.
                source.write_text('return "windows-write"', encoding='utf-8')
                until(lambda: source_in(read(),'return "windows-write"'))
                staged = source.with_suffix('.tmp')
                staged.write_text('return "windows-replace"', encoding='utf-8')
                staged.replace(source)
                until(lambda: source_in(read(),'return "windows-replace"'))
                self.assertIsInstance(child,int)
                self.assertEqual(current()['supervisorPid'],supervisor.pid)
                os.kill(child, signal.SIGTERM)
                exited_at = time.monotonic()
                def replacement():
                    second=info()
                    return second if second['sessionId'] != one['sessionId'] else None
                second=until(replacement)
                self.assertGreaterEqual(time.monotonic()-exited_at,1.8)
                self.assertIn('retry in 2s.', log_path.read_text(encoding='utf-8'))
                self.assertEqual(second['projectName'],one['projectName'])
                self.assertEqual(second['protocolVersion'],one['protocolVersion'])
                self.assertNotEqual(current()['childPid'],child)
                invoke('stop')
                self.assertEqual(supervisor.wait(timeout=8),0)
                self.assertFalse(pid_path.exists())
                result = json.loads(invoke('status').stdout)
                self.assertFalse(result['managed'])
                self.assertFalse(result['listening'])

                # A forced supervisor exit (Task Scheduler cancellation) also clears its own child.
                isolated = run()
                try:
                    third = until(info)
                    self.assertNotEqual(third['sessionId'],second['sessionId'])
                    self.assertEqual(current()['supervisorPid'],isolated.pid)
                    isolated.kill()
                    isolated.wait(timeout=8)
                    until(lambda:not json.loads(invoke('status').stdout)['listening'])
                finally:
                    if isolated.poll() is None:
                        invoke('stop')
                        isolated.wait(timeout=8)
            except Exception:
                if log_path.is_file():
                    print(log_path.read_text(encoding='utf-8'))
                raise
            finally:
                foreign.close()
                if supervisor.poll() is None:
                    invoke('stop')
                    supervisor.wait(timeout=8)


if __name__ == '__main__':
    unittest.main()
