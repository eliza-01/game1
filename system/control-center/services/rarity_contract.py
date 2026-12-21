"""One ordered tier vocabulary; historical names only at storage ingress."""

TIERS = ('uncommon', 'rare', 'mystic', 'immortal', 'hero')
WEAPON_RARITIES = ('common', *TIERS)
MONSTER_PROFILES = ('origin', *TIERS)
LEGACY_WEAPON = {'mythical': 'mystic', 'legendary': 'hero'}
LEGACY_MONSTER = {'hard': 'uncommon'}


def canonical(value, vocabulary, legacy=None):
    if isinstance(value, str):
        value = (legacy or {}).get(value, value)
        if value in vocabulary:
            return value
    raise ValueError(f'Invalid rarity: expected {", ".join(vocabulary)}')


def migrate_offsets(offsets):
    """Translate a saved pre-rename balance snapshot; reject a mixed/conflicting document."""
    normalized = {}
    for key, value in offsets.items():
        tier = canonical(key, MONSTER_PROFILES, LEGACY_MONSTER)
        if tier in normalized:
            raise ValueError('Duplicate monster rarity in saved offsets: ' + tier)
        normalized[tier] = value
    return normalized
