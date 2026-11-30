"""Generate a Studio-only native-layer trial from registered, published clips.
No writes to canonical manifests, source animations, registry, or Roblox assets.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]


def read_manifest(root, name):
    return json.loads((root / 'assets/manifests' / (name + '.json')).read_text(encoding='utf-8'))


def source_carrier(skeleton):
    name = skeleton.get("armature")
    if not isinstance(name, str) or not name.strip() or name in {b["name"] for b in skeleton["bones"]}:
        raise ValueError("missing or ambiguous source armature")
    return name


def upper_mask(bones):
    parents = {b['name']: b.get('parent') or '' for b in bones}
    if len(parents) != len(bones) or not parents or any(not name for name in parents):
        raise ValueError('ambiguous authored bone names')
    for name in parents:
        visited = set()
        current = name
        while current:
            if current in visited or current not in parents:
                raise ValueError('invalid skeleton ancestry: ' + name)
            visited.add(current)
            current = parents[current]
    def spine(name):
        return bool(re.fullmatch(r'spine(?:[._]\d+)?', name.lower()))
    bridges = [n for n, p in parents.items() if spine(n) and spine(p) and not spine(parents[p])]
    if len(bridges) != 1:
        raise ValueError('expected exactly one upper-body bridge')
    bridge = bridges[0]
    def in_branch(name):
        while name:
            if name == bridge:
                return True
            name = parents[name]
        return False
    upper = sorted(n for n in parents if in_branch(n))
    lower_tokens = ('pelvis', 'hip', 'thigh', 'shin', 'calf', 'foot', 'toe', 'leg', 'paw', 'hoof', 'heel')
    if any(token in n.lower() for n in upper for token in lower_tokens):
        raise ValueError('upper-body mask contains lower-body bones')
    if not any('foot' in n.lower() for n in set(parents) - set(upper)):
        raise ValueError('no independently animated foot bones')
    return parents, upper, bridge


def published_clip(manifest, clip_id):
    rows = [c for c in manifest['clips'] if c['id'] == clip_id]
    if len(rows) != 1:
        raise ValueError('missing or ambiguous clip: ' + clip_id)
    row = rows[0]
    asset_id = str(row.get('assetId', row.get('asset_id', '')))
    published = row.get('publishedSha256', row.get('published_sha256'))
    if (row.get('status') != 'PUBLISHED' or not asset_id.isdigit() or not published
            or published != row.get('sha256')):
        raise ValueError('clip is not a current publication: ' + clip_id)
    return {'clipId': clip_id, 'assetId': asset_id, 'sha256': published}


def profiles(root=ROOT):
    chars = read_manifest(root, 'character-archetypes')['archetypes']
    char_clips = read_manifest(root, 'character-animations')
    monsters = read_manifest(root, 'monsters')['items']
    monster_clips = read_manifest(root, 'monster-animations')
    result = []
    for identity in ('human_male', 'gremlin'):
        if identity == 'human_male':
            rig = next(x for x in chars if x['id'] == identity)
            skeleton = rig['skeleton']
            manifest = char_clips
            attack = 'human_male__weapon__1hs__attack__01'
            run = 'human_male__weapon__1hs__run__01'
        else:
            rig = next(x for x in monsters if x['slug'] == identity)
            skeleton = json.loads(rig['skeleton_json'])
            manifest = monster_clips
            attack = 'monster__gremlin__attack__01'
            run = 'monster__gremlin__run__00'
        parents, upper, bridge = upper_mask(skeleton['bones'])
        result.append(dict(identity=identity, parents=parents, upper=upper, bridge=bridge,
                           sourceCarrier=source_carrier(skeleton),
                           attack=published_clip(manifest, attack), run=published_clip(manifest, run)))
    return result


def command(root=ROOT):
    base = root / 'system/tools/native_animation_layers'
    # JSON string -> Luau long bracket literal; use a delimiter not in data.
    data = json.dumps(profiles(root), ensure_ascii=True, sort_keys=True)
    delimiter = '='
    while ']' + delimiter + ']' in data:
        delimiter += '='
    return ('local profiles = game:GetService("HttpService"):JSONDecode([' + delimiter + '[' + data + ']' + delimiter + '])\n'
            'local Compiler = (function()\n' + (base / 'ClipCompiler.lua').read_text(encoding='utf-8') + '\nend)()\n'
            + (base / 'StudioTrial.luau').read_text(encoding='utf-8'))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True, help='write a command-bar script; must not already exist')
    args = parser.parse_args()
    script = command()
    with args.output.open('x', encoding='utf-8') as out:
        out.write(script)
    print('M683 Studio trial: ' + str(args.output))


if __name__ == '__main__':
    main()
