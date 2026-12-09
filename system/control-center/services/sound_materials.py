"""One surface bank; read old authoring banks without destroying conflicts."""
SOURCES = ('surface',)
LEGACY = ('terrain', 'assets')
FAMILIES = ('earth', 'grass', 'snow', 'stone', 'sand', 'metal', 'wood')


def validated(raw):
    if not isinstance(raw, dict) or set(raw) - {'surface', *LEGACY} or ('surface' in raw and set(raw) & set(LEGACY)):
        raise ValueError('Unknown or mixed contact surface bank')
    result = {}
    for source, rows in raw.items():
        if not isinstance(rows, dict) or set(rows) - set(FAMILIES):
            raise ValueError('Unknown contact material family')
        if any(not isinstance(group, str) for group in rows.values()):
            raise ValueError('Invalid contact sound group')
        bound = {family: group for family, group in rows.items() if group}
        if bound: result[source] = bound
    return result


def normalize(raw):
    banks = validated(raw)
    # The provisional choice is Terrain on conflicts. The original manifest
    # remains unchanged until an explicit reviewed Save.
    rows = banks.get('surface', {**banks.get('assets', {}), **banks.get('terrain', {})})
    return {'surface': rows} if rows else {}


def conflicts(raw):
    banks = validated(raw)
    terrain, assets = banks.get('terrain', {}), banks.get('assets', {})
    return {f: {'terrain': terrain[f], 'assets': assets[f]} for f in FAMILIES
            if f in terrain and f in assets and terrain[f] != assets[f]}


def compile_bindings(raw, cue):
    rows = {}
    for family, group in normalize(raw).get('surface', {}).items():
        ref = cue(group, 'step', f'{family} run')
        if ref: rows[family] = ref
    return {'surface': rows} if rows else {}


def references(raw):
    # Protect BOTH old groups until migration is confirmed.
    return {group for rows in validated(raw).values() for group in rows.values()}
