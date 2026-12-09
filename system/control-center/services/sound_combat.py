"""Independent melee / bow contact banks, unified surface families."""
from services import sound_materials

MODES = ('melee', 'bow')


def normalize(raw, *, legacy=False):
    if not isinstance(raw, dict) or set(raw) - set(MODES):
        raise ValueError('Unknown combat contact mode')
    result = {}
    for mode, bank in raw.items():
        if not isinstance(bank, dict) or set(bank) - {'actor', *sound_materials.SOURCES, *sound_materials.LEGACY}:
            raise ValueError('Unknown combat contact bank')
        actor = bank.get('actor', '')
        if not isinstance(actor, str):
            raise ValueError('Invalid actor contact group')
        parser = sound_materials.validated if legacy else sound_materials.normalize
        out = parser({k: v for k, v in bank.items() if k != 'actor'})
        if actor: out['actor'] = actor
        if out: result[mode] = out
    return result


def conflicts(raw):
    return {mode: rows for mode, bank in normalize(raw, legacy=True).items()
            if (rows := sound_materials.conflicts({k:v for k,v in bank.items() if k != 'actor'}))}


def entries(raw, *, legacy=False):
    for mode, bank in normalize(raw, legacy=legacy).items():
        for source, rows in bank.items():
            if source == 'actor':
                yield mode, source, None, rows
            else:
                for family, group in rows.items():
                    yield mode, source, family, group


def compile_bindings(raw, cue):
    result = {}
    for mode, source, family, group in entries(raw):
        ref = cue(group, 'hit', f'{mode} {family or "body"} contact')
        if ref:
            bank = result.setdefault(mode, {})
            if family is None: bank[source] = ref
            else: bank.setdefault(source, {})[family] = ref
    return result
