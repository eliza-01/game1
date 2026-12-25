"""Location Asset library read view and generated manifest projections."""
from pathlib import Path
import json

from services import location_asset_taxonomy as taxonomy
from services import location_collision_blueprint, location_lod_resource
from services import mesh_visual_appearance as appearance
from services.projection_io import atomic_text
from services.retired_col_mesh import strip_options
from services.texture_alpha import texture_uses_alpha
from services.texture_atlas_registry import parse_filename

SCHEMA_VERSION = 6
PROJECT = "game1"
CATEGORY_LABELS = taxonomy.CATEGORY_LABELS


def _texture_current(row: dict) -> bool:
    return bool(
        str(row.get("texture_asset_id") or "")
        and str(row.get("texture_published_sha256") or "") == str(row.get("texture_sha256") or "")
    )


def _status(row: dict) -> str:
    model_current = bool(row.get('model_asset_id') and
        row.get('model_published_sha256') == row.get('model_sha256'))
    if not row.get('model_path'):
        return 'INCOMPLETE'
    if row.get('appearanceMode') == 'material':
        if model_current:
            return 'PUBLISHED'
    elif not row.get('atlasVariantId'):
        return 'INCOMPLETE'
    elif model_current and _texture_current(row):
        return 'PUBLISHED'
    return 'UPDATE_AVAILABLE' if row.get('model_asset_id') else 'LOCAL_ONLY'


def decorate(store, row, atlas_catalog=None) -> dict:
    """Only a direct binding determines the effective image publication."""
    result = dict(row)
    result['lod1'] = location_lod_resource.describe(store, result['slug'])
    result['fbxAnalysis'] = store._fbx_analysis(result)
    result['rigManifest'] = (store.rig_manifest(str(result.get('slug') or ''),
                             str(result.get('model_asset_id') or ''))
                             if result.get('model_asset_id') else None)
    analysis = result['fbxAnalysis']
    # Legacy static publications have no v2 rig manifest. A SHA-bound
    # inspection proves the *published* FBX contains no skeleton; Studio
    # independently checks its loaded geometry for Bones and RootPart.
    result['needsFbxInspection'] = bool(
        result.get('model_asset_id') and not result['rigManifest']
        and result.get('model_sha256')
        and result.get('model_sha256') == result.get('model_published_sha256')
        and analysis is None)
    result['legacyStaticPublication'] = bool(
        result.get('model_asset_id') and not result['rigManifest']
        and result.get('model_sha256')
        and result.get('model_sha256') == result.get('model_published_sha256')
        and isinstance(analysis, dict)
        and isinstance(analysis.get('meshes'), list) and analysis['meshes']
        and not analysis.get('unassignedArmatures')
        and not any(mesh.get('bones') or str(mesh.get('name', '')).casefold() == 'rig_carrier'
                    for mesh in analysis['meshes']))
    try:
        stored_options = json.loads(result.pop('mesh_options_json', '{}') or '{}')
        result['meshOptions'] = strip_options(stored_options) if isinstance(stored_options, dict) else {}
    except (ValueError, TypeError):
        result['meshOptions'] = {}

    atlas_catalog = store.atlases.catalog() if atlas_catalog is None else atlas_catalog
    binding = store.atlases.binding('location_asset', str(result.get('slug') or ''))
    result['destructible'] = bool(result.get('destructible'))
    collision = location_collision_blueprint.latest(store, result['slug'])
    # A Collision Blueprint v2 is relative to a specific published visual
    # Mesh ID. Replacing an FBX may replace the mesh and/or remove its rig.
    # Keep immutable history, but never apply an anchor that cannot be
    # verified against the CURRENT publication's Mesh ID inventory.
    stale_collision = False
    if (collision and result.get('model_asset_id')
            and collision['blueprint'].get('schemaVersion') == 2):
        anchor_id = collision['blueprint']['anchor']['meshId']
        with store.connect() as db:
            inventory_row = db.execute(
                'SELECT meshes_json FROM location_asset_mesh_id_inventory '
                'WHERE asset_slug=? AND model_asset_id=?',
                (result['slug'], str(result.get('model_asset_id') or ''))).fetchone()
        try:
            published_ids = {str(part['meshId']) for part in
                json.loads(inventory_row['meshes_json'])} if inventory_row else set()
        except (TypeError, ValueError, KeyError):
            published_ids = set()
        stale_collision = anchor_id not in published_ids
    result['collisionBlueprintNeedsCapture'] = stale_collision
    result['collisionBlueprintRetainedRevision'] = collision['revision'] if collision else 0
    active_collision = None if stale_collision else collision
    result['collisionBlueprintRevision'] = active_collision['revision'] if active_collision else 0
    result['collisionBlueprintPartCount'] = len(active_collision['blueprint']['parts']) if active_collision else 0
    result['collisionBlueprint'] = active_collision['blueprint'] if active_collision else None
    result['collisionBlueprintSha256'] = active_collision['sha256'] if active_collision else ''
    result['surfaceMaterial'] = result.get('surface_material') or 'default'
    result['appearanceMode'] = result.get('appearance_mode') or 'atlas'
    result['visualMaterial'] = result.get('visual_material') or 'SmoothPlastic'
    result['visualColor'] = result.get('visual_color') or '#FFFFFF'
    result['alphaEnabled'] = bool(result.get('alpha_enabled', 0))
    result['materialDefinition'] = taxonomy.MATERIAL_BY_ID.get(result['surfaceMaterial'], taxonomy.MATERIAL_BY_ID['default']).copy()
    for field, default in (('texture_path',''),('texture_filename',''),('texture_sha256',''),
                           ('texture_asset_id',None),('texture_published_sha256',''),
                           ('texture_moderation_state',''),('texture_reference_slug','')):
        result.setdefault(field,default)
    if binding:
        result.update(texture_path=binding['source_path'],
            texture_filename=binding['original_filename'],
            texture_sha256=binding['source_sha256'],
            texture_asset_id=binding['published_id'],
            texture_published_sha256=binding['published_sha256'],
            texture_moderation_state=binding['moderation_state'],
            atlasVariantId=binding['variant_id'],
            atlasFamily=binding['atlas_key'],
            atlasResolution=binding['resolution'],
            bindingRevision=binding['revision'],
            # An unacknowledged *atlas binding* is not proof that any
            # placed mesh is stale. Only a Studio Find report can establish
            # an actionable difference. Keep the unverified state neutral.
            studioSyncStatus=('synced' if binding['syncStatus'] == 'synced' else 'unverified'),
            atlasVariants=store.atlases.attached_variants('location_asset', result['slug']))
    result.setdefault('atlasVariants', store.atlases.attached_variants('location_asset', result['slug']))
    result['textureUsesAlpha'] = (texture_uses_alpha(store.root, str(result.get('texture_path') or ''))
                                   if binding and binding['current'] else None)
    # A variant is the stable identity; its current published Image ID is
    # resolved only when exporting/loading. Image ID is never authored.
    variant_lookup = {int(v['id']): v for family in atlas_catalog
                      for v in family.get('variants', [])}
    mesh_atlases_current = True
    for mesh_name, settings in result['meshOptions'].items():
        if not isinstance(settings, dict) or not appearance.uses_atlas(settings.get('appearanceMode')):
            continue
        variant_id = settings.get('atlasVariantId', 0)
        if not variant_id:
            continue  # inherited asset atlas is validated by _status
        variant = variant_lookup.get(variant_id)
        if variant and variant['current']:
            settings['texture_asset_id'] = str(variant['published_id'])
        else:
            mesh_atlases_current = False
            settings['texture_asset_id'] = ''
    result['meshAtlasesCurrent'] = mesh_atlases_current
    if result['appearanceMode'] == 'material':
        # No active texture identity, even when a historical atlas remains
        # attached for an explicit future switch back to atlas mode.
        result.update(texture_asset_id=None, texture_path='', texture_filename='',
                      texture_sha256='', texture_published_sha256='',
                      atlasVariantId=0, atlasVariants=[], bindingRevision=int(result.get('revision') or 1),
                      textureUsesAlpha=None)
    result['atlasLegacyWarning'] = bool(binding and not parse_filename(result['texture_filename']))
    result['status'] = _status(result)
    if not result['meshAtlasesCurrent'] and result['status'] == 'PUBLISHED':
        result['status'] = 'UPDATE_AVAILABLE' if result.get('model_asset_id') else 'LOCAL_ONLY'
    result['category_label'] = CATEGORY_LABELS.get(result.get('category'), str(result.get('category') or ''))
    return result


def list_rows(store) -> list[dict]:
    with store.connect() as connection:
        rows = [dict(row) for row in connection.execute(
            "SELECT * FROM location_assets ORDER BY category,name_en,slug"
        ).fetchall()]
    atlas_catalog = store.atlases.catalog()
    decorated = [decorate(store, row, atlas_catalog) for row in rows]
    # Read-only library presentation: reuse the scan inventory already in SQLite.
    # No Roblox asset loads, no inference from names in an FBX.
    with store.connect() as db:
        inventories = db.execute('SELECT asset_slug,model_asset_id,meshes_json '
            'FROM location_asset_mesh_id_inventory').fetchall()
    by_version = {(record['asset_slug'],str(record['model_asset_id'])):
        json.loads(record['meshes_json']) for record in inventories}
    for item in decorated:
        item['publishedVisualMeshes'] = [
            {'meshId':entry['meshId'],'name':name}
            for entry in by_version.get((item['slug'],str(item.get('model_asset_id') or '')),[])
            for name in entry.get('visualNames',[])
        ]
    return decorated


def snapshot(store) -> dict:
    items = store.list()
    with store.connect() as db:
        aliases = {row['old_slug']: row['current_slug'] for row in db.execute(
            'SELECT old_slug,current_slug FROM location_asset_slug_aliases ORDER BY old_slug')}
    # Studio ownership must understand retained identities after a rename.
    # Keep the top-level map for runtime compatibility and also attach the
    # bounded reverse list to each authoring row consumed by DecoManager.
    by_current: dict[str, list[str]] = {}
    for old_slug, current_slug in aliases.items():
        by_current.setdefault(current_slug, []).append(old_slug)
    for item in items:
        item['aliases'] = sorted(by_current.get(item['slug'], []))
    return {
        "schemaVersion": SCHEMA_VERSION,
        "project": PROJECT,
        "options": store.options(),
        "aliases": aliases,
        "atlases": store.atlases.catalog(),
        "items": items,
        "summary": {
            "registered": len(items),
            "published": sum(1 for item in items if item["status"] == "PUBLISHED"),
            "changed": sum(1 for item in items if item["status"] == "UPDATE_AVAILABLE"),
        },
    }


def _lua_string(value: str) -> str:
    return json.dumps(str(value), ensure_ascii=False)


def _lua_value(value) -> str:
    if isinstance(value, dict):
        return 'table.freeze({' + ','.join('['+json.dumps(str(k))+']=' +
            _lua_value(v) for k,v in sorted(value.items())) + '})'
    if type(value) is bool:
        return 'true' if value else 'false'
    if value is None:
        return 'nil'
    return json.dumps(value, ensure_ascii=False)


def export(root: Path, snapshot: dict) -> None:
    manifest_path = root / "assets/manifests/location-assets.json"
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    atomic_text(manifest_path, json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n")

    registry_path = root / "src/shared/world/LocationAssetRegistry.luau"
    registry_path.parent.mkdir(parents=True, exist_ok=True)
    lines = [
        "-- generated. do not edit by hand.",
        "return table.freeze({",
        f"\tschemaVersion = {SCHEMA_VERSION},",
        '\tproject = "game1",',
        "\tassets = table.freeze({",
    ]
    for row in snapshot["items"]:
        lines.extend([
            f"\t\t[{_lua_string(row['slug'])}] = table.freeze({{",
            f"\t\t\tslug = {_lua_string(row['slug'])},",
            f"\t\t\tname = {_lua_string(row['name_en'])},",
            f"\t\t\tcategory = {_lua_string(row['category'])},",
            f"\t\t\tsurfaceMaterial = {_lua_string(row.get('surfaceMaterial') or 'default')},",
            f"\t\t\tappearanceMode = {_lua_string(row.get('appearanceMode') or 'atlas')},",
            f"\t\t\tvisualMaterial = {_lua_string(row.get('visualMaterial') or 'SmoothPlastic')},",
            f"\t\t\tvisualColor = {_lua_string(row.get('visualColor') or '#FFFFFF')},",
            f"\t\t\talphaEnabled = {str(bool(row.get('alphaEnabled'))).lower()},",
            f"\t\t\trobloxMaterial = {_lua_string(row.get('visualMaterial') if appearance.uses_material(row.get('appearanceMode')) else '')},",
            f"\t\t\tsoundFamily = {_lua_string(row['materialDefinition']['soundFamily'])},",
            f"\t\t\tstatus = {_lua_string(row['status'])},",
            f"\t\t\tmodelAssetId = {_lua_string(row.get('model_asset_id') or '')},",
            f"\t\t\tlod1ModelAssetId = {_lua_string(row['lod1'].get('modelAssetId') or '') if row['lod1']['status'] == 'PUBLISHED' else _lua_string('')},",
            f"\t\t\tlod1Status = {_lua_string(row['lod1']['status'])},",
            f"\t\t\ttextureAssetId = {_lua_string(row.get('texture_asset_id') or '')},",
            ("\t\t\ttextureUsesAlpha = " + (
                "nil" if row.get('textureUsesAlpha') is None else
                str(row['textureUsesAlpha']).lower()) + ","),
            f"\t\t\tatlasVariantId = {int(row.get('atlasVariantId') or 0)},",
            f"\t\t\tbindingRevision = {int(row.get('bindingRevision') or 0)},",
            f"\t\t\tdestructible = {str(bool(row.get('destructible'))).lower()},",
            f"\t\t\tmeshOptions = {_lua_value(row.get('meshOptions') or {})},",
            "\t\t}),",
        ])
    lines.extend(["\t}),", "\taliases = table.freeze({"])
    for old_slug, new_slug in sorted(snapshot.get('aliases', {}).items()):
        lines.append(f"\t\t[{_lua_string(old_slug)}] = {_lua_string(new_slug)},")
    lines.extend(["\t}),", "})", ""])
    atomic_text(registry_path, "\n".join(lines))
