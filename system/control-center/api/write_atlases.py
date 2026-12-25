"""Write routes for shared atlas and gameplay icon authoring."""
from pathlib import Path
import re

from services.atlas_source_review import AtlasSourceReview
from services.mesh_authoring_policy import is_collision_mesh
from services.texture_atlas_registry import parse_filename


def export_shared_atlas(deps):
    location_assets = deps["location_assets"]
    exports = [('Location Assets', location_assets.export),
               ('Real Estate', deps['real_estate'].export)]
    for name, store in (('Weapons', deps.get('weapons')), ('Arrows', deps.get('arrows')),
                        ('NPCs', deps.get('npcs')), ('Monsters', deps.get('monsters'))):
        if store is not None:
            exports.append((name, store.export))
    if 'character_components' in deps:
        exports.append(('Characters', deps['character_components'].export))
    if 'character_assemblies' in deps:
        exports.append(('Character assemblies', deps['character_assemblies'].characters.export))
    from services.gameplay_icon_runtime import export as export_gameplay_icons
    exports.append(('Gameplay icons', lambda: export_gameplay_icons(location_assets.atlases)))
    warnings = []
    for label, export in exports:
        try:
            export()
        except Exception as error:
            warnings.append(f'{label} manifest export failed: {error}')
    return warnings


def route(path, body, deps):
    if not path.startswith(('/api/interface-icons/', '/api/texture-atlases')):
        return None

    location_assets = deps["location_assets"]
    publication_credentials = deps["publication_credentials"]

    if path in ('/api/interface-icons/import', '/api/interface-icons/assignments'):
        try:
            from services.gameplay_icon_library import import_atlas, save
            operation = import_atlas if path.endswith('/import') else save
            return 200, operation(location_assets.atlases, body())
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return 400, {'error': str(error)}

    if path == '/api/texture-atlases/gameplay-moderation':
        try:
            payload = body()
            if not isinstance(payload, dict) or set(payload) - {'atlas'}:
                raise ValueError('Gameplay moderation accepts atlas name only')
            from services.interface_icon_catalog import refresh_gameplay_moderation
            credentials = publication_credentials('game1 gameplay atlas moderation check')
            return 200, refresh_gameplay_moderation(location_assets.atlases, api_key=credentials['apiKey'], **({'name': payload['atlas']} if 'atlas' in payload else {}))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path == '/api/texture-atlases/preview-source':
        try:
            result=AtlasSourceReview(location_assets.atlases).inspect(body().get('sourcePath') or '')
            return 200,result
        except (ValueError,OSError) as error:
            return 400,{'error':str(error)}

    if path == '/api/texture-atlases/publish-reviewed':
        try:
            payload=body()
            if not isinstance(payload,dict):
                raise ValueError('atlas review payload required')
            credentials=publication_credentials('game1 atlas review')
            result=AtlasSourceReview(location_assets.atlases).publish(payload,credentials)
            # Open Cloud publication is already committed. Export failures must
            # NOT tell the operator to retry the upload (risking duplicate IDs).
            # Report partial exports explicitly for manual recovery instead.
            warnings = export_shared_atlas(deps)
            return 200, {**result, 'exportWarnings': warnings}
        except (ValueError,OSError,RuntimeError,KeyError) as error:
            return 400,{'error':str(error)}

    if path == '/api/texture-atlases/index-existing-weapons':
        # A user-initiated metadata import; never auto-publishes or syncs.
        try:
            payload = body()
            if not isinstance(payload, dict) or payload.get('confirm') is not True:
                raise ValueError('explicit confirmation required to index published weapon atlases')
            from services.weapon_atlas_index import index_existing_textures
            kind = str(payload.get('kind') or '')
            slug = str(payload.get('slug') or '')
            if kind and kind not in ('weapon', 'arrow'):
                raise ValueError('invalid legacy atlas consumer type')
            if (bool(kind) != bool(slug)) or (slug and not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}',slug)):
                raise ValueError('invalid legacy atlas consumer')
            report = index_existing_textures(location_assets.root, location_assets.atlases,
                kind_filter=kind, slug_filter=slug)
            warnings = []
            for name, store in (('Weapons', deps.get('weapons')), ('Arrows', deps.get('arrows'))):
                if store is not None:
                    try:
                        store.export()
                    except Exception as error:
                        warnings.append(f'{name}: {error}')
            report['exportWarnings'] = warnings
            return 200, report
        except (ValueError, OSError, RuntimeError) as error:
            return 400, {'error': str(error)}

    if path == '/api/texture-atlases/consumer-choice':
        # Shared HTTP transport; domain stores alone validate registration and
        # own effective bindings. Attaching never synchronizes Studio.
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('atlas consumer request must be an object')
            kind = str(payload.get('consumerType') or '')
            slug = str(payload.get('slug') or '').strip()
            part = str(payload.get('part') or '').strip()
            action = str(payload.get('action') or '')
            variant_id = int(payload.get('variantId') or 0)
            if kind == 'location_asset':
                row = location_assets.get(slug)
                consumer = slug
            elif kind == 'real_estate':
                row = deps['real_estate'].get(slug)
                if not row or part not in row.get('meshParts', []) or is_collision_mesh(part):
                    raise ValueError('choose a visual Real Estate mesh')
                consumer = f'{slug}:{part}'
            elif kind in ('weapon', 'arrow'):
                store = deps['weapons'] if kind == 'weapon' else deps['arrows']
                row = store.get(slug)
                consumer = slug
            else:
                raise ValueError('unsupported atlas consumer type')
            if not row:
                raise ValueError('unknown asset for atlas selection')
            if action == 'attach':
                variants = location_assets.atlases.attach(kind, consumer, variant_id)
                return 200, {'attachedVariants': variants, 'studioSyncRequired': False}
            if action == 'clear' and kind in ('weapon', 'arrow'):
                return 200, {'item': store.clear_atlas(slug), 'studioSyncRequired': True}
            if action != 'select':
                raise ValueError('unsupported atlas action')
            revision = int(payload.get('expectedRevision') or 0)
            if kind == 'location_asset':
                updated = location_assets.select_atlas(slug, variant_id, revision)
            elif kind in ('weapon', 'arrow'):
                updated = store.select_atlas(slug, variant_id, revision)
            else:
                updated = deps['real_estate'].select_atlas(slug, part, variant_id, revision, mode='existing')
            return 200, {'item': updated, 'studioSyncRequired': True}
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/texture-atlases/variants/') and path.endswith('/favorite'):
        try:
            raw = path[len('/api/texture-atlases/variants/'):-len('/favorite')].strip('/')
            if not raw.isdigit():
                raise ValueError('invalid atlas variant ID')
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'favorite'} or type(payload['favorite']) is not bool:
                raise ValueError('favorite must be a boolean')
            return 200, {'variant': location_assets.atlases.set_favorite(int(raw), payload['favorite'])}
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/texture-atlases/variants/') and path.endswith('/retire'):
        try:
            raw = path[len('/api/texture-atlases/variants/'):-len('/retire')].strip('/')
            if not raw.isdigit():
                raise ValueError('invalid atlas variant ID')
            payload = body()
            if not isinstance(payload, dict) or type(payload.get('autoClosest', False)) is not bool:
                raise ValueError('invalid atlas retirement request')
            replacement = payload.get('replacementVariantId')
            if replacement is not None and (type(replacement) is not int or replacement < 1):
                raise ValueError('invalid replacement variant ID')
            result = location_assets.atlases.retire_variant(
                int(raw), token=str(payload.get('token') or ''),
                replacement_variant_id=replacement,
                auto_closest=payload.get('autoClosest', False))
            # The SQLite retirement has COMMITTED. An export error must not
            # return a misleading HTTP 400 that encourages repeating deletion.
            # Keep an explicit warning so the operator can reconcile manifests.
            exports = [('location_assets', location_assets.export),
                       ('real_estate', deps['real_estate'].export)]
            if deps.get('npcs') is not None:
                exports.append(('npcs', deps['npcs'].export))
            if deps.get('monsters') is not None:
                exports.append(('monsters', deps['monsters'].export))
            if 'character_components' in deps:
                exports.append(('character_components', deps['character_components'].export))
            if 'character_assemblies' in deps:
                exports.append(('characters', deps['character_assemblies'].characters.export))
            warnings = []
            for name, exporter in exports:
                try:
                    exporter()
                except (ValueError, OSError, RuntimeError) as error:
                    warnings.append(f'{name}: {error}')
            result['exportWarnings'] = warnings
            return 200, result
        except (ValueError, OSError, RuntimeError) as error:
            return 400, {'error': str(error)}

    if path == "/api/texture-atlases/variants":
        try:
            return 200, location_assets.atlases.register_file(str(body().get('sourcePath') or ''))
        except Exception as error:
            return 400, {"error": str(error)}

    if path.startswith('/api/texture-atlases/variants/') and path.endswith(('/revision-preview', '/revision-commit')):
        from services.atlas_revision_review import AtlasRevisionReview
        try:
            _, raw, action = path.rsplit('/', 2)
            if not raw.isdigit():
                raise ValueError('invalid atlas variant ID')
            service = AtlasRevisionReview(location_assets.atlases)
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('atlas review payload required')
            if action == 'revision-preview':
                return 200, service.review(int(raw), payload)
            result = service.commit(int(raw), payload, lambda: publication_credentials('game1 atlas republish'))
            warnings = export_shared_atlas(deps)
            return (200, {'variant':result, 'exportWarnings':warnings,
                             'requiresExplicitStudioSync':True})
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return 400, {'error':str(error)}

    if path.startswith('/api/texture-atlases/variants/') and path.endswith('/republish'):
        try:
            variant_id = int(path[len('/api/texture-atlases/variants/'):-len('/republish')].strip('/'))
            payload = body()
            source_path = str(payload.get('sourcePath') or '')
            previous = location_assets.atlases.get_variant(variant_id)
            if not previous:
                raise ValueError('unknown atlas variant')
            if source_path:
                parsed = parse_filename(Path(source_path).name)
                if not parsed or (parsed['atlasKey'], parsed['width'], parsed['height']) != (
                        previous['atlas_key'], previous['width'], previous['height']):
                    raise ValueError('replacement file must match this atlas name and resolution')
                staged = location_assets.atlases.register_file(source_path)
                if staged['id'] != variant_id:
                    raise ValueError('replacement file must match this atlas name and resolution')
            else:
                staged = location_assets.atlases.get_variant(variant_id)
            # No Open Cloud request for byte-for-byte identical sources.
            if not staged['replacementPending']:
                if not staged['current']:
                    raise ValueError('atlas not yet published; use Publish instead')
                return (200, {'unchanged': True, 'variant': staged,
                                 'syncedConsumers': 0, 'pendingConsumers': 0})
            credentials = publication_credentials('game1 atlas republish')
            result = location_assets.atlases.ensure_published(variant_id, credentials, 'game1 atlas republish')
            warnings = export_shared_atlas(deps)
            # M216: publishing a SHARED atlas must not silently edit ANY Place.
            # All consumers become pending and must be explicitly synced by slug
            # (Real Estate keeps its own separately targeted Sync operation).
            consumers = location_assets.atlases.consumers(variant_id)
            return (200, {'variant': result, 'syncedConsumers': 0,
                             'pendingConsumers': len(consumers), 'studioErrors': [], 'exportWarnings':warnings,
                             'requiresExplicitStudioSync': True})

        except Exception as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/texture-atlases/variants/') and path.endswith('/publish'):
        try:
            variant_id = int(path[len('/api/texture-atlases/variants/'):-len('/publish')].strip('/'))
            credentials = publication_credentials('game1 atlas')
            result = location_assets.atlases.ensure_published(variant_id, credentials, 'game1 atlas')
            if 'character_components' in deps:
                deps['character_components'].export()
            if 'character_assemblies' in deps:
                deps['character_assemblies'].characters.export()
            location_assets.export()
            if deps.get('npcs') is not None:
                deps['npcs'].export()
            if deps.get('monsters') is not None:
                deps['monsters'].export()
            return 200, result
        except Exception as error:
            return 400, {"error": str(error)}

    return None
