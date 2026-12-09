"""Generate Studio plugin native-layer profiles from registered, published clips.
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


class UnsupportedUpperBodyTopology(ValueError):
    """Valid authored hierarchy without a supported independent upper branch."""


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
        # Preserve exact authored names in the mask; match naming families only.
        return bool(re.fullmatch(r'(?:spine(?:[._]\d+)?|bip\d+ spine(?:[._]?\d+)?)', name.lower()))
    bridges = [n for n, p in parents.items() if spine(n) and spine(p) and not spine(parents[p])]
    if len(bridges) != 1:
        raise UnsupportedUpperBodyTopology('expected exactly one upper-body bridge')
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
        raise UnsupportedUpperBodyTopology('upper-body mask contains lower-body bones')
    if not any('foot' in n.lower() for n in set(parents) - set(upper)):
        raise UnsupportedUpperBodyTopology('no independently animated foot bones')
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


def catalog_profiles(root=ROOT, *, allow_incomplete=False, exclusions=None, include_player_idle=False):
    """Enumerate actual registered attack bindings and direct Run/Walk partners.

    Missing locomotion is a coverage blocker, not permission to invent a clip.
    NPC rows are additionally checked with the live equipment resolver in Studio.
    """
    from native_layer_batch import inventory, is_current_publication
    plan = inventory(root, allow_incomplete=allow_incomplete)
    if exclusions is not None:
        exclusions.extend(plan["excludedSources"])
    candidates = {row['key']: row for row in plan['candidates']}
    domains = {}
    for kind, rig_doc, anim_doc in (('character', 'character-archetypes', 'character-animations'),
                                    ('monster', 'monsters', 'monster-animations'),
                                    ('npc', 'npcs', 'npc-animations')):
        char = kind == 'character'
        rigs = read_manifest(root, rig_doc)['archetypes' if char else 'items']
        domains[kind] = (read_manifest(root, anim_doc), {r['id' if char else 'slug']: r for r in rigs})
    result = []
    for target in plan['targets']:
        kind, identity = target['kind'], target['identity']
        char = kind == 'character'
        manifest, rigs = domains[kind]
        candidate = candidates[target['key']]
        mask = plan['masks'][candidate['maskId']]
        owner = 'characterId' if char else 'monster_slug'
        clip_field = 'clipId' if char else 'clip_id'
        for slot in (('run', 'walk', 'combat_idle') if char and include_player_idle else ('run', 'walk')):
            rows = [b for b in manifest['bindings'] if b[owner] == identity and b['slot'] == slot]
            shared_block = False
            if char:
                exact = [b for b in rows if b.get('scope') == 'weapon' and b.get('weaponSet') == target['weaponSet']]
                rows = exact or [b for b in rows if b.get('scope') == 'base']
                # Shared locomotion is not in today's catalog. Do not silently
                # undercount future shared rows; require resolver coverage first.
                family = rigs[identity]['race']
                if any(b['family'] == family and b['slot'] == slot and
                       (b['scope'] == 'base' or (b['scope'] == 'weapon' and b.get('weaponSet') == target['weaponSet']))
                       for b in manifest.get('shared', [])):
                    if not allow_incomplete:
                        raise ValueError('shared locomotion requires catalog resolver coverage: ' + identity)
                    shared_block = True
            # NPC partners are additionally verified by the live PublishedRows
            # equipment contract before each Studio test.
            base = dict(identity=identity, kind=kind, bindingId=target['bindingId'],
                        weaponSet=target['weaponSet'], locomotionSlot=slot,
                        candidateKey=target['key'], parents=mask['parents'], upper=mask['upper'],
                        bridge=mask['bridge'], skeletonSignature=mask['skeletonSignature'],
                        sourceCarrier=candidate['sourceCarrier'], attack=candidate['source'])
            if shared_block:
                result.append(dict(base, coverageBlock='shared locomotion requires resolver coverage: ' + slot))
                continue
            if not rows:
                result.append(dict(base, coverageBlock='missing registered ' + slot))
            for row in rows:
                if allow_incomplete and not is_current_publication(manifest, row[clip_field]):
                    result.append(dict(base, coverageBlock='locomotion not currently published: ' + row[clip_field]))
                    continue
                clip = published_clip(manifest, row[clip_field])
                source_row = next(c for c in manifest['clips'] if c['id'] == clip['clipId'])
                if allow_incomplete:
                    clip['revision'] = str(source_row['revision'])
                if allow_incomplete and source_row[owner] not in rigs:
                    result.append(dict(base, coverageBlock='locomotion authoring rig unavailable: ' + clip['clipId']))
                    continue
                source_rig = rigs[source_row[owner]]
                skeleton = source_rig['skeleton'] if char else json.loads(source_rig['skeleton_json'])
                result.append(dict(base, run=clip, runCarrier=source_carrier(skeleton)))
    return result


def plugin_profiles(root=ROOT):
    data = json.dumps(catalog_profiles(root), ensure_ascii=True, sort_keys=True)
    delimiter = '='
    while ']' + delimiter + ']' in data:
        delimiter += '='
    return ('-- Generated from current manifests by native_layer_trial.py.\n'
            'return game:GetService("HttpService"):JSONDecode([' + delimiter + '[' + data + ']' + delimiter + '])\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True, help='write generated plugin profiles')
    args = parser.parse_args()
    args.output.write_text(plugin_profiles(), encoding='utf-8')


if __name__ == '__main__':
    main()
