"""Server entrance settings; the tagged Place model owns its geometry."""
from pathlib import Path
from threading import RLock
import json
import math
import re
from .settings import _atomic

ROOT = Path(__file__).resolve().parents[3]
SOURCE = 'config/mechanics/entrances.json'
OUTPUT = 'src/shared/world/EntranceRegistry.luau'
LIMITS = {'minimumLevel': (1, 1000), 'openingSpeed': (0.25, 100)}
LOCK = RLock()

ITEMS = [{
    'id': 'zone-entrances', 'title': 'Zone entrances', 'kind': 'World mechanic',
    'scope': 'shared',
    'summary': 'Sliding gate to a farming zone. Entry checks the authoritative character level; return is always unrestricted.',
    'sockets': ['Game1Entrance', 'Game1EntranceId', 'SlidingDoor'],
    'sections': [
        {'title': 'Authoring', 'lines': [
            'Tag a gate Model Game1Entrance and assign a unique Game1EntranceId from the registry.',
            'Place all moving leaves and fittings in a direct child Model named SlidingDoor; the root pivot faces into the destination.',
            'Optional Game1EntranceSlideDirection (world unit Vector3) and Game1EntranceSlideDistance (studs) override the default root-right translation and door width.',
        ]},
        {'title': 'Runtime', 'lines': [
            'Open within 12 studs, hold within 18 studs, move at configured studs per second.',
            'Only an eligible inward traveller or any outward traveller can request opening. Server collision and crossing validation prevent tailgating.',
            'The doorway remains blocked until open; moving doors are non-colliding and closure waits for an unoccupied sweep.',
        ]},
    ],
    'sources': ['entrances-settings', 'entrances-registry', 'entrances-policy', 'entrances-service'],
}]


def validate(values):
    if not isinstance(values, dict) or not values or len(values) > 256:
        raise ValueError('1..256 entrance records required')
    normalized = {}
    if any(not isinstance(key, str) for key in values):
        raise ValueError('Invalid entrance ID')
    for key, row in sorted(values.items()):
        if not isinstance(key, str) or not re.fullmatch(r'[a-z][a-z0-9_]{0,63}', key):
            raise ValueError('Invalid entrance ID')
        if not isinstance(row, dict) or set(row) != {'label', *LIMITS}:
            raise ValueError(f'{key}: complete entrance record required')
        label = row['label']
        if not isinstance(label, str) or not re.fullmatch(r'[A-Za-z0-9 +._-]{1,60}', label):
            raise ValueError(f'{key}: invalid entrance label')
        level = row['minimumLevel']
        speed = row['openingSpeed']
        if type(level) is not int or not LIMITS['minimumLevel'][0] <= level <= LIMITS['minimumLevel'][1]:
            raise ValueError(f'{key}: minimum level out of range')
        if type(speed) not in (int, float) or not math.isfinite(speed) or not LIMITS['openingSpeed'][0] <= speed <= LIMITS['openingSpeed'][1]:
            raise ValueError(f'{key}: opening speed out of range')
        normalized[key] = {'label': label, 'minimumLevel': level, 'openingSpeed': speed}
    return normalized


def compiled(values):
    lines = ['-- Generated from config/mechanics/entrances.json. Edit Mechanics / Entrances.',
             'return table.freeze({']
    for key, row in validate(values).items():
        lines.append(f'    {key} = table.freeze({{label = {json.dumps(row["label"])}, minimumLevel = {row["minimumLevel"]}, openingSpeed = {row["openingSpeed"]}}}),')
    return '\n'.join(lines + ['})', ''])


def load(root=ROOT):
    return validate(json.loads((root / SOURCE).read_text(encoding='utf-8')))


def verify(root=ROOT):
    if (root / OUTPUT).read_text(encoding='utf-8') != compiled(load(root)):
        raise ValueError('Entrances profile projection is stale')


def save(values, expected, root=ROOT):
    with LOCK:
        previous = load(root)
        if previous != validate(expected):
            raise ValueError('Entrance settings changed elsewhere; refresh before saving')
        values = validate(values)
        if values.keys() != previous.keys() or any(values[key]['label'] != previous[key]['label'] for key in values):
            raise ValueError('Entrance identities and labels are authored in the registry')
        old = (root / OUTPUT).read_text(encoding='utf-8')
        try:
            _atomic(root / SOURCE, json.dumps(values, indent=2)+'\n')
            _atomic(root / OUTPUT, compiled(values))
        except BaseException:
            _atomic(root / SOURCE, json.dumps(previous, indent=2)+'\n')
            _atomic(root / OUTPUT, old)
            raise
        return values
