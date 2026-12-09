"""M792: numeric-only monster rarity curve; no extra species or spawn IDs."""
TIERS = ('hard', 'rare', 'mystic', 'immortal', 'hero')
PROFILES = ('origin', *TIERS)
BASE_CAP = 35
MAX_OFFSET = 49
MAX_EFFECTIVE_LEVEL = BASE_CAP + MAX_OFFSET
STAT_FIELDS = ('hp', 'damage', 'critChance', 'xp', 'gold')
TAIL_STEPS = 5


def limits():
    return {'tiers': list(PROFILES), 'baseLevelCap': BASE_CAP,
            'maxOffset': MAX_OFFSET, 'maxEffectiveLevel': MAX_EFFECTIVE_LEVEL}


def validate_offsets(offsets, number):
    if not isinstance(offsets, dict) or set(offsets) != set(PROFILES):
        raise ValueError('Monster rarity offsets: expected all six tiers')
    previous = -1
    for tier in PROFILES:
        value = number(offsets[tier], 0, MAX_OFFSET, 'Monster rarity ' + tier)
        if tier == 'origin' and value != 0:
            raise ValueError('Origin offset must be zero')
        if value <= previous:
            raise ValueError('Monster rarity offsets must strictly increase')
        previous = value


def curve(data, number, field_bounds):
    """Extrapolate only beyond the base cap, once per export (not per spawn).

    Average net growth across the last five transitions, anchored at level 35.
    No reduction beyond 35; crit chance stays at the last authored value.
    Integer arithmetic avoids floating point drift; round half-up.
    Reject an unrepresentable extension rather than silently clamp its stats.
    """
    extension = {}
    for kind in ('melee', 'ranged'):
        rows = [r for r in data['monsters'] if r['type'] == kind]
        anchor, start = rows[-1], rows[-1-TAIL_STEPS]
        growth = {key: max(0, int(anchor[key])-int(start[key]))
                  for key in STAT_FIELDS if key != 'critChance'}
        result = []
        for level in range(BASE_CAP+1, MAX_EFFECTIVE_LEVEL+1):
            row = {'level': level, 'critChance': anchor['critChance']}
            for key, step in growth.items():
                row[key] = int(anchor[key]) + (2*step*(level-BASE_CAP) + TAIL_STEPS)//(2*TAIL_STEPS)
            for key in STAT_FIELDS:
                lo, hi = field_bounds[key]
                number(row[key], lo, hi, f'Rarity curve {kind} level {level} {key}', key != 'critChance')
            result.append(row)
        extension[kind] = result
    return {'baseLevelCap': BASE_CAP, 'maxEffectiveLevel': MAX_EFFECTIVE_LEVEL,
            'extension': extension}
