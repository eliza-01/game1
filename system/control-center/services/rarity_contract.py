"""One ordered tier vocabulary; historical names only at storage ingress."""

TIERS = ('uncommon', 'rare', 'mystic', 'immortal', 'hero')
WEAPON_RARITIES = ('common', *TIERS)
MONSTER_PROFILES = WEAPON_RARITIES
LEGACY_WEAPON = {'mythical': 'mystic', 'legendary': 'hero'}
LEGACY_MONSTER = {'origin': 'common', 'hard': 'uncommon'}


def canonical(value, vocabulary, legacy=None):
    if isinstance(value, str):
        value = (legacy or {}).get(value, value)
        if value in vocabulary:
            return value
    raise ValueError(f'Invalid rarity: expected {", ".join(vocabulary)}')
