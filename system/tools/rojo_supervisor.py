"""Own one Windows Rojo child; block on exit, never poll its health."""
import argparse
import ctypes
from ctypes import wintypes as W
import hashlib
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
import tomllib

ROOT = Path(__file__).resolve().parents[2]
WAIT_FAILED = 0xFFFFFFFF
WAIT_TIMEOUT = 258
INFINITE = 0xFFFFFFFF
SYNCHRONIZE = 0x100000
EVENT_MODIFY_STATE = 2
CREATE_NO_WINDOW = 0x08000000
EXIT_BACKOFF = (2, 4, 8, 16, 30)
FAILURE_WINDOW = 20


class JobBasicLimits(ctypes.Structure):
    _fields_ = [
        ('process_time', ctypes.c_int64), ('job_time', ctypes.c_int64),
        ('flags', W.DWORD), ('working_min', ctypes.c_size_t),
        ('working_max', ctypes.c_size_t), ('process_count', W.DWORD),
        ('affinity', ctypes.c_size_t), ('priority', W.DWORD), ('scheduling', W.DWORD),
    ]


class JobLimits(ctypes.Structure):
    _fields_ = [
        ('basic', JobBasicLimits), ('io_counters', ctypes.c_uint64 * 6),
        ('process_memory', ctypes.c_size_t), ('job_memory', ctypes.c_size_t),
        ('peak_process_memory', ctypes.c_size_t), ('peak_job_memory', ctypes.c_size_t),
    ]


def _win(name, result, *parameters):
    fn = getattr(ctypes.WinDLL('kernel32', use_last_error=True), name)
    fn.argtypes = parameters
    fn.restype = result
    return fn


def api():
    return {
        'mutex': _win('CreateMutexW', W.HANDLE, W.LPVOID, W.BOOL, W.LPCWSTR),
        'open_mutex': _win('OpenMutexW', W.HANDLE, W.DWORD, W.BOOL, W.LPCWSTR),
        'event': _win('CreateEventW', W.HANDLE, W.LPVOID, W.BOOL, W.BOOL, W.LPCWSTR),
        'open_event': _win('OpenEventW', W.HANDLE, W.DWORD, W.BOOL, W.LPCWSTR),
        'set': _win('SetEvent', W.BOOL, W.HANDLE),
        'close': _win('CloseHandle', W.BOOL, W.HANDLE),
        'job': _win('CreateJobObjectW', W.HANDLE, W.LPVOID, W.LPCWSTR),
        'job_limits': _win('SetInformationJobObject', W.BOOL, W.HANDLE, ctypes.c_int, W.LPVOID, W.DWORD),
        'assign': _win('AssignProcessToJobObject', W.BOOL, W.HANDLE, W.HANDLE),
        'wait': _win('WaitForMultipleObjects', W.DWORD, W.DWORD, ctypes.POINTER(W.HANDLE), W.BOOL, W.DWORD),
    }


def require(value):
    if not value:
        raise ctypes.WinError(ctypes.get_last_error())
    return value


def wait(win, seconds, *handles):
    timeout = INFINITE if seconds is None else int(seconds * 1000)
    result = win['wait'](len(handles), (W.HANDLE * len(handles))(*handles), False, timeout)
    if result == WAIT_FAILED:
        raise ctypes.WinError(ctypes.get_last_error())
    return result


def key(project, port):
    # The port is the singleton boundary; project identity separately protects the stop signal.
    name = hashlib.sha256(os.path.normcase(str(project)).encode('utf-8')).hexdigest()[:16]
    return (fr'Local\EyeslandRojo-{port}', fr'Local\EyeslandRojo-{port}-{name}')


def is_listening(port):
    # This runs only before a start attempt or when status is explicitly requested.
    with socket.socket() as connection:
        connection.settimeout(.18)
        return connection.connect_ex(('127.0.0.1', port)) == 0


def rojo_exe():
    with (ROOT / 'rokit.toml').open('rb') as source:
        origin, version = tomllib.load(source)['tools']['rojo'].rsplit('@', 1)
    if origin != 'rojo-rbx/rojo':
        raise ValueError('rokit.toml must pin the official Rojo CLI')
    storage = Path(os.environ.get('ROKIT_HOME', str(Path.home() / '.rokit')))
    exe = storage / 'tool-storage' / 'rojo-rbx' / 'rojo' / version / 'rojo.exe'
    output = subprocess.run([exe, '--version'], capture_output=True, text=True, timeout=8,
                            check=True, creationflags=CREATE_NO_WINDOW).stdout.strip()
    if output != f'Rojo {version}':
        raise ValueError(f'Expected the Rokit-pinned Rojo {version}, got {output}')
    return exe


def report(win, project, port, paths):
    mutex, owned = key(project, port)
    event = win['open_event'](SYNCHRONIZE, False, owned + '-stop')
    lock = win['open_mutex'](SYNCHRONIZE, False, mutex)
    try:
        try:
            state = json.loads(paths[1].read_text(encoding='ascii')) if event else {}
        except (OSError, ValueError):
            state = {}
        listening = is_listening(port)
        return {'managed': bool(event), 'reserved': bool(lock), 'listening': listening,
                'supervisorPid': state.get('supervisorPid'), 'childPid': state.get('childPid'),
                'log': str(paths[0])}
    finally:
        if event:
            win['close'](event)
        if lock:
            win['close'](lock)


def stop(win, project, port):
    _, owned = key(project, port)
    signal = win['open_event'](EVENT_MODIFY_STATE, False, owned + '-stop')
    if not signal:
        print('Managed Rojo is not running.')
        return
    done = None
    try:
        done = require(win['open_event'](SYNCHRONIZE, False, owned + '-done'))
        require(win['set'](signal))
        if wait(win, 12, done) == WAIT_TIMEOUT:
            raise TimeoutError('Rojo stop requested but still waiting for the owned process to exit')
        print('Managed Rojo stopped.')
    finally:
        if done:
            win['close'](done)
        win['close'](signal)


def supervise(win, project, port, paths):
    log_path, status_path = paths
    mutex, owned = key(project, port)
    ctypes.set_last_error(0)
    lock = require(win['mutex'](None, False, mutex))
    if ctypes.get_last_error() == 183:  # ERROR_ALREADY_EXISTS
        win['close'](lock)
        raise ValueError(f'Another supervisor already owns port {port}')
    signal = done = job = process = None
    own_state = False
    try:
        signal = require(win['event'](None, True, False, owned + '-stop'))
        done = require(win['event'](None, True, False, owned + '-done'))
        job = require(win['job'](None, None))
        limits = JobLimits()
        limits.basic.flags = 0x2000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        require(win['job_limits'](job, 9, ctypes.byref(limits), ctypes.sizeof(limits)))
        log_path.parent.mkdir(parents=True, exist_ok=True)
        if log_path.is_file() and log_path.stat().st_size > 2_000_000:
            log_path.replace(log_path.with_name(log_path.stem + '-previous.log'))
        with log_path.open('ab', buffering=0) as log:
            def note(message):
                log.write((time.strftime('[%Y-%m-%d %H:%M:%S] ') + message + '\n').encode('utf-8'))

            def status(pid=None):
                nonlocal own_state
                data = {'supervisorPid': os.getpid(), 'childPid': pid}
                next_path = status_path.with_name(status_path.stem + '-next.pid')
                next_path.write_text(json.dumps(data), encoding='ascii')
                next_path.replace(status_path)
                own_state = True

            try:
                status()
                exe = rojo_exe()
                args = [exe, 'serve', project, '--address', '127.0.0.1',
                        '--port', str(port), '--color', 'never']
                fast = conflicts = 0
                while wait(win, 0, signal) == WAIT_TIMEOUT:
                    if is_listening(port):
                        pause = EXIT_BACKOFF[conflicts]
                        conflicts = min(conflicts + 1, len(EXIT_BACKOFF) - 1)
                        note(f'Port {port} already in use; leaving its listener alone. Retry in {pause}s.')
                        if wait(win, pause, signal) == 0:
                            break
                        continue
                    conflicts = 0
                    started = time.monotonic()
                    process = subprocess.Popen(args, cwd=project.parent, stdin=subprocess.DEVNULL,
                                               stdout=log, stderr=subprocess.STDOUT,
                                               creationflags=CREATE_NO_WINDOW)
                    # CPython Popen keeps the kernel process handle until reaped.
                    require(win['assign'](job, int(process._handle)))
                    status(process.pid)
                    note(f'Rojo PID {process.pid} on 127.0.0.1:{port}.')
                    if wait(win, None, signal, int(process._handle)) == 0:
                        break
                    code = process.wait()
                    process = None
                    status()
                    if time.monotonic() - started >= FAILURE_WINDOW:
                        fast = 0
                    pause = EXIT_BACKOFF[fast]
                    fast = min(fast + 1, len(EXIT_BACKOFF) - 1)
                    note(f'Rojo exited ({code}); retry in {pause}s.')
                    if wait(win, pause, signal) == 0:
                        break
            except Exception as exc:
                note(f'Supervisor error: {exc}')
                raise
            finally:
                if process is not None and process.poll() is None:
                    process.terminate()  # only the child handle started by this supervisor
                    process.wait(timeout=6)
                note('Supervisor stopped.')
    finally:
        # Force-cancelling the scheduler task also closes this handle in the OS.
        if job:
            win['close'](job)
        if own_state:
            status_path.unlink(missing_ok=True)
        if done:
            win['set'](done)
            win['close'](done)
        if signal:
            win['close'](signal)
        win['close'](lock)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('run', 'status', 'stop'))
    parser.add_argument('project', type=Path)
    parser.add_argument('port', type=int)
    args = parser.parse_args()
    if os.name != 'nt' or not 1 <= args.port <= 65535:
        parser.error('Windows and a valid TCP port are required')
    project = args.project.resolve(strict=True)
    if not project.is_file() or not project.name.endswith('.project.json'):
        parser.error('Explicit .project.json required')
    work = project.parent / '.control-center'
    prefix = f'rojo-managed-{args.port}'
    paths = (work / f'{prefix}.log', work / f'{prefix}.pid')
    win = api()
    if args.action == 'status':
        print(json.dumps(report(win, project, args.port, paths), ensure_ascii=True))
    elif args.action == 'stop':
        stop(win, project, args.port)
    else:
        supervise(win, project, args.port, paths)


if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        if sys.stderr is not None:
            print(f'Rojo supervisor: {error}', file=sys.stderr)
        raise SystemExit(1)
