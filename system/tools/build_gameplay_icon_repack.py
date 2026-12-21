"""Repack the reviewed Eyesland UI glyphs into three local 128px-cell atlases.

Requires the external artist masters selected in MASTER_SHA256. This only copies
existing cell pixels or downscales an approved PNG; never changes originals,
writes live assignments, touches the registry, or publishes to Roblox.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path
import sys

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services import gameplay_icon_library as icons
from services.texture_atlas_registry import parse_filename

SOURCE_ATLASES = (
    'interface_actions_01_1024x512_atlas',
    'interface_items_01_768x640_atlas',
    'interface_skills_01_768x384_atlas',
    'interface_adventure_01_768x512_atlas',
)
REVIEW = 'gameplay_icon_repack_v2.json'
CELL, PAD, VISIBLE_ALPHA = 128, 2, 8
FAMILIES = {
    'hud': (6, 5, ('controls', 'world_interactions', 'shops', 'frames')),
    'inventory': (8, 7, ('currency', 'weapons', 'tools', 'equipment', 'resources', 'consumables', 'keys')),
    'abilities': (5, 4, ('skills', 'emotes')),
}
MASTER_SHA256 = {
    "badge.bigsword_02.png": "c02943fed4d43f596c045664185fa562b13aabfdfc525c45e4eaae83edcf48c0",
    "badge.bow_02.png": "863884635254878007abf1b5132201ae8fe3571d75650870b322c8751726c68a",
    "badge.chest_open_02.png": "6a5347b14d97e60c628c6ba1d3af3d3bd5d28af020ba2b3402c620d25a8c0a81",
    "badge.coins_02.png": "eacc38df1cb35fb806f504fae67d9d096f509a6b96dbefa6218bf7928a84ebd3",
    "badge.cooking_02.png": "49536c4601a5f1c0bce0f898717d23e70fcc3249d8520230350f030112d5097a",
    "badge.dagger_02.png": "85e22d1e5a8e596fe15949e9a5c6685325886c642e2b8ce5762c73e51b3beb29",
    "badge.dialogue_02.png": "82e80d6597b733d158738f4e6f1de49021a7b73c70768b2ddc52aafa1d2869fd",
    "badge.door_closed_02.png": "84c351bc2681c8d21ac66d2833aede84478982d308c3b865a9c59b34248fbe36",
    "badge.door_open_02.png": "b6fcbabd36026fc8b228aa98f2e28e644905b2a7e615920baf6cf1b5f959fdf4",
    "badge.fire_02.png": "9fe6fa9d7b562cbdb928aee335ce2714756b1eaac822167176d516253cfd9f79",
    "badge.lock_closed_02.png": "b3262a519241f9261ec603d4a257f52227f44d3ee34a111fe5af9897ebcb870a",
    "badge.lock_open_02.png": "54e4408b05ac29d8e64f603ebc83336ea2f7d48260a8854910cce55d2aa1df17",
    "badge.plant_02.png": "5caf3cde6f79e2d819c09ecd5d21527ec74151b3f8d501cdf54e12c97a6261ce",
    "badge.raise_02.png": "14845ad1ea113d137be2c80afd42224ebac068c53dec1d0eb26e14a8793bd15d",
    "badge.water_bucket_02.png": "8099b191a358af4ab5f513a99301f7448d602b767a7f6427d105b1d33cb18e2b",
    "badge.water_can_02.png": "15f7220e31c76f0fe1a06976d0fa00992abd26256bad74a7a176ae9d72d5055f",
    "badge.window_open_02.png": "7475e922cc19c3728cd5c494f1206a12e8b79f4c31bf7f1d4dc10084079ea30b",
    "button.attack_02.png": "62806fc82053101535f9706c9ec4835f5552945c368ae8c84505491ecc9bb387",
    "button.auto_attack_02.png": "1c50d8b8ac0ddfd0e7d7bf2e2b940bc7a625e5fd4f86686d2e7f85267287471f",
    "button.emotes_05.png": "89070303b8191b9a405d20d86f0c3199ec36591b462ffae76741a03f512e8407",
    "button.hotbar_page_01.png": "3c516e5d4d5e71ca08d1d19b176284fe1471da1b2e0c624c0f02b2e2a176dcf5",
    "button.jump_02.png": "46d33bb21eb145ca5bfacd4d7d0f830fd7582e2267abbcf7f7a2a1371b0d2669"
}
WORLD = frozenset(('chest_open', 'cooking', 'dialogue', 'door_closed', 'door_open', 'fire',
                  'lock_closed', 'lock_open', 'plant', 'raise', 'water_bucket', 'water_can', 'window_open'))
FOOD = frozenset(('blueberry', 'cabbage', 'carrot', 'chicken_raw', 'chicken_roasted', 'cucumber',
                  'eggs', 'fried_eggs', 'meat', 'onion', 'potion', 'pumpkin', 'radish', 'soup',
                  'strawberry', 'tomato', 'vegetable_salad', 'white_berry'))
EMOTES = ('bow', 'clap', 'confused', 'dance', 'laugh', 'nod_yes', 'shake_no', 'victory', 'wave')
ADDED = {
    'HotbarPage': 'button.hotbar_page', 'EmotesToggle': 'button.emotes', 'FrameBadge': 'frame.badge',
    **{f'emote.{slug}': f'emote.{slug}' for slug in EMOTES},
}
ARCHIVE = {
    'all_icons_atlas_1024x768': 'historical overlapping composite atlas',
    'assets/icons/legacy': 'historical artwork, including unbound trash and superseded frame variants',
    'assets/ui/house-interaction and mobile-actions': 'historical emoji art superseded by gameplay atlas',
    'button.settings_white_01.png': 'standalone white mask not approved for use',
    'button.emotes_02.png and button.emotes_03.png': 'superseded by approved waving hand _05',
    'interface_gameplay_01_new_actions_strip.png and interface_gameplay_01_new_badges_strip.png': 'historical baked reference strips',
    'buff and monster icon catalogs': 'separate established code-native pixel artwork and previews',
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def classify(key):
    """new id, family, subgroup, approved frameless PNG (if replacing a cell)."""
    ns, slug = key.split('.', 1)
    if ns == 'badge':
        if slug == 'sword':
            return 'action.attack', 'hud', 'controls', 'button.attack_02.png'
        if slug == 'run':
            return 'action.jump', 'hud', 'controls', 'button.jump_02.png'
        if slug == 'coins':
            return 'currency.coins_classic', 'inventory', 'currency', 'badge.coins_02.png'
        if slug in ('bigsword', 'bow', 'dagger'):
            return 'weapon.' + ('greatsword' if slug == 'bigsword' else slug), 'inventory', 'weapons', key + '_02.png'
        if slug in WORLD:
            new_slug = 'pickup' if slug == 'raise' else slug
            return 'interaction.' + new_slug, 'hud', 'world_interactions', key + '_02.png'
    if ns == 'button':
        if slug == 'auto_attack':
            return 'action.auto_attack', 'hud', 'controls', 'button.auto_attack_02.png'
        if slug == 'auto_attack_slashes':
            return 'action.auto_attack_slashes', 'hud', 'controls', None
        return key, 'hud', 'controls', 'button.emotes_05.png' if slug == 'emotes' else None
    if ns == 'frame':
        return key, 'hud', 'frames', None
    if ns == 'shop':
        return key, 'hud', 'shops', None
    if ns in ('skill', 'emote'):
        return key, 'abilities', 'skills' if ns == 'skill' else 'emotes', None
    if ns == 'slot':
        return key, 'inventory', 'equipment', None
    if ns == 'item':
        if slug in ('pickaxe_swing', 'shovel_swing'):
            return 'tool.' + slug, 'inventory', 'tools', None
        if slug.startswith('newbie_'):
            return key, 'inventory', 'tools', None
        if slug.startswith('rusty_') or slug == 'arrow_quiver':
            return key, 'inventory', 'weapons', None
        if slug in FOOD:
            return key, 'inventory', 'consumables', None
        if slug in ('chest_key', 'house_key'):
            return key, 'inventory', 'keys', None
        if slug == 'gold':
            return key, 'inventory', 'currency', None
        if slug in ('iron_ore', 'planks', 'steel', 'wood'):
            return key, 'inventory', 'resources', None
    raise ValueError(f'No icon classification for {key}')


def tile_from_master(master_dir, name):
    data = (master_dir / name).read_bytes()
    if sha(data) != MASTER_SHA256[name]:
        raise ValueError(f'Approved icon changed: {name}')
    with Image.open(io.BytesIO(data)) as master:
        if master.format != 'PNG' or master.mode != 'RGBA' or master.size != (1254, 1254):
            raise ValueError(f'Unexpected approved master format: {name}')
        bounds = master.getchannel('A').point(lambda alpha: 255 if alpha >= VISIBLE_ALPHA else 0).getbbox()
        if not bounds:
            raise ValueError(f'Approved master has no visible glyph: {name}')
        body = master.crop(bounds)
        scale = (CELL - 2*PAD) / max(body.size)
        size = tuple(max(1, round(length*scale)) for length in body.size)
        body = body.resize(size, Image.Resampling.LANCZOS)
        tile = Image.new('RGBA', (CELL, CELL))
        tile.paste(body, ((CELL-size[0])//2, (CELL-size[1])//2))
    return tile, {'master': name, 'sha256': MASTER_SHA256[name], 'visibleBounds': list(bounds)}


def baseline_from_current(root):
    explicit = icons.assignments(root)
    return {
        state: explicit.get(state, {'atlas': icons.GAMEPLAY_ATLAS, 'sprite': default})
        for state, default in icons.DEFAULTS.items() if default or state in explicit
    }


def build(root, master_dir, frozen_baseline=None):
    old_folder = icons.folder(root)
    entries, moves, sources = {}, {}, {}
    for family in SOURCE_ATLASES:
        definition = icons.read_map(root, family)
        data = (old_folder / definition['image']).read_bytes()
        sources[family] = sha(data)
        with Image.open(io.BytesIO(data)) as atlas:
            if atlas.mode != 'RGBA' or atlas.size != (definition['width'], definition['height']):
                raise ValueError(f'Unexpected source atlas format: {family}')
            for old, rect in sorted(definition['sprites'].items()):
                key, category, group, master = classify(old)
                if key in entries:
                    raise ValueError(f'Packed icon id is not unique: {key}')
                if rect['size'] != [CELL, CELL]:
                    raise ValueError(f'Expected an original {CELL}px cell: {old}')
                if master:
                    tile, origin = tile_from_master(master_dir, master)
                else:
                    x, y = rect['offset']
                    tile = atlas.crop((x, y, x+CELL, y+CELL))
                    origin = {'atlas': family, 'sprite': old, 'sha256': sources[family]}
                entries[key] = (category, group, tile, origin, definition.get('presentationCrops', {}).get(old))
                moves.setdefault(family, {})[old] = key
    tile, origin = tile_from_master(master_dir, 'button.hotbar_page_01.png')
    entries['button.hotbar_page'] = ('hud', 'controls', tile, origin, None)
    if {entry[3]['master'] for entry in entries.values() if 'master' in entry[3]} != set(MASTER_SHA256):
        raise ValueError('Selected master list is incomplete or has a stale alternate')
    names = {
        category: f'interface_{category}_02_{cols*CELL}x{rows*CELL}_atlas'
        for category, (cols, rows, _) in FAMILIES.items()
    }
    refs = {sprite: {'atlas': names[row[0]], 'sprite': sprite} for sprite, row in entries.items()}
    baseline = frozen_baseline if frozen_baseline is not None else baseline_from_current(root)
    effective = {state: refs[moves[ref['atlas']][ref['sprite']]] for state, ref in baseline.items()}
    if set(effective) & set(ADDED):
        raise ValueError('The frozen source crosswalk overlaps the newly introduced consumers')
    effective.update({state: refs[sprite] for state, sprite in ADDED.items()})
    outputs, families = {}, {}
    for category, (cols, rows, group_order) in FAMILIES.items():
        name = names[category]
        filename = name + '.png'
        width, height = cols*CELL, rows*CELL
        parsed = parse_filename(filename)
        if (parsed['width'], parsed['height']) != (width, height) or not icons.NAME.fullmatch(name) or max(width,height) > 1024:
            raise ValueError(f'Invalid target atlas name: {name}')
        pack = sorted((key for key, row in entries.items() if row[0] == category),
                      key=lambda key: (group_order.index(entries[key][1]), key))
        if not pack or len(pack) > cols*rows:
            raise ValueError(f'Packed icon count exceeds grid capacity: {name}')
        atlas = Image.new('RGBA', (width, height))
        sprites, groups, crops = {}, {}, {}
        for i, key in enumerate(pack):
            _, group, tile, _, crop = entries[key]
            x, y = (i%cols)*CELL, (i//cols)*CELL
            if tile.getchannel('A').getextrema()[0] != 0:
                raise ValueError(f'No transparency in sprite: {key}')
            atlas.paste(tile, (x, y))  # No mask: keep the original RGB and alpha samples.
            sprites[key] = {'offset': [x,y], 'size': [CELL,CELL]}
            groups[key] = group
            if crop is not None:
                crops[key] = crop
        data = {'image':filename, 'width':width, 'height':height, 'cell':CELL, 'padding':PAD,
                'category':category, 'sprites':sprites, 'spriteGroups':groups,
                'standaloneSprites': [key for key in pack if key.startswith(('action.', 'button.', 'interaction.', 'shop.'))],
                'recommendedBindings': {state: ref['sprite'] for state, ref in effective.items() if ref['atlas']==name}}
        if crops:
            data['presentationCrops'] = crops
        stream = io.BytesIO()
        atlas.save(stream, format='PNG', compress_level=9)
        png = stream.getvalue()
        outputs[filename] = png
        outputs[name+'.json'] = icons.encoded(data)
        families[category] = {
            'name':name, 'count':len(pack), 'width':width, 'height':height,
            'sha256':sha(png), 'bytes':len(png),
        }
    review = {
        'schemaVersion': 1, 'families': names, 'familyStats': families,
        'sha256': {v['name']: v['sha256'] for v in families.values()}, 'sourceAtlasSha256': sources,
        'sources': {sprite: row[3] for sprite,row in entries.items()},
        'moves': {family:{old: refs[key] for old,key in rows.items()} for family,rows in moves.items()},
        'baselineAssignments': baseline, 'candidateAssignments': effective,
        'archiveNotes': ARCHIVE, 'unassignedAlternates': ['action.auto_attack_slashes','currency.coins_classic'],
    }
    outputs[REVIEW] = icons.encoded(review)
    return outputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--master-dir', type=Path, required=True, help='reviewed eyesland-icons-frameless PNGs')
    parser.add_argument('--check', action='store_true', help='verify byte-exact existing pack without writes')
    args = parser.parse_args()
    folder = icons.folder(ROOT)
    review = folder / REVIEW
    frozen = json.loads(review.read_bytes())['baselineAssignments'] if review.exists() else None
    outputs = build(ROOT, args.master_dir, frozen)
    changed = [name for name, data in outputs.items()
               if (folder/name).exists() and (folder/name).read_bytes() != data]
    missing = [name for name in outputs if not (folder/name).exists()]
    if changed or args.check and missing:
        raise SystemExit(f'Atlas pack is stale/incomplete: {changed + missing}; do not overwrite reviewed art')
    if not args.check:
        for name in missing:
            with (folder/name).open('xb') as f:
                f.write(outputs[name])
    for family in json.loads(outputs[REVIEW])['familyStats'].values():
        icons.read_map(ROOT, family['name'], presentation=True)
        print(f"{family['name']}: {family['count']} icons, SHA-256 {family['sha256']}")


if __name__ == '__main__':
    main()

