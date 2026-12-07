"""Balance identity -> visual identity. Never substitutes gameplay attributes."""
import re
from mnpc_asset_naming import species_slug, model_variant

REF = re.compile(r'(monster|npc):([a-z0-9_]{1,64})\Z')
SLUG = re.compile(r'[a-z0-9_]{1,64}\Z')
REQUIRED_SLOTS = frozenset(('walk', 'run', 'combat_idle', 'attack', 'death'))


def primary(data, slug):
    """Legacy slug-authored zones use the lowest explicitly assigned row."""
    return next((r for r in data['monsters'] if data['monsterModels'].get(r['id']) == slug), None)


class ModelIndex:
    def __init__(self, models):
        self.by_slug = {m['slug']: m for m in models}
        self.by_name = {}
        for model in self.by_slug.values():
            name = str(model.get('name_en') or '').lower()
            if name:
                self.by_name.setdefault(name, []).append(model)

    def direct(self, data, row):
        assigned = data['monsterModels'].get(row['id'])
        if assigned is not None:
            return self.by_slug.get(assigned)
        candidates = self.by_name.get(row['nameEn'].lower(), ())
        if len(candidates) == 1:
            return candidates[0]
        # An additional visual variant must not invalidate an existing name-based
        # balance mapping. Default to _01 only inside one unambiguous species.
        if candidates and len({species_slug(m["slug"]) for m in candidates}) == 1:
            primary = [m for m in candidates if model_variant(m["slug"]) == 1]
            if len(primary) == 1:
                return primary[0]
        return None


def direct(data, row, models):
    return ModelIndex(models).direct(data, row)


class Resolver:
    """Request-scoped indexes and readiness cache: one check per model, not per level."""
    def __init__(self, data, stores):
        self.data = data
        self.stores = stores
        self.indexes = {kind: ModelIndex(store.monsters.list()) for kind, store in stores.items()}
        self._ready = {}

    def direct(self, row):
        return self.indexes['monster'].direct(self.data, row)

    def readiness(self, kind, slug):
        key = (kind, slug)
        if key not in self._ready:
            ready = self.stores[kind].readiness(slug)
            missing = REQUIRED_SLOTS - set(ready['publishedAnimationSlots'])
            if missing and kind == 'npc':
                ready = {**ready, 'ready': False, 'reasons': ready['reasons'] + ['Stub needs: ' + ', '.join(sorted(missing))]}
            self._ready[key] = ready
        return self._ready[key]

    def resolve(self, row):
        selected = self.direct(row)
        if selected:
            ready = self.readiness('monster', selected['slug'])
            if ready['ready']:
                return selected, 'monster', False, ready
        kind, slug = self.data['monsterStub'].split(':', 1)
        index = self.indexes.get(kind)
        candidate = index.by_slug.get(slug) if index else None
        if candidate:
            return candidate, kind, True, self.readiness(kind, slug)
        return None, None, True, {'ready': False, 'reasons': ['Configured stub model is missing.']}
