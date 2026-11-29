"""Read the local Rojo serve API, without changing the running session."""
import json
import sys
from urllib.request import ProxyHandler, build_opener


def decode_status(payload, content_type):
    if content_type == 'application/msgpack':
        try:
            import msgpack
        except ImportError as exc:
            raise RuntimeError('install system/tools/requirements-rojo.txt with python -m pip install -r') from exc
        info = msgpack.unpackb(payload, raw=False)
    elif content_type == 'application/json':
        info = json.loads(payload)
    else:
        raise ValueError(f'unexpected Rojo content type: {content_type}')
    if not isinstance(info, dict) or not all(
        isinstance(info.get(key), str) and info[key]
        for key in ('projectName', 'serverVersion', 'sessionId')
    ):
        raise ValueError('invalid Rojo server info')
    return {key: info[key] for key in ('projectName', 'serverVersion', 'sessionId')}


def read_status(port):
    # Never route local development traffic through a configured HTTP proxy.
    opener = build_opener(ProxyHandler({}))
    with opener.open(f'http://127.0.0.1:{port}/api/rojo', timeout=2) as response:
        payload = response.read(65537)
        if len(payload) > 65536:
            raise ValueError('Rojo server info exceeds size limit')
        return decode_status(payload, response.headers.get_content_type())


def main():
    try:
        result = {'ok': True, 'info': read_status(int(sys.argv[1]))}
    except Exception as exc:
        result = {'ok': False, 'error': str(exc)}
    print(json.dumps(result, ensure_ascii=True))


if __name__ == '__main__':
    main()
