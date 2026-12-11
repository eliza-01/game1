"""Authoritative allowlist for Studio Place inventory, built from published Location Assets.

Never infer registration from Workspace names, Model attributes or categories.
"""
from __future__ import annotations

import hashlib
import json
import re

_ASSET_ID = re.compile(r'[1-9][0-9]{0,19}\Z')


def build_catalog(location_assets) -> dict:
    items = []
    for row in location_assets.snapshot()['items']:
        if row.get('status') not in ('PUBLISHED', 'UPDATE_AVAILABLE'):
            continue
        slug = str(row.get('slug') or '')
        model = str(row.get('model_asset_id') or '')
        atlas = str(row.get('texture_asset_id') or '')
        mode = str(row.get('appearanceMode') or 'atlas')
        if not _ASSET_ID.fullmatch(model) or (mode != 'material' and not _ASSET_ID.fullmatch(atlas)):
            continue
        if mode == 'material':
            atlas = ''
        history = location_assets.model_publication_ids(slug)
        inventory_rows = (location_assets.model_history_inventory(slug)
                          if hasattr(location_assets, 'model_history_inventory')
                          else location_assets.mesh_id_inventory(slug))
        inventory = {str(v['modelAssetId']): v for v in inventory_rows}
        if model not in history:
            history.insert(0, model)
        items.append({
            'slug': slug, 'aliases': (location_assets.aliases_for(slug)
                                     if hasattr(location_assets, 'aliases_for') else []),
            'modelAssetId': model, 'atlasAssetId': atlas,
            'publishedSha': str(row.get('model_published_sha256') or ''),
            'surfaceMaterial': str(row.get('surfaceMaterial') or 'default'),
            'appearanceMode': mode,
            'visualMaterial': str(row.get('visualMaterial') or 'SmoothPlastic'),
            'visualColor': str(row.get('visualColor') or '#FFFFFF'),
            'alphaEnabled': bool(row.get('alphaEnabled', False)),
            'meshOptions': row.get('meshOptions') or {},
            'collisionBlueprintRevision': int(row.get('collisionBlueprintRevision') or 0),
            'collisionBlueprintSha256': str(row.get('collisionBlueprintSha256') or ''),
            'collisionBlueprint': row.get('collisionBlueprint'),
            'robloxMaterial': str(row.get('visualMaterial') or 'SmoothPlastic') if mode in ('material', 'material_atlas') else '',
            'rigManifest': (location_assets.rig_manifest(slug, model)
                            if hasattr(location_assets, 'rig_manifest') else None),
            'legacyStaticPublication': bool(row.get('legacyStaticPublication')),
            'needsFbxInspection': bool(row.get('needsFbxInspection')),
            'models': [{'modelAssetId': identifier,
                        'meshes': inventory.get(identifier, {}).get('meshes', []),
                        'rigManifest': inventory.get(identifier, {}).get('rigManifest')}
                       for identifier in history],
        })
    items.sort(key=lambda a: a['slug'])
    data = {'schemaVersion': 1, 'domain': 'location_assets', 'items': items}
    # Mesh inventory is an observed cache; filling it during Scan must not
    # invalidate the immediately following repair token. Publication identity
    # and atlas bindings, not cache population, define the stable digest.
    identities = [{k: item[k] for k in ('slug', 'modelAssetId', 'atlasAssetId', 'publishedSha', 'surfaceMaterial', 'appearanceMode', 'visualMaterial', 'visualColor', 'robloxMaterial', 'alphaEnabled', 'collisionBlueprintRevision', 'collisionBlueprintSha256')}
                  | {'meshOptions': item['meshOptions'],
                     'versions': [model['modelAssetId'] for model in item['models']],
                     'aliases': item['aliases'],
                     'rigHash': (item.get('rigManifest') or {}).get('structuralHash', ''),
                     'versionRigHashes': [
                         (model.get('rigManifest') or {}).get('structuralHash', '')
                         for model in item['models']],
                     'legacyStatic': item['legacyStaticPublication'],
                     'inspectionNeeded': item['needsFbxInspection']}
                  for item in items]
    data['digest'] = hashlib.sha256(json.dumps(identities, sort_keys=True, separators=(',', ':')).encode()).hexdigest()
    return data


def validate_report(report: dict, catalog: dict) -> list[dict]:
    """Do not store untrusted Studio data referring to another domain/asset."""
    if not isinstance(report, dict) or report.get('schemaVersion') != 1:
        raise ValueError('invalid Place Registry scan schema')
    rows = report.get('placements')
    if not isinstance(rows, list) or len(rows) > 4096:
        raise ValueError('invalid Place Registry inventory size')
    known = {r['slug'] for r in catalog['items']}
    seen = set()
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError('Place Registry returned an invalid placement')
        if 'candidateSlugs' in row:
            candidates = row['candidateSlugs']
            if (row.get('slug') != '' or not isinstance(candidates, list)
                    or not 2 <= len(candidates) <= len(known)
                    or any(not isinstance(slug, str) or slug not in known for slug in candidates)
                    or len(set(candidates)) != len(candidates)
                    or row.get('ambiguous') is not True or row.get('canSync') is not False
                    or row.get('canRepair', False) is not False
                    or row.get('needsTransform', False) is not False):
                raise ValueError('invalid unresolved shared Mesh ID ownership')
        elif row.get('slug') not in known:
            raise ValueError('Place Registry returned an unregistered Location Asset')
        key = row.get('key')
        if not isinstance(key, str) or not re.fullmatch(r'p[1-9][0-9]{0,4}', key) or key in seen:
            raise ValueError('invalid/duplicate scanned placement key')
        seen.add(key)
        for field in ('name', 'path', 'meshId', 'textureId', 'placementId', 'status'):
            if not isinstance(row.get(field), str) or len(row[field]) > 1200:
                raise ValueError('invalid scanned placement field: ' + field)
        for flag in ('needsMesh', 'needsTexture', 'needsStructure', 'duplicateId', 'ambiguous', 'hasModel', 'canSync'):
            if type(row.get(flag)) is not bool:
                raise ValueError('invalid scan flag: ' + flag)
        if 'structuralState' in row and row['structuralState'] not in (
                'current','legacy_import_root','missing_rig_carrier','invalid_rig_carrier',
                'multiple_rig_carriers','bone_manifest_mismatch','published_structure_mismatch',
                'repair_required','manual_review_required'):
            raise ValueError('invalid structural State')
        for flag in ('canRepair', 'requiresRepublish', 'needsCanonicalReplacement', 'needsFbxInspection'):
            if flag in row and type(row[flag]) is not bool:
                raise ValueError('invalid scan flag: ' + flag)
        if (row.get('canRepair', False) and (row.get('requiresRepublish', False)
                or row.get('structuralState', 'current') != 'current')):
            raise ValueError('noncanonical Location placement cannot authorize Repair')
        if 'appearanceOverride' in row and type(row['appearanceOverride']) is not bool:
            raise ValueError('invalid Extra appearance flag')
        if row.get('appearanceOverride'):
            parts = row.get('extraAppearance')
            if (not isinstance(parts, list) or not 1 <= len(parts) <= 512
                    or any(not isinstance(p, dict) or any(
                        not isinstance(p.get(k), str) or len(p[k]) > 1200
                        for k in ('name', 'material', 'color', 'texture', 'materialVariant'))
                        or not re.fullmatch(r'#[0-9A-Fa-f]{6}', p['color'])
                        or type(p.get('surfaceAppearance')) is not bool for p in parts)):
                raise ValueError('invalid Extra appearance evidence')
        if 'needsRig' in row and type(row['needsRig']) is not bool:
            raise ValueError('invalid scan flag: needsRig')
        # Schema 1 older Studio plugins omit the new material-only flag.
        # Validate strictly when present, while allowing read-only historical scans.
        if 'needsCollision' in row and type(row['needsCollision']) is not bool:
            raise ValueError('invalid scan flag: needsCollision')
        if 'needsTransform' in row and type(row['needsTransform']) is not bool:
            raise ValueError('invalid scan flag: needsTransform')
        if row.get('needsTransform'):
            ratios = row.get('transformRatios')
            if (not row['canSync'] or not row.get('needsCollision') or row['ambiguous']
                    or row['duplicateId'] or row.get('needsMesh') or row.get('needsRig')
                    or not isinstance(ratios, list) or len(ratios) != 3
                    or any(type(v) not in (int, float) or not 0.001 <= v <= 1000 for v in ratios)):
                raise ValueError('unsafe Transform Sync evidence')
        for diagnostic in ('collisionError', 'transformWarning'):
            if diagnostic in row and (not isinstance(row[diagnostic], str) or len(row[diagnostic]) > 250):
                raise ValueError('invalid collision diagnostic')
        if 'needsRecapture' in row and type(row['needsRecapture']) is not bool:
            raise ValueError('invalid scan flag: needsRecapture')
        if 'needsMaterial' in row and type(row['needsMaterial']) is not bool:
            raise ValueError('invalid scan flag: needsMaterial')
        if 'needsAlpha' in row and type(row['needsAlpha']) is not bool:
            raise ValueError('invalid scan flag: needsAlpha')
        if 'needsPhysics' in row and type(row['needsPhysics']) is not bool:
            raise ValueError('invalid scan flag: needsPhysics')
        if not isinstance(row.get('issues'), list) or len(row['issues']) > 12 or any(
                not isinstance(s, str) or len(s) > 250 for s in row['issues']):
            raise ValueError('invalid diagnostic issues')
        if not isinstance(row.get('transform'), dict):
            raise ValueError('missing placement transform')
    # External ownership is evidence, not permission to mutate. None of these
    # entries gets a Place Registry selection key or a DecoManager Placement ID.
    protected = report.get('protected', [])
    if not isinstance(protected, list) or len(protected) > 4096:
        raise ValueError('invalid protected external inventory')
    valid_kinds = {'landscape_attachment', 'landscape_structure', 'unmanaged_package'}
    seen_paths = set()
    seen_external_keys = set()
    for item in protected:
        if not isinstance(item, dict) or item.get('kind') not in valid_kinds:
            raise ValueError('invalid protected external owner')
        if item.get('slug') not in known and item.get('slug') != '':
            raise ValueError('unknown protected asset slug')
        for field in ('name', 'path', 'ownerPath', 'slug', 'authorSlug',
                      'branchStrokeId', 'anchorKind', 'reason'):
            value = item.get(field)
            if not isinstance(value, str) or len(value) > 1200:
                raise ValueError('invalid protected owner field: ' + field)
        if (item['path'], item['slug']) in seen_paths or not item['path'] or not item['ownerPath']:
            raise ValueError('invalid or duplicate protected owner path')
        seen_paths.add((item['path'], item['slug']))
        if type(item.get('review')) is not bool or item.get('protectedFromRuntime') is not True:
            raise ValueError('unsafe protected owner record')
        # Only the verified LandscapePainter owner may be selected for
        # appearance-only Sync. No ownership migration or geometry mutation.
        key = item.get('key', '')
        can_sync = item.get('canSync', False)
        needs_texture = item.get('needsTexture', False)
        needs_cleanup = item.get('needsOwnerCleanup', False)
        needs_physics = item.get('needsPhysics', False)
        needs_collision = item.get('needsCollision', False)
        if not isinstance(key, str) or (key and not re.fullmatch(r'x[1-9][0-9]{0,4}',key)):
            raise ValueError('invalid protected appearance key')
        if (type(can_sync) is not bool or type(needs_texture) is not bool
                or type(needs_cleanup) is not bool
                or type(needs_physics) is not bool or type(needs_collision) is not bool):
            raise ValueError('invalid protected appearance flags')
        if key:
            if key in seen_external_keys:
                raise ValueError('duplicate protected appearance key')
            seen_external_keys.add(key)
        if can_sync and (not key or not (needs_texture or needs_cleanup or needs_physics or needs_collision) or item['kind'] != 'landscape_attachment'
                         or item['review'] or item['slug'] != item['authorSlug']):
            raise ValueError('unsafe external appearance Sync')
        if 'runtimeCandidate' in item and type(item['runtimeCandidate']) is not bool:
            raise ValueError('invalid Painter Runtime eligibility')
        if item.get('runtimeCandidate'):
            if (item['kind'] != 'landscape_attachment' or item['review']
                    or item['authorSlug'] != item['slug']
                    or any(item.get(flag) for flag in
                           ('canSync','needsTexture','needsCollision','needsPhysics','needsOwnerCleanup'))
                    or not isinstance(item.get('hierarchy'),list)
                    or not 1 < len(item['hierarchy']) <= 512
                    or not isinstance(item.get('pivotEvidence'),dict)
                    or not isinstance(item['pivotEvidence'].get('modelPivot'),list)
                    or len(item['pivotEvidence']['modelPivot']) != 12):
                raise ValueError('unsafe Painter Runtime evidence')
        if (item['kind'] == 'landscape_attachment'
                and (not item['authorSlug'] or item['authorSlug'] != item['slug'])
                and item['review'] is not True):
            raise ValueError('unreviewed LandscapePainter owner conflict')
    return rows
