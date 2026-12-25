"""Write routes for Location Asset registration, resources and publication."""
import re
from urllib.parse import unquote


def route(path, body, deps):
    if not path.startswith('/api/location-assets'):
        return None

    location_assets = deps["location_assets"]
    publication_credentials = deps["publication_credentials"]

    if path.startswith('/api/location-assets/') and path.endswith('/publish-pending-atlas'):
        from services.location_atlas_publication import publish_pending_atlas
        try:
            slug = path[len('/api/location-assets/'):-len('/publish-pending-atlas')].strip('/')
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            payload = body()
            if not isinstance(payload, dict) or type(payload.get('variantId')) is not int or type(payload.get('expectedRevision')) is not int:
                raise ValueError('variantId and expectedRevision must be integers')
            if payload['variantId'] <= 0 or payload['expectedRevision'] < 0:
                raise ValueError('invalid atlas publication revision')
            result = publish_pending_atlas(location_assets, slug,
                variant_id=payload['variantId'], expected_revision=payload['expectedRevision'],
                credentials=publication_credentials('game1 atlas first publication'),
                exports=[('Location Assets', location_assets.export),
                         ('Real Estate', deps['real_estate'].export)])
            return 200, result
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    # LOD1 is an optional, independently versioned Location Asset resource.
    # Neither staging nor publication mutates FULL, Atlas, placements or Studio.
    if path.startswith('/api/location-assets/') and path.endswith('/lod1-reuse'):
        slug = unquote(path[len('/api/location-assets/'):-len('/lod1-reuse')].strip('/'))
        try:
            from services.lod_reuse_catalog import selection, confirmed_source
            payload = selection(body())
            source = confirmed_source({'location': location_assets, 'house': deps['real_estate'], 'house_part': deps['real_estate']},
                                      payload['sourceDomain'], payload['sourceSlug'],
                                      payload['sourceRevision'], payload['sourceModelAssetId'])
            return 200, location_assets.reuse_lod1(slug, source, payload['expectedRevision'])
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/lod1-stage'):
        slug = unquote(path[len('/api/location-assets/'):-len('/lod1-stage')].strip('/'))
        try:
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'sourcePath', 'expectedRevision'}:
                raise ValueError('LOD1 stage requires sourcePath and expectedRevision')
            return (200, location_assets.stage_lod1(
                slug, payload['sourcePath'], payload['expectedRevision']))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/lod1-publish'):
        slug = unquote(path[len('/api/location-assets/'):-len('/lod1-publish')].strip('/'))
        try:
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'expectedRevision'}:
                raise ValueError('LOD1 publish requires expectedRevision only')
            return (200, location_assets.publish_lod1(
                slug, payload['expectedRevision'],
                publication_credentials('game1 location LOD1')))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/collision-blueprint'):
        try:
            slug = path[len('/api/location-assets/'):-len('/collision-blueprint')].strip('/')
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            return 200, location_assets.save_collision_blueprint(slug, body())
        except (ValueError, RuntimeError, OSError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/appearance'):
        try:
            slug = path[len('/api/location-assets/'):-len('/appearance')].strip('/')
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            return 200, location_assets.update_alpha(slug, body())
        except (ValueError, RuntimeError, OSError) as error:
            return 400, {'error': str(error)}

    if path == '/api/location-assets/inspect':
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('expected FBX inspection request')
            return 200, location_assets.inspect_source_fbx(str(payload.get('sourcePath') or ''))
        except (ValueError, RuntimeError, OSError) as error:
            return 400, {'error':str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/inspect-fbx'):
        try:
            slug = path[len('/api/location-assets/'):-len('/inspect-fbx')].strip('/')
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            return 200, location_assets.inspect_registered_fbx(slug)
        except Exception as error:
            return 400, {'error': str(error)}

    if path == "/api/location-assets":
        try:
            return 200, location_assets.register(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/location-assets/layout":
        try:
            payload = body()
            result = deps["deco_layouts"].save(payload)
            result["studioSave"] = deps["request_active_studio_save"]()
            return 200, result
        except Exception as error:
            return 400, {"error": str(error)}

    location_asset_prefix = "/api/location-assets/"
    if path.startswith(location_asset_prefix) and path.endswith('/atlas-binding'):
        slug = unquote(path[len(location_asset_prefix):-len('/atlas-binding')].strip('/'))
        try:
            payload = body()
            return (200, location_assets.select_atlas(
                slug, int(payload.get('variantId') or 0),
                int(payload.get('expectedRevision') or 0)))
        except Exception as error:
            return 400, {"error": str(error)}


    # M233: explicit, single-resource endpoint. Old Host Agents cannot accept
    # it as an ambiguous /publish request. Atlas publication uses only the
    # separate /api/texture-atlases/variants/<id>/publish route.
    # M242: identity migration is atomic and independent of FBX/Atlas publication.
    # Never route a slug change through create-only registration.
    location_asset_rename_suffix = "/rename-identity"
    if path.startswith(location_asset_prefix) and path.endswith(location_asset_rename_suffix):
        slug = unquote(path[len(location_asset_prefix):-len(location_asset_rename_suffix)].strip('/'))
        try:
            return 200, location_assets.rename_identity(slug, body())
        except (ValueError, OSError, RuntimeError) as error:
            return 400, {'error': str(error)}

    if path.startswith(location_asset_prefix) and path.endswith('/prepare-canonical-fbx'):
        slug = unquote(path[len(location_asset_prefix):-len('/prepare-canonical-fbx')].strip('/'))
        try:
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'expectedRevision'}:
                raise ValueError('expectedRevision is required for explicit rig authoring')
            from services.location_rig_authoring import prepare_canonical_fbx
            return 200, prepare_canonical_fbx(location_assets, slug, payload['expectedRevision'])
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    location_asset_model_suffix = "/publish-model"
    if path.startswith(location_asset_prefix) and path.endswith(location_asset_model_suffix):
        slug = unquote(path[len(location_asset_prefix):-len(location_asset_model_suffix)].strip("/"))
        try:
            payload = body()
            if not isinstance(payload, dict) or type(payload.get('forceModel', False)) is not bool:
                raise ValueError('invalid model-only publication request')
            if 'scope' in payload or 'atlasVariantId' in payload:
                raise ValueError('model publication cannot specify an atlas or another scope')
            before = location_assets.get(slug)
            if not before:
                raise ValueError('unknown Location Asset')
            atlas_before = str(before.get('texture_asset_id') or '')
            credentials = publication_credentials(str(payload.get('description') or 'game1 location model'))
            result = location_assets.publish(slug, credentials,
                scope='model', force_model=payload.get('forceModel', False))
            atlas_after = str(result.get('texture_asset_id') or '')
            if atlas_before != atlas_after:
                raise RuntimeError('Atlas ID changed during model-only publication; inspect concurrent operations')
            return (200, {'resourceKind': 'Model', 'slug': slug,
                             'model_asset_id': result.get('model_asset_id'),
                             'texture_asset_id': atlas_after,
                             'atlasUnchanged': True})
        except Exception as error:
            return 400, {'error': str(error)}

    location_asset_publish_suffix = "/publish"

    if path.startswith(location_asset_prefix) and path.endswith(location_asset_publish_suffix):
        slug = unquote(path[len(location_asset_prefix):-len(location_asset_publish_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 location asset"))
            scope = str(payload.get('scope') or 'changed')
            force_model = payload.get('forceModel') is True
            return (200, location_assets.publish(
                slug, credentials, scope=scope, force_model=force_model))
        except Exception as error:
            return 400, {"error": str(error)}
    return None
