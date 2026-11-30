"""Read only the dedicated M705 QA DataStore, export a single local ZIP. Stdlib only."""
from __future__ import annotations
import argparse
import datetime as dt
import getpass
import json
import os
from pathlib import Path
import re
import sys
import urllib.error
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[2]
STORE = "Game1RuntimeAcceptanceV1"
CASE_IDS = ("idle", "route", "sword", "bow", "mnpc", "observer", "density", "recovery")
CODE = re.compile(r"([1-9][0-9]{0,19}):([0-9a-f]{32})", re.I)
MAX_RESPONSE = 5_000_000


def parse_code(code: str) -> tuple[str, str]:
    match = CODE.fullmatch(code.strip())
    if not match:
        raise ValueError("Report code must be UniverseId:32-hex-key (as shown in LD > QA)")
    return match[1], match[2].lower()


def api_key() -> str:
    names = ("roblox_qa_read_api_key", "roblox_open_cloud_api_key")
    values = {k.lower(): v.strip() for k, v in os.environ.items()}
    env = ROOT / ".env.local"
    if env.is_file():
        for line in env.read_text(encoding="utf-8-sig").splitlines():
            key, sep, value = line.partition("=")
            if sep and key.strip().lower() in names:
                values.setdefault(key.strip().lower(), value.strip().strip('"\''))
    for key in names:
        if values.get(key):
            return values[key]
    return getpass.getpass("Open Cloud QA read API key (hidden input): ").strip()


def entry_url(code: str) -> str:
    universe, key = parse_code(code)
    return (f"https://apis.roblox.com/cloud/v2/universes/{universe}/data-stores/"
            f"{STORE}/scopes/global/entries/{key}")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def fetch(code: str, secret: str, opener=None) -> dict:
    if not secret:
        raise ValueError("Missing read API key")
    request = urllib.request.Request(entry_url(code), headers={"x-api-key": secret, "Accept": "application/json"})
    opener = opener or urllib.request.build_opener(NoRedirect())
    try:
        with opener.open(request, timeout=30) as response:
            raw = response.read(MAX_RESPONSE + 1)
    except urllib.error.HTTPError as error:
        hint = {401: "Check API key", 403: "Grant DataStore read for the DEV universe and store", 404: "Check code and cloud save", 429: "Rate limited; retry later"}.get(error.code, "Open Cloud request failed")
        raise ValueError(f"HTTP {error.code}: {hint}") from None
    if len(raw) > MAX_RESPONSE:
        raise ValueError("Response exceeds QA budget")
    data = json.loads(raw)["value"]
    universe, key = parse_code(code)
    if not isinstance(data, dict) or data.get("schema") != 1 or str(data.get("universeId")) != universe or data.get("key") != key:
        raise ValueError("Unexpected report identity/schema")
    cases = data.get("cases")
    if not isinstance(cases, list) or not 1 <= len(cases) <= len(CASE_IDS) or any(row.get("id") != CASE_IDS[i] for i,row in enumerate(cases)):
        raise ValueError("Unexpected case sequence")
    return data


def log_lines(report: dict) -> str:
    lines = [f"QA {report['code']} | job={report.get('jobId')} | placeVersion={report.get('placeVersion')}"]
    for row in report['cases']:
        lines.append(f"\n=== {row['id']} | {row['verdict']} ===")
        events = []
        for side in ('client', 'server'):
            buffer = row.get(side, {}).get('logs', {})
            lines.append(f"{side}: counters={json.dumps(buffer.get('counts',{}), ensure_ascii=False)} dropped={buffer.get('dropped',0)} shortened={buffer.get('shortened',0)}")
            events += [(event.get('at',0), side, event.get('kind',''), event.get('message','')) for event in buffer.get('rows', [])]
        for stamp, side, kind, message in sorted(events, key=lambda x:x[0]):
            when = dt.datetime.fromtimestamp(stamp, tz=dt.timezone.utc).isoformat(timespec='milliseconds')
            lines.append(f"{when} [{side}] [{kind}] {message}")
    return '\n'.join(lines)+'\n'


def summarize(reports: list[dict]) -> str:
    lines = ["M705 Runtime acceptance · manual verdicts, not automatic visual certification", "Elapsed scopes are inclusive; heartbeat intervals are not CPU utilization. Missing data is not zero."]
    for report in reports:
        lines.append(f"\n{report['code']} | Place {report.get('placeId')} v{report.get('placeVersion')} | Runtime {report.get('runtimeVersion')} | job={report.get('jobId')}")
        for row in report['cases']:
            client = row.get('client', {})
            before, after = client.get('before', {}), client.get('after', {})
            perf = client.get('performance') or {}
            hb = perf.get('heartbeat', {})
            h = row.get('server', {}).get('heartbeat', {})
            server_avg = round(h['sumMs']/h['count'], 3) if h.get('count') else None
            c = client.get('logs', {}).get('counts', {})
            proxies = client.get('proxies', {})
            quality = before.get('savedGraphicsQuality')
            lines += [f"{row['id']:10} {row['verdict']:10} seconds={perf.get('seconds')} quality={quality} touch={before.get('touch')} sufficient={client.get('durationSufficient')}",
                      f"  client heartbeat mean/max ms: {hb.get('meanMs')}/{hb.get('maxMs')} | server mean/max ms: {server_avg}/{h.get('maxMs')}",
                      f"  memory MB: {before.get('stats',{}).get('memoryMb')} -> {after.get('stats',{}).get('memoryMb')} | LOD manifest: {after.get('lod',{}).get('runtimeManifest')}",
                      f"  gameplay atlas: {json.dumps(after.get('gameplayAtlas',{}),ensure_ascii=False)}",
                      f"  coverage: {json.dumps(c,ensure_ascii=False)} | proxies: {json.dumps(proxies,ensure_ascii=False)}",
                      f"  logs dropped client/server: {client.get('logs',{}).get('dropped',0)}/{row.get('server',{}).get('logs',{}).get('dropped',0)}",
                      f"  note: {client.get('note','')}"]
        remaining = CASE_IDS[len(report['cases']):]
        if remaining: lines.append("NOT RUN: " + ', '.join(remaining))
    if len(reports)>1:
        lines.append("\nSame server/build: " + str(len({(r.get('jobId'),r.get('placeId'),r.get('placeVersion')) for r in reports})==1))
    return '\n'.join(lines)+'\n'


def export(reports: list[dict], output: Path) -> Path:
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_suffix('.tmp')
    with zipfile.ZipFile(temporary, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr('summary.txt', summarize(reports))
        for report in reports:
            _, key = parse_code(report['code'])
            archive.writestr(f'reports/{key}.json', json.dumps(report, indent=2, ensure_ascii=False, allow_nan=False))
            archive.writestr(f'console/{key}.txt', log_lines(report))
    temporary.replace(output)
    return output


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('codes', nargs='*', help='LD QA report code(s), UniverseId:key')
    args = parser.parse_args()
    codes = args.codes or input('Report code(s), separated by spaces: ').split()
    try:
        if not codes or len(codes)>4: raise ValueError('Provide 1 to 4 report codes')
        codes = list(dict.fromkeys(':'.join(parse_code(code)) for code in codes))
        secret = api_key()
        reports = [fetch(code, secret) for code in codes]
        stamp = dt.datetime.now().strftime('%Y%m%d_%H%M%S_%f')
        path = export(reports, ROOT / 'artifacts' / 'runtime-acceptance' / f'game1_qa_{stamp}.zip')
        print(f'Saved: {path}')
        return 0
    except (ValueError, KeyError, TypeError, OSError) as exc:
        print(f'QA export failed: {exc}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
