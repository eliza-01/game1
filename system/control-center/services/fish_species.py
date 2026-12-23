"""Read the same canonical species catalog as Luau; no inventory or catch state."""
import json
import re
from pathlib import Path
from .rarity_contract import WEAPON_RARITIES

MANIFEST = 'src/shared/fishing/FishSpeciesData.model.json'

def load(root):
    model = json.loads((Path(root) / MANIFEST).read_text(encoding='utf-8'))
    data = json.loads(model['properties']['Value'])
    if model['className'] != 'StringValue' or data['schemaVersion'] != 1:
        raise ValueError('Invalid fish species catalog')
    ids = set()
    for row in data['species']:
        if (set(row) != {'id', 'name', 'rarity', 'model'}
                or not re.fullmatch(r'fish_[a-z0-9_]+', row['id'])
                or row['id'] in ids or row['rarity'] not in WEAPON_RARITIES
                or set(row['name']) != {'en-us', 'ru-ru'}
                or any(not isinstance(s, str) or not s.strip() for s in row['name'].values())
                or row['model'] != {'kind': 'stub'}):
            raise ValueError('Invalid fish species')
        ids.add(row['id'])
    return data
