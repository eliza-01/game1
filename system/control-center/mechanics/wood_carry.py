"""Visual-only wood carry settings. No effect on inventory or tree yield."""
from pathlib import Path
from threading import RLock
import json
from .settings import _atomic

ROOT = Path(__file__).resolve().parents[3]
SOURCE = 'config/mechanics/wood-carry.json'
OUTPUT = 'src/shared/gathering/WoodCarryProfile.luau'
LIMITS = {'BackOffset': (0, 10), 'HorizontalGap': (0, 5), 'VerticalGap': (0, 5),
          'HeightOffset': (-10, 10), 'RotationX': (-360, 360),
          'RotationY': (-360, 360), 'RotationZ': (-360, 360)}
LOCK = RLock()


def validate(values):
    if not isinstance(values, dict) or set(values) != set(LIMITS):
        raise ValueError('Complete Wood carry settings required')
    for key, (low, high) in LIMITS.items():
        value = values[key]
        if type(value) not in (int, float) or not low <= value <= high:
            raise ValueError(f'{key}: expected finite number {low}..{high}')
    return {key: values[key] for key in LIMITS}


def compiled(values):
    return ('-- Generated from config/mechanics/wood-carry.json.\n'
            'return table.freeze({\n    AssetSlug = "firewood_02",\n    ItemId = 1,\n    Columns = 3,\n    Rows = 10,\n'
            + ''.join(f'    {key} = {value},\n' for key, value in validate(values).items()) + '})\n')


def load(root=ROOT):
    with LOCK:
        return validate(json.loads((root / SOURCE).read_text(encoding='utf-8')))


def verify(root=ROOT):
    with LOCK:
        if (root / OUTPUT).read_text(encoding='utf-8') != compiled(load(root)):
            raise ValueError('Wood carry profile projection is stale')


def save(values, expected, root=ROOT):
    with LOCK:
        previous = load(root)
        if previous != validate(expected):
            raise ValueError('Wood carry settings changed elsewhere; refresh before saving')
        values = validate(values)
        source, output = root / SOURCE, root / OUTPUT
        old_json, old_luau = source.read_text(encoding='utf-8'), output.read_text(encoding='utf-8')
        try:
            _atomic(source, json.dumps(values, indent=2)+'\n')
            _atomic(output, compiled(values))
        except BaseException:
            _atomic(source, old_json)
            _atomic(output, old_luau)
            raise
        return values
