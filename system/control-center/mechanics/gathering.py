"""M806: canonical woodcutting profile. Fixed first assignment, editable tuning."""
from pathlib import Path
from threading import RLock
import json
from .settings import _atomic

ROOT = Path(__file__).resolve().parents[3]
SOURCE = 'config/mechanics/gathering.json'
OUTPUT = 'src/shared/gathering/GatheringProfile.luau'
LIMITS = {'HitsToDeplete': (1, 100), 'RewardQuantity': (1, 1000),
          'RespawnSeconds': (1, 7200), 'ReachStuds': (1, 12)}
LOCK = RLock()


def validate(values):
    if not isinstance(values, dict) or set(values) != set(LIMITS):
        raise ValueError('Complete Gathering profile required')
    for key, (low, high) in LIMITS.items():
        if type(values[key]) is not int or not low <= values[key] <= high:
            raise ValueError(f'{key}: expected integer {low}..{high}')
    return {key: values[key] for key in LIMITS}


def compiled(values):
    return ('-- Generated from config/mechanics/gathering.json. Edit Mechanics / Gathering.\n'
            'return table.freeze({\n'
            '    AssetSlug = "christmas_tree_03",\n'
            '    RequiredTool = "axe",\n'
            '    RewardItemId = 1,\n'
            + ''.join(f'    {key} = {value},\n' for key, value in validate(values).items())
            + '})\n')


def load(root=ROOT):
    return validate(json.loads((root / SOURCE).read_text(encoding='utf-8')))


def verify(root=ROOT):
    if (root / OUTPUT).read_text(encoding='utf-8') != compiled(load(root)):
        raise ValueError('Gathering profile projection is stale')


def save(values, expected, root=ROOT):
    with LOCK:
        previous = load(root)
        if previous != validate(expected):
            raise ValueError('Gathering settings changed elsewhere; refresh before saving')
        values = validate(values)
        old = (root / OUTPUT).read_text(encoding='utf-8')
        try:
            _atomic(root / SOURCE, json.dumps(values, indent=2)+'\n')
            _atomic(root / OUTPUT, compiled(values))
        except BaseException:
            _atomic(root / SOURCE, json.dumps(previous, indent=2)+'\n')
            _atomic(root / OUTPUT, old)
            raise
        return values


ITEMS = [{
    'id': 'woodcutting', 'title': 'Woodcutting · Common Tree', 'kind': 'Gathering',
    'scope': 'asset', 'assetId': 'christmas_tree_03',
    'summary': 'Axe → christmas_tree_03 → Wood #1. Server HitEnd, shared depletion and session item stacks.',
    'sockets': [],
    'sections': [{'title': 'Contract', 'lines': [
        'Axe uses 1hs animations and retains normal combat. A missed actor swing may gather one tree.',
        'Authoritative trunk contact, shared progress, proportional rewards after depletion. Restore after a timer.',
        'Only christmas_tree_03; static proxy LOD disabled. Native Workspace streaming remains enabled.',
        'Session-only material inventory. Native acceptance required.',
    ]}],
    'sources': ['gathering-profile', 'gathering-service', 'gathering-state', 'gathering-inventory', 'gathering-doc'],
}]
