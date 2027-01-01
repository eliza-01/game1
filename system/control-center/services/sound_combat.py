"""Impact profiles, independent of animation and the weapon's combat balance."""
from services import sound_materials

MODES = ('slash', 'blunt', 'pierce')
WEAPONS = {'slash': ('sword', 'bigsword', 'dualswords', 'axe'),
           'blunt': ('hands', 'hammer', 'mace', 'club'),
           'pierce': ('dagger', 'spear', 'bow')}
OLD_MODES = ('melee', 'bow')


def _banks(raw, *, legacy=False):
    if not isinstance(raw, dict) or set(raw) - set((*MODES, *OLD_MODES)) or (set(raw) & set(MODES) and set(raw) & set(OLD_MODES)):
        raise ValueError('Unknown or mixed combat contact profile')
    result = {}
    for mode, bank in raw.items():
        if not isinstance(bank, dict) or set(bank) - {'actor', 'ore', *sound_materials.SOURCES, *sound_materials.LEGACY}:
            raise ValueError('Unknown combat contact bank')
        actor = bank.get('actor', '')
        ore = bank.get('ore', '')
        if not isinstance(ore,str) or (ore and mode!='blunt'):
            raise ValueError('Crystal Ore hit belongs to the Blunt profile')
        if not isinstance(actor, str):
            raise ValueError('Invalid actor contact group')
        parser = sound_materials.validated if legacy else sound_materials.normalize
        out = parser({k: v for k, v in bank.items() if k not in ('actor','ore')})
        if actor: out['actor'] = actor
        if ore: out['ore'] = ore
        if out: result[mode] = out
    return result


def is_old(raw):
    return bool(set(raw) & set(OLD_MODES))


def normalize(raw, *, legacy=False):
    banks = _banks(raw, legacy=legacy)
    if legacy or not is_old(raw):
        return banks
    # Authoring-only read migration. Until explicit Save, keep the old file
    # and protect all original group references (including merge conflicts).
    melee, bow = banks.get('melee', {}), banks.get('bow', {})
    pierce = {**melee, **bow}
    surface = {**melee.get('surface', {}), **bow.get('surface', {})}
    if surface: pierce['surface'] = surface
    return {mode: bank for mode, bank in [('slash', melee), ('blunt', melee), ('pierce', pierce)] if bank}


def conflicts(raw):
    return {mode: rows for mode, bank in normalize(raw, legacy=True).items()
            if (rows := sound_materials.conflicts({k:v for k,v in bank.items() if k not in ('actor','ore')}))}


def entries(raw, *, legacy=False):
    for mode, bank in normalize(raw, legacy=legacy).items():
        for source, rows in bank.items():
            if source in ('actor','ore'):
                yield mode, source, None, rows
            else:
                for family, group in rows.items():
                    yield mode, source, family, group


def compile_bindings(raw, cue):
    result = {}
    for mode, source, family, group in entries(raw):
        ref = cue(group, 'hit', f'{mode} {family or source} contact')
        if ref:
            bank = result.setdefault(mode, {})
            if family is None: bank[source] = ref
            else: bank.setdefault(source, {})[family] = ref
    return result
