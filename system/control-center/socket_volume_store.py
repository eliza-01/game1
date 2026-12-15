"""Canonical per-asset OBB authoring. No guessed geometry or radius migration."""
import json
import math
import re
import threading
from pathlib import Path
from real_estate.rig_features import legacy_plant_name, RETIRED_DOOR_HANDLES, DOOR_HINGE, is_shutter_hinge

PLOT_GROUP = "$plot"

# Explicit action bindings to existing mechanics; noninteractive mount markers
# never become actions. A single Door binding owns lock/open/close states.
TYPES = {
    'real_estate': {
        DOOR_HINGE: 'Door',
        'chest_01_socket': 'Chest',
        'elevator_01_socket': 'Elevator 1',
        'elevator_02_socket': 'Elevator 2',
        'elevator_03_socket': 'Elevator 3',
        'fireplace_01_socket': 'Fireplace',
    },
    'location_assets': {
        'fire_socket': 'Campfire',
        'windmill_door_handle_socket': 'Windmill door',
    },
}


SHUTTER_TYPES = {f'window_{window:02d}_shutter_{side:02d}_socket': f'Window {window:02d} · Shutter {side:02d}'
                 for window in range(1, 100) for side in (1, 2)}
TYPES['real_estate'].update(SHUTTER_TYPES)

# Existing server consumers intentionally support these Location assets only.
LOCATION_TYPES = {'campfire_01': {'fire_socket'}, 'windmill_02': {'windmill_door_handle_socket'}}


def asset_types(domain, slug):
    if domain == 'real_estate':
        return set(TYPES[domain])
    return LOCATION_TYPES.get(slug, set())


def coverage(domain, asset, record):
    """Offline source inventory is a hint, never proof of imported bones."""
    slug = asset['slug']
    analysis = asset.get('skeleton' if domain == 'real_estate' else 'fbxAnalysis') or {}
    meshes = analysis.get('meshes') or []
    bones = {b['name'] for m in meshes for b in m.get('bones', [])
             if isinstance(b, dict) and isinstance(b.get('name'), str)}
    if domain == 'real_estate':
        bones.update(b['name'] for b in analysis.get('houseArmatureBones', [])
                     if isinstance(b, dict) and isinstance(b.get('name'), str))
        # Authoring inventory is derived from the historical source report.
        # The Studio migration changes the live carrier, not the cloud asset.
        bones.update(target for name in tuple(bones) if (target := legacy_plant_name(name)))
    allowed = asset_types(domain, slug)
    if domain == 'real_estate':
        allowed = (allowed - SHUTTER_TYPES.keys()) | (allowed & (bones | set(record.get('sockets', {}))))
    # Source FBX can repeat one armature across meshes; only Studio can prove
    # a unique actual imported attachment. Report names, not duplicate counts.
    expected = sorted(allowed & bones)
    installed = record.get('sockets', {})
    groups = record.get('groups', {})
    refs = {g['anchor'] for g in groups.values()} | {r['anchor'] for r in installed.values()} | set(installed)
    issues = []
    if meshes:
        for name in sorted(refs - bones - {'$root'}):
            issues.append('Source name not found: '+name)
        if domain == 'real_estate':
            if 'door_01_padlock_01_socket' in bones and 'door_01_padlock_01_inside_socket' not in bones:
                issues.append('Door lock visual: canonical inside mount missing in source')
            for floor in range(1,4):
                if f'elevator_{floor:02d}_socket' in bones and f'house_floor_{floor:02d}_spawn_socket' not in bones:
                    issues.append(f'Elevator {floor}: canonical destination spawn missing in source')
        for action, names in {'fire_socket': {'fire_socket','cooking_pot_01_socket'},
                              'windmill_door_handle_socket': {'windmill_door_handle_socket','windmill_door_socket'}}.items():
            if action in allowed:
                for name in sorted(names-bones): issues.append('Required source attachment missing: '+name)
    return {'slug':slug, 'sourceKnown':bool(meshes), 'expected':expected,
            'allowed':sorted(allowed), 'unregistered':sorted(set(expected)-set(installed)),
            'issues':issues, 'registered':len(installed)}


def identifier(value):
    if not isinstance(value, str) or not re.fullmatch(r'[A-Za-z0-9_\-]{1,96}', value):
        raise ValueError('Invalid identifier')
    return value


def numbers(value, count):
    if not isinstance(value, list) or len(value) != count or any(
        type(v) not in (int, float) or not math.isfinite(v) for v in value
    ):
        raise ValueError(f'Expected {count} finite numbers')
    return [float(v) for v in value]


def box(value):
    if not isinstance(value, dict) or set(value) != {'frame', 'size'}:
        raise ValueError('Volume requires frame and size')
    f = numbers(value['frame'], 12)
    s = numbers(value['size'], 3)
    if any(abs(v) > 2048 for v in f[:3]) or any(not .01 <= v <= 2048 for v in s):
        raise ValueError('Volume offset / size outside supported bounds')
    r = [f[3:6], f[6:9], f[9:12]]
    for i in range(3):
        for j in range(3):
            if abs(sum(a*b for a, b in zip(r[i], r[j])) - (i == j)) > 1e-4:
                raise ValueError('Rotation must be orthonormal')
    det = sum(r[0][i]*(r[1][(i+1)%3]*r[2][(i+2)%3]-r[1][(i+2)%3]*r[2][(i+1)%3]) for i in range(3))
    if abs(det-1) > 1e-4:
        raise ValueError('Rotation must be right-handed')
    return {'frame': f, 'size': s}


def anchor(value, *, allow_root=False):
    if value == '$root' and not allow_root:
        raise ValueError('USE/AIM require a real attachment; root is Activation only')
    if not isinstance(value, str) or not value or len(value) > 128 or any(ord(c)<32 for c in value):
        raise ValueError('Choose a named, unique attachment')
    return value


def validate_house_anchor(domain, value):
    if domain == 'real_estate' and value in RETIRED_DOOR_HANDLES:
        raise ValueError('Retired door handle anchor; author the volume on door_01_hinge_socket')
    if domain == 'real_estate' and re.fullmatch(r'houseplant_\d+', value):
        raise ValueError('Retired plant anchor; use houseplant_NN_socket')
    return value


def validate(domain, value):
    if not isinstance(value, dict) or set(value) != {'groups', 'sockets'}:
        raise ValueError('Expected groups and sockets')
    groups, sockets = value['groups'], value['sockets']
    # Studio JSONEncode represents an empty Lua table as an array.
    if groups == []: groups = {}
    if sockets == []: sockets = {}
    if not isinstance(groups, dict) or not isinstance(sockets, dict) or len(groups)>64 or len(sockets)>(256 if domain == 'real_estate' else 64):
        raise ValueError('Invalid collection (maximum 64 groups / 256 house sockets)')
    result = {'groups': {}, 'sockets': {}}
    for key, row in groups.items():
        identifier(key)
        if not isinstance(row, dict) or set(row) != {'anchor', 'volume'}:
            raise ValueError('Activation requires anchor and volume')
        result['groups'][key] = {'anchor': validate_house_anchor(domain, anchor(row['anchor'], allow_root=True)), 'volume': box(row['volume'])}
    for key, row in sockets.items():
        if key not in TYPES[domain] or not isinstance(row, dict) or set(row) - {'anchor', 'group', 'use', 'aim', 'motion'} or not {'anchor', 'group', 'use', 'aim'}.issubset(row):
            raise ValueError('Unknown action or invalid socket record')
        if not isinstance(row['group'],str) or (row['group'] != PLOT_GROUP and row['group'] not in result['groups']):
            raise ValueError('Socket requires a registered local Activation Volume or the existing Plot Volume')
        binding_anchor = validate_house_anchor(domain, anchor(row['anchor']))
        if domain == 'real_estate' and (key == DOOR_HINGE or is_shutter_hinge(key)) and binding_anchor != key:
            raise ValueError(f'Hinge USE/AIM must be anchored on {key}')
        result['sockets'][key] = {'anchor': binding_anchor, 'group': row['group'],
                                  'use': box(row['use']), 'aim': box(row['aim'])}
        if 'motion' in row:
            motion = row['motion']
            if domain != 'real_estate' or not is_shutter_hinge(key) or not isinstance(motion, dict) or set(motion) != {'openDegrees', 'seconds'}:
                raise ValueError('Motion settings are supported only on canonical shutter sockets')
            degrees, seconds = numbers([motion['openDegrees'], motion['seconds']], 2)
            if not 1 <= abs(degrees) <= 180 or not .1 <= seconds <= 5:
                raise ValueError('Shutter angle must be ±1–180 degrees; duration 0.1–5 seconds')
            result['sockets'][key]['motion'] = {'openDegrees': degrees, 'seconds': seconds}
    return result


def lua(value):
    if isinstance(value, dict):
        return '{' + ','.join('['+json.dumps(k, ensure_ascii=False)+']='+lua(v) for k,v in sorted(value.items())) + '}'
    if isinstance(value, list):
        return '{'+','.join(lua(v) for v in value)+'}'
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    return repr(value)


def read_document(path):
    data = json.loads(Path(path).read_text(encoding='utf-8'))
    if data.get('schemaVersion') != 1 or type(data.get('revision')) is not int or set(data['records']) != set(TYPES):
        raise ValueError('Invalid socket volume manifest')
    for domain, records in data['records'].items():
        for slug, record in records.items():
            identifier(slug)
            validated = validate(domain, record)
            if set(validated['sockets']) - asset_types(domain, slug):
                raise ValueError(f'Unsupported interaction type for {domain}/{slug}')
    return data


class SocketVolumeStore:
    def __init__(self, root, assets):
        self.path = Path(root)/'assets/manifests/socket-volumes.json'
        self.registry = Path(root)/'src/shared/world/SocketVolumeRegistry.luau'
        self.assets = assets
        self.lock = threading.RLock()
        data = self._read()
        expected = self._compiled(data)
        if not self.registry.exists() or self.registry.read_text(encoding='utf-8') != expected:
            self._atomic(self.registry, expected)

    def _read(self):
        return read_document(self.path)

    @staticmethod
    def _compiled(data):
        return '-- Generated by SocketVolumeStore. Do not edit.\nreturn '+lua({**data['records'], 'revision': data['revision']})+'\n'

    @staticmethod
    def _atomic(path, text):
        temp = path.with_suffix(path.suffix+'.tmp')
        temp.write_text(text, encoding='utf-8')
        temp.replace(path)

    def overview(self):
        with self.lock:
            data = self._read()
            return {**data, 'types': TYPES, 'plotGroup': PLOT_GROUP, 'assets': {
                domain: [coverage(domain, a, data['records'][domain].get(a['slug'], {})) for a in store.list()]
                for domain, store in self.assets.items()}}

    def save(self, payload):
        if not isinstance(payload, dict) or set(payload) != {'domain','slug','revision','record'}:
            raise ValueError('Expected domain, slug, revision and record')
        domain, slug = payload['domain'], identifier(payload['slug'])
        if not isinstance(domain,str) or domain not in TYPES or not self.assets[domain].get(slug):
            raise ValueError('Unknown registered asset')
        record = validate(domain, payload['record'])
        if set(record['sockets']) - asset_types(domain, slug):
            raise ValueError('Interaction type has no mechanic for this asset')
        with self.lock:
            data = self._read()
            if type(payload['revision']) is not int or payload['revision'] != data['revision']:
                raise ValueError('Stale revision; reload before saving')
            old_registry = self.registry.read_text(encoding='utf-8')
            data['records'][domain][slug] = record
            data['revision'] += 1
            self._atomic(self.registry, self._compiled(data))
            try:
                self._atomic(self.path, json.dumps(data, ensure_ascii=False, indent=2)+'\n')
            except Exception:
                self._atomic(self.registry, old_registry)
                raise
            return data
