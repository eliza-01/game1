"""One surface bank; read old authoring banks without destroying conflicts."""
SOURCES = ('surface',)
LEGACY = ('terrain', 'assets')
FAMILIES = ('ground', 'grass', 'snow', 'stone', 'sand', 'metal', 'wood')


# Roblox native materials only. Authored asset semantics are independent.
NATIVE_DEFAULTS = {
    'Ground': 'ground', 'Mud': 'ground', 'Grass': 'grass', 'LeafyGrass': 'grass',
    'Snow': 'snow', 'Ice': 'snow', 'Glacier': 'snow', 'Sand': 'sand', 'Salt': 'sand',
    **dict.fromkeys(('Rock', 'Slate', 'Basalt', 'CrackedLava', 'Limestone', 'Granite', 'Marble',
                     'Concrete', 'Brick', 'Cobblestone', 'Pavement', 'Pebble', 'Asphalt',
                     'CeramicTiles', 'ClayRoofTiles', 'RoofShingles', 'Plaster'), 'stone'),
    'Sandstone': 'ground',
    **dict.fromkeys(('Metal', 'CorrodedMetal', 'DiamondPlate', 'Foil'), 'metal'),
    'Wood': 'wood', 'WoodPlanks': 'wood',
    **dict.fromkeys(('Plastic', 'SmoothPlastic', 'Neon', 'Fabric', 'Glass', 'ForceField',
                     'Air', 'Water', 'Cardboard', 'Carpet', 'Leather', 'Rubber'), ''),
}


NATIVE_SOURCES = ('terrain', 'parts')


def _native_overrides(raw):
    if not isinstance(raw, dict) or set(raw) - set(NATIVE_DEFAULTS):
        raise ValueError('Unknown Roblox material')
    if any(not isinstance(family, str) or family not in (*FAMILIES, '') for family in raw.values()):
        raise ValueError('Unknown Roblox material category')
    # Air and Water are not solid contacts; keep their dedicated behavior.
    if any(raw.get(name) for name in ('Air', 'Water')):
        raise ValueError('Air and Water cannot be solid contact categories')
    return {name: family for name, family in raw.items() if family != NATIVE_DEFAULTS[name]}


def category_overrides(raw):
    """Normalize old shared overrides into two independent sparse native maps.

    This is read-compatible with M800g/h, including existing generated data.
    An omitted source in the new format means defaults, not the other source.
    """
    if not isinstance(raw, dict):
        raise ValueError('Invalid native material categories')
    if set(raw) & set(NATIVE_SOURCES):
        if set(raw) - set(NATIVE_SOURCES):
            raise ValueError('Unknown or mixed native material source')
        maps = {source: _native_overrides(rows) for source, rows in raw.items()}
    else:
        shared = _native_overrides(raw)
        maps = {source: dict(shared) for source in NATIVE_SOURCES}
    return {source: rows for source, rows in maps.items() if rows}


def category_snapshot(raw):
    overrides = category_overrides(raw)
    return {source: {**NATIVE_DEFAULTS, **overrides.get(source, {})} for source in NATIVE_SOURCES}


def category_save(raw):
    # Never allow an older open browser to silently collapse distinct settings.
    if not isinstance(raw, dict) or set(raw) != set(NATIVE_SOURCES):
        raise ValueError('Save both Terrain and Roblox Parts categories; reload the Sounds page')
    return category_overrides(raw)


def validated(raw):
    if not isinstance(raw, dict) or set(raw) - {'surface', *LEGACY} or ('surface' in raw and set(raw) & set(LEGACY)):
        raise ValueError('Unknown or mixed contact surface bank')
    result = {}
    for source, rows in raw.items():
        if not isinstance(rows, dict) or set(rows) - {*FAMILIES, 'earth'}:
            raise ValueError('Unknown contact material family')
        if any(not isinstance(group, str) for group in rows.values()):
            raise ValueError('Invalid contact sound group')
        if rows.get('earth') and rows.get('ground') and rows['earth'] != rows['ground']:
            raise ValueError('Conflicting Earth / Ground sound groups')
        bound = {('ground' if family == 'earth' else family): group for family, group in rows.items() if group}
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
