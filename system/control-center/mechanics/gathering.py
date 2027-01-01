"""M806: canonical woodcutting profile. Fixed first assignment, editable tuning."""
from pathlib import Path
from threading import RLock
import json
from .settings import _atomic

ROOT = Path(__file__).resolve().parents[3]
SOURCE = 'config/mechanics/gathering.json'
OUTPUT = 'src/shared/gathering/GatheringProfile.luau'
LIMITS = {'ResourceHP': (1, 10000), 'RewardQuantity': (1, 1000),
          'RespawnSeconds': (1, 7200), 'ImpactDegrees': (0, None),
          'ImpactDurationMs': (100, 1500), 'ImpactSpreadDegrees': (0, None)}
LOCK = RLock()


def validate(values):
    if not isinstance(values, dict) or set(values) != set(LIMITS):
        raise ValueError('Complete Gathering profile required')
    for key, (low, high) in LIMITS.items():
        value = values[key]
        if type(value) is not int or value < low:
            raise ValueError(f'{key}: expected integer >= {low}')
        if high is not None and value > high:
            raise ValueError(f'{key}: expected integer {low}..{high}')
        # Uncapped authoring angles still need exact JSON / Luau number representation.
        if high is None and value > 2**53 - 1:
            raise ValueError(f'{key}: outside exact JSON integer range')
    return {key: values[key] for key in LIMITS}


def compiled(values):
    return ('-- Generated from config/mechanics/gathering.json. Edit Mechanics / Farm / Trees.\n'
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


def migrate_remove_reach(root=ROOT):
    """One-time M809 installation: remove old field, preserve authored tuning.

    Strict validation remains in load/save; old schema is not accepted at runtime.
    Run with Control Center stopped, before verify/Sync.
    """
    with LOCK:
        source, output = root / SOURCE, root / OUTPUT
        old_json, old_luau = source.read_text(encoding='utf-8'), output.read_text(encoding='utf-8')
        values = json.loads(old_json)
        if not isinstance(values, dict):
            raise ValueError('Complete Gathering profile required')
        values.pop('ReachStuds', None)
        values = validate(values)
        projection = compiled(values)
        if json.loads(old_json) == values and old_luau == projection:
            return values
        try:
            _atomic(source, json.dumps(values, indent=2)+'\n')
            _atomic(output, projection)
        except BaseException:
            _atomic(source, old_json)
            _atomic(output, old_luau)
            raise
        return values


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
    'id': 'woodcutting', 'title': 'christmas_tree_03', 'kind': 'Woodcutting', 'group': 'Trees',
    'scope': 'asset', 'assetId': 'christmas_tree_03',
    'summary': 'Axe → christmas_tree_03 → Wood #1. Server HitEnd, shared depletion and session item stacks.',
    'sockets': [],
    'sections': [{'title': 'Contract', 'lines': [
        'Axe uses 1hs animations and retains normal combat. A missed actor swing may gather one tree.',
        'Full visual mesh box, standard weapon attack sector and range, shared Resource HP, incremental Wood on each productive hit (fixed total per tree). Restore after a timer.',
        'Accepted non-final chops bend the three canonical carrier Bones locally; no server physics.',
        'Only christmas_tree_03; static proxy LOD disabled. Native Workspace streaming remains enabled.',
        'Session-only material inventory. Wood carry mirrors the committed inventory: up to 30 firewood_02 logs, native pelvis mount. Native acceptance required.',
    ]}],
    'sources': ['gathering-profile', 'gathering-service', 'gathering-state', 'gathering-inventory', 'gathering-impact', 'wood-carry-profile', 'wood-carry-runtime', 'gathering-doc'],
}]

ITEMS.append({
    'id': 'crystal-ore', 'title': 'Crystal Ore', 'kind': 'Mining', 'group': 'Ore',
    'scope': 'asset', 'assetId': 'Game1CrystalOreDeposit',
    'summary': 'Hands only: one Crystal Ore per accepted hit, whole deposit depletes and respawns.',
    'sockets': [], 'sections': [{'title': 'Contract', 'lines': [
        'Tagged authored deposit Model; only queryable rock parts are harvest targets. Existing melee range, arc, height and occlusion apply.',
        'One authoritative gathering contact per attack; grant before depletion. Crystal particles are local, bounded and do not simulate physics.',
        'Sounds / Gameplay / Combat contacts / Crystal Ore (Hands). No dedicated uploaded effect asset.',
    ]}], 'sources': ['ore-profile', 'ore-service', 'ore-impact'],
})
