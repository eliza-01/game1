"""Reload the local Host Agent after its Python sources settle."""
from http.server import ThreadingHTTPServer
from pathlib import Path
import os
import subprocess
import sys
import tempfile
from threading import Thread
import time


SOURCE_DIR = Path(__file__).resolve().parent
RELOAD_INTERVAL = 1.0
FAILED_START_INTERVAL = 5.0
RETRY_DELAYS = (2, 5, 10)
BUILD_ROUTES = frozenset(('/api/lod-manager/preflight', '/api/lod-manager/prepare'))


def source_snapshot(directory=SOURCE_DIR):
    files = {}
    for parent, directories, names in os.walk(directory):
        directories[:] = [name for name in directories if not name.startswith(('.', '__pycache__'))]
        for name in names:
            if not name.endswith('.py'):
                continue
            path = Path(parent) / name
            try:
                details = path.stat()
            except FileNotFoundError:
                continue  # atomic editor save in progress
            files[path] = (details.st_mtime_ns, details.st_size)
    return files


def supervise(script):
    baseline = source_snapshot()
    revision = 0
    failures = 0
    with tempfile.TemporaryDirectory(prefix='game1-host-agent-') as cache:
        while True:
            revision += 1
            # Use a fresh cache path so even same-size saves within one second
            # cannot load bytecode previously written by another process.
            command = [sys.executable, '-u', '-B', '-X', f'pycache_prefix={Path(cache) / str(revision)}',
                       str(script), '--worker']
            with subprocess.Popen(command, stdin=subprocess.PIPE) as worker:
                started = time.monotonic()
                print(f'[host-agent] worker {worker.pid}, revision {revision}', flush=True)
                pending = None
                while True:
                    try:
                        worker.wait(timeout=RELOAD_INTERVAL)
                    except subprocess.TimeoutExpired:
                        current = source_snapshot()
                        if current == baseline:
                            pending = None
                        elif current == pending:
                            print('[host-agent] Python changed; draining current work', flush=True)
                            worker.stdin.close()
                            worker.wait()
                            baseline = current
                            failures = 0
                            break
                        else:
                            pending = current
                        continue
                    if time.monotonic() - started > 30:
                        failures = 0
                    if failures < len(RETRY_DELAYS):
                        delay = RETRY_DELAYS[failures]
                        failures += 1
                        print(f'[host-agent] worker stopped ({worker.returncode}); retry in {delay}s', flush=True)
                        time.sleep(delay)
                        current = source_snapshot()
                        if current != baseline:
                            baseline = current
                            failures = 0
                        break
                    print(f'[host-agent] worker stopped ({worker.returncode}); waiting for a source change', flush=True)
                    while True:
                        time.sleep(FAILED_START_INTERVAL)
                        current = source_snapshot()
                        if current != baseline:
                            baseline = current
                            failures = 0
                            break
                    break


class AgentServer(ThreadingHTTPServer):
    daemon_threads = False  # server_close drains accepted HTTP requests

    def __init__(self, address, handler, baseline):
        self.baseline = baseline
        super().__init__(address, handler)

    def stale_for_build(self, path):
        return path in BUILD_ROUTES and self.baseline != source_snapshot()

    def serve_worker(self, can_reload=lambda: True):
        def watch_parent():
            sys.stdin.buffer.read(1)
            while not can_reload():
                time.sleep(RELOAD_INTERVAL)
            self.shutdown()

        Thread(target=watch_parent, name='host-agent-parent', daemon=True).start()
        self.serve_forever()
