"""Crystal ore gathering settings."""
from pathlib import Path
from threading import RLock
import json
from .settings import _atomic

ROOT = Path(__file__).resolve().parents[3]
SOURCE = 'config/mechanics/ore.json'
OUTPUT = 'src/shared/gathering/OreProfile.luau'
LIMITS = {'HitsToDeplete': (1, 1000), 'OrePerHit': (1, 100), 'RespawnSeconds': (1, 7200), 'ShardsPerHit': (0, 12),
          'NormalOreChance': (0, 100), 'CrystalOreChance': (0, 100)}
LOCK = RLock()


def validate(values):
    if not isinstance(values, dict) or set(values) != set(LIMITS):
        raise ValueError('Complete Ore profile required')
    for key, (low, high) in LIMITS.items():
        value = values[key]
        if type(value) is not int or value < low:
            raise ValueError(f'{key}: expected integer >= {low}')
        if high is not None and value > high:
            raise ValueError(f'{key}: expected integer {low}..{high}')
        # Uncapped authoring angles still need exact JSON / Luau number representation.
        if high is None and value > 2**53 - 1:
            raise ValueError(f'{key}: outside exact JSON integer range')
    if values['NormalOreChance'] + values['CrystalOreChance'] > 100:
        raise ValueError('Ore chances must total no more than 100%')
    return {key: values[key] for key in LIMITS}


def compiled(values):
    return ('-- Generated from config/mechanics/ore.json. Edit Mechanics / Farm / Ore.\n'
            'return table.freeze({\n'
            '    DepositTag = "Game1CrystalOreDeposit",\n'
            '    RequiredTool = "hands",\n'
            '    NormalItemSlug = "iron_ore",\n'
            '    CrystalItemSlug = "crystal_ore",\n'
            + ''.join(f'    {key} = {value},\n' for key, value in validate(values).items())
            + '})\n')


def load(root=ROOT):
    return validate(json.loads((root / SOURCE).read_text(encoding='utf-8')))


def verify(root=ROOT):
    if (root / OUTPUT).read_text(encoding='utf-8') != compiled(load(root)):
        raise ValueError('Ore profile projection is stale')


def save(values, expected, root=ROOT):
    with LOCK:
        previous = load(root)
        if previous != validate(expected):
            raise ValueError('Ore settings changed elsewhere; refresh before saving')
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


