"""One-shot migration of actual socket authoring data, never placement or FBX IDs."""
from __future__ import annotations

import copy
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from real_estate.rig_features import legacy_plant_name, DOOR_HINGE, RETIRED_DOOR_HANDLES
from socket_volume_store import SocketVolumeStore, read_document, validate, asset_types, TYPES

OLD_DOOR = 'door_01_handle_inside_socket'


def migrate_document(data):
    result = copy.deepcopy(data)
    if result.get('schemaVersion') != 1 or type(result.get('revision')) is not int or set(result['records']) != set(TYPES):
        raise ValueError('Invalid socket volume manifest')
    for slug, record in result['records']['real_estate'].items():
        sockets = record['sockets']
        if OLD_DOOR in sockets:
            if DOOR_HINGE in sockets:
                raise ValueError(f'{slug}: both old and new Door action exist; resolve conflict before migration')
            if sockets[OLD_DOOR]['anchor'] != DOOR_HINGE:
                raise ValueError(f'{slug}: old Door is not hinge-anchored; reauthor it in the old editor before migration')
            sockets[DOOR_HINGE] = sockets.pop(OLD_DOOR)
        for row in [*record['groups'].values(), *sockets.values()]:
            if row['anchor'] in RETIRED_DOOR_HANDLES:
                raise ValueError(f'{slug}: volume is anchored to a retired handle; no guessed coordinate conversion')
            row['anchor'] = legacy_plant_name(row['anchor']) or row['anchor']
    for domain, records in result['records'].items():
        for slug, record in records.items():
            checked = validate(domain, record)
            if set(checked['sockets']) - asset_types(domain, slug):
                raise ValueError(f'Unsupported socket interaction {domain}/{slug}')
    if result != data:
        result['revision'] += 1
    return result


def migrate(root=ROOT):
    root = Path(root)
    manifest = root / 'assets/manifests/socket-volumes.json'
    registry = root / 'src/shared/world/SocketVolumeRegistry.luau'
    old_manifest, old_registry = manifest.read_bytes(), registry.read_bytes()
    before = json.loads(old_manifest.decode('utf-8-sig'))
    after = migrate_document(before)
    compiled = SocketVolumeStore._compiled(after)
    if after == before and registry.read_text(encoding='utf-8') == compiled:
        return {'changed': False, 'revision': after['revision']}
    backup = root / '.control-center/backups/m817e-house-sockets'
    backup.mkdir(parents=True, exist_ok=True)
    # Never overwrite the original backup, including on an interrupted retry.
    for path, content in ((backup/'socket-volumes.json', old_manifest), (backup/'SocketVolumeRegistry.luau', old_registry)):
        if not path.exists():
            path.write_bytes(content)
    try:
        SocketVolumeStore._atomic(registry, compiled)
        if after != before:
            SocketVolumeStore._atomic(manifest, json.dumps(after, ensure_ascii=False, indent=2)+'\n')
        read_document(manifest)
    except BaseException:
        manifest.write_bytes(old_manifest)
        registry.write_bytes(old_registry)
        raise
    return {'changed': True, 'revision': after['revision'], 'backup': str(backup)}


if __name__ == '__main__':
    print(json.dumps(migrate(), ensure_ascii=False))
