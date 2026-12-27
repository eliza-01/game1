"""M684 authoring-only inventory and batch candidate preparation.

Use the M683 compiler; never change a binding, publish a clip or enable a
Runtime path. The generated command is for Studio Edit, not Play.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re

from native_layer_trial import ROOT, read_manifest, upper_mask, published_clip, source_carrier, UnsupportedUpperBodyTopology

MASK_VERSION = 'upper-v2'


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, ensure_ascii=True,
                                     separators=(',', ':')).encode('utf-8')).hexdigest()


def unique(rows, key):
    result = {}
    for row in rows:
        value = row[key]
        if not value or value in result:
            raise ValueError('missing or duplicate identity: ' + str(value))
        result[value] = row
    return result


def is_current_publication(manifest, clip_id):
    # Invalid/missing identity is still a hard error; ordinary draft, changed
    # or pending moderation clips must not prevent unrelated work.
    rows = [c for c in manifest['clips'] if c['id'] == clip_id]
    if len(rows) != 1:
        raise ValueError('missing or ambiguous clip: ' + clip_id)
    row = rows[0]
    return (row.get('status') == 'PUBLISHED'
            and str(row.get('assetId', row.get('asset_id', ''))).isdigit()
            and row.get('publishedSha256', row.get('published_sha256')) == row.get('sha256')
            and bool(row.get('sha256'))
            and row.get('moderationState', row.get('moderation_state')) == 'Approved')


def inventory(root=ROOT, *, allow_incomplete=False):
    compiler = (root / 'system/tools/native_animation_layers/ClipCompiler.lua').read_bytes()
    # Normalize CRLF so Windows checkout does not invalidate identities.
    compiler_hash = hashlib.sha256(compiler.replace(b'\r\n', b'\n')).hexdigest()
    candidates = {}
    masks = {}
    targets = []
    missing_weapon_bindings = []
    excluded_sources = []
    for kind, rig_doc, clip_doc in (
        ('character', 'character-archetypes', 'character-animations'),
        ('monster', 'monsters', 'monster-animations'),
        ('npc', 'npcs', 'npc-animations'),
    ):
        char = kind == 'character'
        rig_key = 'id' if char else 'slug'
        owner_key = 'characterId' if char else 'monster_slug'
        clip_key = 'clipId' if char else 'clip_id'
        rigs = unique(read_manifest(root, rig_doc)['archetypes' if char else 'items'], rig_key)
        manifest = read_manifest(root, clip_doc)
        bindings = unique(manifest['bindings'], 'id')
        clips = unique(manifest['clips'], 'id')
        profiles = unique(manifest['profiles'], owner_key)
        attacks = [(b[owner_key], b) for b in bindings.values() if b['slot'] == 'attack'
                   and (not char or b.get('scope') in ('weapon', 'base')) and b[owner_key] in rigs]
        # Shared character rows are explicit source bindings, not inferred by
        # similar names. Inventory all candidate consumers even when a local
        # variant currently wins; the resolver remains the final authority.
        if char:
            for shared in manifest.get('shared', []):
                if shared.get('slot') != 'attack' or shared.get('scope') not in ('weapon', 'base'):
                    continue
                source = bindings[shared['sourceBindingId']]
                if (source['slot'] != 'attack' or source.get('scope') != shared['scope']
                        or source.get('weaponSet', '') != shared.get('weaponSet', '')
                        or source['variant'] != shared['variant']):
                    raise ValueError('invalid shared attack binding')
                if allow_incomplete and not is_current_publication(manifest, source[clip_key]):
                    excluded_sources.append(dict(kind=kind, identity=source[owner_key], bindingId=source["id"], reason="SOURCE_NOT_CURRENT"))
                    continue
                published = published_clip(manifest, source[clip_key])
                if shared.get('status') != 'PUBLISHED' or str(shared.get('assetId')) != published['assetId']:
                    raise ValueError('stale shared attack publication')
                family_targets = [r for r in rigs.values() if r['race'] == shared['family']]
                if not family_targets:
                    raise ValueError('shared attack has no family target')
                attacks.extend((r['id'], source) for r in family_targets)
        if char:
            for identity in sorted(rigs):
                available = {b.get("weaponSet") for target, b in attacks if target == identity
                             and b.get("scope") == "weapon"}
                for weapon in sorted(set(manifest["weaponSets"]) - available):
                    missing_weapon_bindings.append(dict(identity=identity, weaponSet=weapon))
        seen = set()
        for identity, binding in sorted(attacks, key=lambda x: (x[0], x[1]['id'])):
            if (identity, binding['id']) in seen:
                continue
            seen.add((identity, binding['id']))
            if allow_incomplete and not is_current_publication(manifest, binding[clip_key]):
                excluded_sources.append(dict(kind=kind, identity=identity, bindingId=binding["id"], reason="SOURCE_NOT_CURRENT"))
                continue
            rig = rigs[identity]
            skeleton = rig['skeleton'] if char else json.loads(rig['skeleton_json'])
            signature = skeleton['signature'] if char else rig['skeleton_signature']
            profile_sig = profiles[identity]['skeletonSignature' if char else 'skeleton_signature']
            if not signature or signature != profile_sig:
                if allow_incomplete and char:
                    excluded_sources.append(dict(kind=kind, identity=identity, bindingId=binding['id'], reason='SKELETON_PROFILE_MISMATCH'))
                    continue
                raise ValueError('skeleton/profile mismatch: ' + identity)
            try:
                parents, upper, bridge = upper_mask(skeleton['bones'])
            except UnsupportedUpperBodyTopology as exc:
                # A non-biped actor cannot use the upper-branch parity trial.
                # Keep its existing runtime fallback and expose coverage, not a
                # false READY or a global HTTP failure. Bad ancestry/signatures
                # remain hard errors; strict authoring batches still fail closed.
                if not allow_incomplete or char:
                    raise
                excluded_sources.append(dict(kind=kind, identity=identity, bindingId=binding['id'],
                                             reason='UNSUPPORTED_UPPER_BODY_TOPOLOGY',
                                             coverageBlock='Unsupported upper-body topology: ' + str(exc)))
                continue
            source = published_clip(manifest, binding[clip_key])
            row = clips[source['clipId']]
            if not re.fullmatch(r'[a-fA-F0-9]{64}', source['sha256']):
                raise ValueError('invalid source checksum: ' + source['clipId'])
            if str(row.get('moderationState', row.get('moderation_state', ''))) != 'Approved':
                raise ValueError('source is not approved: ' + source['clipId'])
            source['revision'] = str(row['revision'])
            if allow_incomplete and row[owner_key] not in rigs:
                excluded_sources.append(dict(kind=kind, identity=identity, bindingId=binding['id'], reason='SOURCE_AUTHORING_RIG_UNAVAILABLE'))
                continue
            source_rig = rigs[row[owner_key]]
            source_skeleton = source_rig['skeleton'] if char else json.loads(source_rig['skeleton_json'])
            carrier = source_carrier(source_skeleton)
            if carrier in parents:
                raise ValueError('source armature collides with target bone: ' + carrier)
            mask = dict(skeletonSignature=signature, parents=parents, upper=upper, bridge=bridge,
                        maskVersion=MASK_VERSION)
            mask_id = digest(mask)
            masks.setdefault(mask_id, mask)
            fingerprint = dict(source=source, skeletonSignature=signature, maskId=mask_id,
                               maskVersion=MASK_VERSION, compilerSha256=compiler_hash, priority='Action2',
                               sourceCarrier=carrier, allowSyntheticRoot=not char)
            key = digest(fingerprint)
            candidate = candidates.setdefault(key, dict(fingerprint, key=key, consumers=[]))
            consumer = dict(kind=kind, identity=identity, bindingId=binding['id'],
                            weaponSet=binding.get('weaponSet', binding.get('weapon_set', '')),
                            variant=binding['variant'], scope=binding.get('scope', 'actor'))
            candidate['consumers'].append(consumer)
            targets.append(dict(consumer, key=key))
        # Missing actor registrations must not silently become complete coverage.
        for binding in bindings.values():
            if binding['slot'] != 'attack' or (char and binding.get('scope') not in ('weapon', 'base')):
                continue
            if binding[owner_key] not in rigs and not (char and any(
                    s.get('sourceBindingId') == binding['id'] for s in manifest.get('shared', []))):
                raise ValueError('attack owner has no registered rig: ' + binding[owner_key])
    if not targets and not allow_incomplete:
        raise ValueError('no registered attack bindings')
    return dict(schemaVersion=1, status='CANDIDATES_ONLY', masks=masks, candidates=list(candidates.values()),
                targets=targets, missingWeaponBindings=missing_weapon_bindings, excludedSources=excluded_sources,
                nativeGate='NOT_RUN', publicationAllowed=False)


def command(root=ROOT):
    data = json.dumps(inventory(root), ensure_ascii=True, sort_keys=True, separators=(',', ':'))
    delimiter = '='
    while ']' + delimiter + ']' in data:
        delimiter += '='
    base = root / 'system/tools/native_animation_layers'
    return ('local plan = game:GetService("HttpService"):JSONDecode([' + delimiter + '[' + data + ']' + delimiter + '])\n'
            'local Compiler = (function()\n' + (base / 'ClipCompiler.lua').read_text(encoding='utf-8') + '\nend)()\n'
            + (base / 'StudioBatch.luau').read_text(encoding='utf-8'))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--plan', action='store_true', help='print read-only coverage JSON')
    group.add_argument('--output', type=Path, help='create a Studio Edit batch command')
    args = parser.parse_args()
    if args.plan:
        print(json.dumps(inventory(), ensure_ascii=False, indent=2))
    else:
        script = command()
        with args.output.open('x', encoding='utf-8') as out:
            out.write(script)
        print('M684 Studio candidate batch: ' + str(args.output))


if __name__ == '__main__':
    main()
