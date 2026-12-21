"""Read-only dry-run and whole-set activation of the staged gameplay icon repack."""
import hashlib
import json
import re

from services import gameplay_icon_library as library

MANIFEST = 'gameplay_icon_repack_v2.json'
GROUP_IDS = ('hud', 'inventory', 'abilities')


def _digest(data):
    return hashlib.sha256(data).hexdigest()


def _load(root):
    path = library.folder(root) / MANIFEST
    if not path.is_file():
        return None
    data = json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(data, dict):
        raise ValueError('Invalid icon set draft')
    families = data.get('families')
    if not isinstance(families, dict) or set(families) != set(GROUP_IDS):
        raise ValueError('Icon set must contain all three atlas families')
    if any(not isinstance(atlas, str) or not library.NAME.fullmatch(atlas)
           or not atlas.startswith('interface_' + group + '_02_') for group, atlas in families.items()):
        raise ValueError('Invalid icon set atlas name')
    return data


def _is_new(data, ref):
    return ref and ref['atlas'] in data['families'].values()


def _check_destination(maps, ref):
    if (not isinstance(ref, dict) or ref.keys() != {'atlas', 'sprite'}
            or not all(isinstance(value, str) for value in ref.values())
            or ref['atlas'] not in maps or ref['sprite'] not in maps[ref['atlas']]['sprites']):
        raise ValueError('Invalid new icon reference')
    return ref


def _build(registry, data, current):
    root, folder = registry.root, library.folder(registry.root)
    families = data['families']
    maps = {}
    reviews = []
    hashes = {}
    expected = data.get('sha256')
    if not isinstance(expected, dict) or set(expected) != set(families.values()) or any(
        not isinstance(value, str) or not re.fullmatch(r'[0-9a-f]{64}', value) for value in expected.values()
    ):
        raise ValueError('Invalid atlas hashes in icon set draft')
    for group in GROUP_IDS:
        atlas = families[group]
        packed = library.read_map(root, atlas)
        if packed.get('category') != group or not packed.get('spriteGroups'):
            raise ValueError('Missing atlas classification for ' + atlas)
        sha = _digest((folder / packed['image']).read_bytes())
        if expected[atlas] != sha:
            raise ValueError('Staged atlas bytes changed; regenerate the icon set draft: ' + atlas)
        registered = library.published(registry, atlas)
        hashes[atlas] = [sha, _digest((folder / (atlas + '.json')).read_bytes())]
        reviews.append({'id': group, 'atlas': atlas, 'sha256': sha, 'approved': library.approved(registered),
                        'assetId': str(registered['published_id']) if registered else None})
        maps[atlas] = packed

    moves = data.get('moves')
    if not isinstance(moves, dict) or library.GAMEPLAY_ATLAS not in moves:
        raise ValueError('The icon set draft does not cover the original HUD atlas')
    known_names = set(library.names(root))
    for old_atlas, old_sprites in moves.items():
        if old_atlas not in known_names or old_atlas in maps or not isinstance(old_sprites, dict):
            raise ValueError('Invalid source in icon crosswalk')
        if old_sprites.keys() != library.read_map(root, old_atlas)['sprites'].keys():
            raise ValueError('Icon crosswalk does not cover every source sprite in ' + old_atlas)
        for ref in old_sprites.values():
            _check_destination(maps, ref)

    suggested = data.get('candidateAssignments')
    if not isinstance(suggested, dict) or suggested.keys() - library.DEFAULTS.keys():
        raise ValueError('Invalid icon set candidate assignments')
    for ref in suggested.values():
        _check_destination(maps, ref)
    refs = {}
    for key, active in library.effective(current).items():
        if active:
            # Remap the current art, not whatever happened to be selected when packing.
            old = moves.get(active['atlas'])
            refs[key] = old[active['sprite']] if old is not None else active
        elif key in suggested:
            refs[key] = suggested[key]
    refs = library.validate(root, refs)
    ready = all(record['approved'] for record in reviews)
    stamp = _digest(library.encoded({
        'from': current, 'assignments': refs, 'hashes': hashes,
        'reviewed': [(row['assetId'], row['approved']) for row in reviews],
    }))
    return refs, {'ready': ready, 'changed': refs != current, 'planRevision': stamp,
                  'families': reviews, 'assignmentCount': len(refs)}


def overview(registry, current):
    try:
        data = _load(registry.root)
        return _build(registry, data, current)[1] if data is not None else None
    except (OSError, ValueError, KeyError, TypeError) as error:
        return {'ready': False, 'changed': False, 'error': str(error), 'families': []}


def prepare_save(registry, old, payload):
    """Use only the existing assignment revision/save/export path; never upload."""
    data = _load(registry.root)
    if 'repackRevision' in payload:
        if data is None or 'assignments' in payload:
            raise ValueError('Apply icon set requires only the assignment and icon set revisions')
        refs, plan = _build(registry, data, old)
        if not plan['ready']:
            raise ValueError('Every new atlas must be current and approved before applying the icon set')
        if payload['repackRevision'] != plan['planRevision']:
            raise ValueError('Icon set draft changed; reload before applying it')
        return refs
    refs = library.validate(registry.root, payload.get('assignments'))
    if data is not None and any(_is_new(data, ref) for ref in refs.values()):
        if not any(_is_new(data, ref) for ref in old.values()):
            raise ValueError('Apply the complete icon set before assigning any icons from it')
        for atlas in {ref['atlas'] for ref in refs.values() if _is_new(data, ref)}:
            variant = library.published(registry, atlas)
            if not library.approved(variant) or data['sha256'].get(atlas) != variant['source_sha256']:
                raise ValueError('New atlas must match the reviewed icon set and stay approved: ' + atlas)
    return refs
