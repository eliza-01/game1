"""World, placement and timeline write operations. No HTTP, persistence, or Studio ownership.

Dependencies are supplied by the composition root; unhandled paths return None.
"""
from urllib.parse import unquote
from pathlib import Path
import re

from services.texture_atlas_registry import parse_filename

from services.location_studio_sync_verification import classify_scan
from services.atlas_source_review import AtlasSourceReview
from services.mesh_authoring_policy import is_collision_mesh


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
    if path.startswith('/api/lod-manager/mnpc/'):
        try:
            owner = deps['mnpc_lod']
            tail = unquote(path[len('/api/lod-manager/mnpc/'):]).split('/')
            payload = body()
            if tail == ['settings']:
                return 200, owner.save_settings(payload)
            if len(tail) == 3:
                kind, slug, action = tail
                if action == 'hitboxes':
                    from services.hitbox_asset_authoring import capture
                    return 200, capture(owner, kind, slug, payload)
                if action == 'stage':
                    return 200, owner.stage(kind, slug, payload)
                if action == 'capture':
                    from services.mnpc_lod_capture import capture
                    owner._actor(kind, slug)
                    return 200, capture(owner, kind, slug, payload, deps[kind + '_animations'])
                if action == 'bake':
                    from services.mnpc_lod_bake import bake
                    owner._actor(kind, slug)
                    return 200, bake(owner, kind, slug, payload, deps[kind + '_animations'])
                if action == 'align':
                    from services.mnpc_lod_alignment import verify
                    return 200, verify(owner, kind, slug, payload)
                if action == 'prepare':
                    return 200, owner.prepare(kind, slug, payload)
                if action == 'publish':
                    if not isinstance(payload, dict) or set(payload) != {'expectedRevision'}:
                        raise ValueError('MNPC publish requires expectedRevision only')
                    return 200, owner.publish(kind, slug, payload['expectedRevision'],
                        deps['publication_credentials']('game1 MNPC LOD1'), animations=deps.get(kind + '_animations'))
            return 404, {'error': 'Unknown MNPC LOD write operation'}
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return 400, {'error': str(error)}

    if path == "/api/lod-manager/settings":
        try:
            return 200, deps["lod_manager"].save_settings(body())
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {"error": str(error)}

    if path == "/api/lod-manager/scan":
        try:
            return 200, deps["lod_manager"].scan(body())
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {"error": str(error)}

    if path == '/api/lod-manager/reveal-build':
        try:
            return 200, deps['lod_manager'].reveal_build(body())
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path in ('/api/lod-manager/preflight', '/api/lod-manager/prepare'):
        try:
            manager = deps['lod_manager']
            action = manager.preflight if path.endswith('/preflight') else manager.prepare
            audio_ids=set(); access=None; sound_warnings=[]
            if deps.get('sound_timelines'): sound_warnings.extend(deps['sound_timelines'].export(audio_ids=audio_ids))
            if deps.get('sounds') and deps.get('publication_config'):
                from api.sounds import environment
                from services.sound_mixer import SoundMixer
                store=deps['sounds']; SoundMixer(store.root,store.lock).export()
                sound_warnings.extend(environment(deps).export(audio_ids=audio_ids))
                access=deps['sounds'].permissions.require_runtime(audio_ids)
            result=action(body())
            if access is not None: result['audioPermissions']=access
            if sound_warnings: result['soundWarnings']=sound_warnings
            return 200, result
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/collision-studio'):
        try:
            slug = path[len('/api/location-assets/'):-len('/collision-studio')].strip('/')
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'phase'}:
                raise ValueError('Collision Studio operation requires phase only')
            return 200, {'studio': deps['location_collision_authoring'].operate(slug, payload['phase'])}
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path == '/api/location-instance-manager':
        try:
            return 200, {'studio': deps['location_instance_manager'].operate(body())}
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path == '/api/location-place-registry':
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('invalid Location Place Registry request')
            phase = str(payload.get('phase') or '')
            token = str(payload.get('scanToken') or '')
            keys = payload.get('keys')
            return 200, {'studio': deps['place_registry'].operate(
                phase, scan_token=token, keys=keys,
                **({'action_id': payload.get('actionId')} if phase == 'undo' else {}),
                **({'approval_token': payload['approvalToken']} if payload.get('approvalToken') else {}))}
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path == '/api/rescue-routes/studio-sync':
        try:
            from rescue_route_store import sync
            return 200, sync(deps['options_store'].root, body())
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path == '/api/options/hud-controls':
        from services.hud_control_settings import HudControlsConflict
        try:
            return 200, deps['options_store'].update_hud_controls(body())
        except HudControlsConflict as error:
            return 409, {'error': str(error)}
        except (ValueError, OSError, TypeError) as error:
            return 400, {'error': str(error)}

    if not path.startswith(('/api/interface-icons/', '/api/texture-atlases', '/api/location-assets', '/api/npc-spawns', '/api/monster-spawns', '/api/options', '/api/locations', '/api/timelines',)):
        return None

    def out(status, payload):
        return status, payload

    deco_layouts = deps["deco_layouts"]
    location_assets = deps["location_assets"]
    locations = deps["locations"]
    monster_spawns = deps["monster_spawns"]
    npc_place_spawn = deps["npc_place_spawn"]
    npc_register_spawn = deps["npc_register_spawn"]
    npc_spawns = deps["npc_spawns"]
    options_store = deps["options_store"]
    publication_credentials = deps["publication_credentials"]
    request_active_studio_save = deps["request_active_studio_save"]
    run_timeline_editor_bridge = deps["run_timeline_editor_bridge"]
    sync_monster_to_studio = deps["sync_monster_to_studio"]
    timelines = deps["timelines"]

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
            return out(200, result)
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error': str(error)})

    if path in ('/api/interface-icons/import', '/api/interface-icons/assignments'):
        try:
            from services.gameplay_icon_library import import_atlas, save
            operation = import_atlas if path.endswith('/import') else save
            return out(200, operation(location_assets.atlases, body()))
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return out(400, {'error': str(error)})

    if path == '/api/texture-atlases/gameplay-moderation':
        try:
            payload = body()
            if not isinstance(payload, dict) or set(payload) - {'atlas'}:
                raise ValueError('Gameplay moderation accepts atlas name only')
            from services.interface_icon_catalog import refresh_gameplay_moderation
            credentials = publication_credentials('game1 gameplay atlas moderation check')
            return out(200, refresh_gameplay_moderation(location_assets.atlases, api_key=credentials['apiKey'], **({'name': payload['atlas']} if 'atlas' in payload else {})))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error': str(error)})

    if path == '/api/texture-atlases/preview-source':
        try:
            result=AtlasSourceReview(location_assets.atlases).inspect(body().get('sourcePath') or '')
            return out(200,result)
        except (ValueError,OSError) as error:
            return out(400,{'error':str(error)})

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
            return out(200, {**result, 'exportWarnings': warnings})
        except (ValueError,OSError,RuntimeError,KeyError) as error:
            return out(400,{'error':str(error)})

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
            return out(200, report)
        except (ValueError, OSError, RuntimeError) as error:
            return out(400, {'error': str(error)})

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
                return out(200, {'attachedVariants': variants, 'studioSyncRequired': False})
            if action == 'clear' and kind in ('weapon', 'arrow'):
                return out(200, {'item': store.clear_atlas(slug), 'studioSyncRequired': True})
            if action != 'select':
                raise ValueError('unsupported atlas action')
            revision = int(payload.get('expectedRevision') or 0)
            if kind == 'location_asset':
                updated = location_assets.select_atlas(slug, variant_id, revision)
            elif kind in ('weapon', 'arrow'):
                updated = store.select_atlas(slug, variant_id, revision)
            else:
                updated = deps['real_estate'].select_atlas(slug, part, variant_id, revision, mode='existing')
            return out(200, {'item': updated, 'studioSyncRequired': True})
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error': str(error)})

    if path == "/api/location-assets/studio-sync":
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('sync requires a selected Location Asset')
            slug = str(payload.get('slug') or '').strip().lower()
            if not slug:
                raise ValueError('global Location Assets Sync is disabled; select one asset')
            row = location_assets.get(slug)
            if not row:
                raise ValueError('unknown location asset')
            # Studio Sync consumes the last published immutable IDs, not the
            # aggregate authoring status.  A newly edited asset is commonly
            # UPDATE_AVAILABLE while its previous Model/Atlas publications
            # remain valid Sync inputs.  Gate each resource explicitly so the
            # action stays available without ever sending a local file to
            # Studio as though it were a published Roblox asset.
            if not str(row.get('model_asset_id') or ''):
                raise ValueError('publish the Location Asset Model before Studio Sync')
            # The M203 independent binding is a direct slug->variant relation.
            # Legacy inherited bindings cannot be acknowledged by a scoped Sync.
            if row.get('appearanceMode', 'atlas') != 'material' and row.get('atlasBindingSourceSlug') not in (None, '', slug):
                raise ValueError('independent atlas binding required for scoped Studio Sync')
            if row.get('appearanceMode', 'atlas') != 'material':
                if not location_assets.atlases.binding('location_asset', slug):
                    raise ValueError('direct atlas binding not found')
                if not str(row.get('texture_asset_id') or ''):
                    raise ValueError('publish the selected Location Asset Atlas before Studio Sync')
            revision = row.get('bindingRevision')
            if type(revision) is not int or revision < 1:
                raise ValueError('invalid Location Asset atlas binding revision')
            phase = str(payload.get('phase') or 'scan')
            if phase not in ('scan','select','attach','replace'):
                raise ValueError('unknown Studio ID sync phase')
            kwargs = dict(slug=slug, binding_revision=revision,
                          model_asset_id=str(row.get('model_asset_id') or ''),
                          atlas_asset_id=str(row.get('texture_asset_id') or ''),
                          appearance_mode=str(row.get('appearanceMode') or 'atlas'),phase=phase)
            if phase == 'scan':
                kwargs['model_history'] = location_assets.model_publication_ids(slug)
                kwargs['model_mesh_inventory'] = (location_assets.model_history_inventory(slug)
                                                  if hasattr(location_assets, 'model_history_inventory')
                                                  else location_assets.mesh_id_inventory(slug))
            else:
                kwargs['scan_token'] = str(payload.get('scanToken') or '')
                if phase == 'select':
                    kwargs['part_keys'] = payload.get('partKeys')
                elif phase == 'attach':
                    kwargs['part_key'] = payload.get('partKey')
                else:
                    kwargs['selected_keys'] = payload.get('selectedKeys')
                    if 'rigChoices' in payload:
                        kwargs['rig_choices'] = payload['rigChoices']
            studio = deps['sync_location_assets_to_studio'](**kwargs)
            if phase == 'scan':
                if {entry.get('modelAssetId') for entry in studio['inventory']} != set(kwargs['model_history']):
                    raise ValueError('Studio Mesh ID inventory does not match published Model history')
                # A previous scan could persist an empty inventory for the
                # CURRENT publication. Treat that as missing evidence, never
                # as a reason to mark every placed MeshPart outdated forever.
                # The Studio scanner reloads the published Model on this case;
                # a failed reload must not overwrite the cache or acknowledge Sync.
                current_inventory = next((entry for entry in studio['inventory']
                    if entry.get('modelAssetId') == str(row['model_asset_id'])), None)
                if (not isinstance(current_inventory, dict)
                        or not isinstance(current_inventory.get('meshes'), list)
                        or not current_inventory['meshes']):
                    raise ValueError('Studio did not verify Mesh IDs of the current published Model; '
                                     'Find again after updating the Studio plugin')
                location_assets.record_mesh_id_inventory(slug, studio['inventory'])
                studio['verification'] = classify_scan(studio)
                if studio['verification'] == 'current':
                    # Read-only Find is sufficient to acknowledge a revision
                    # when *all* managed geometry is current, and nothing
                    # unlinked/unknown remains. The published identity may
                    # change during the Studio RPC: never acknowledge a stale
                    # snapshot. mark_synced also requires the same revision.
                    latest = location_assets.get(slug)
                    identity = ('model_asset_id', 'model_published_sha256',
                                'texture_asset_id', 'bindingRevision', 'revision',
                                'alphaEnabled','appearanceMode','visualMaterial','visualColor','surfaceMaterial')
                    if latest and all(latest.get(key) == row.get(key) for key in identity):
                        if row.get('appearanceMode', 'atlas') != 'material':
                            if location_assets.atlases.mark_synced('location_asset', slug, revision):
                                location_assets.export()
                    else:
                        studio['verification'] = 'review_required'
                return out(200, {'studio': studio})
            if phase == 'select':
                return out(200, {'studio': studio})  # No Place/audit/atlas mutation.
            # Only a successful explicit Replace acknowledges Studio ID changes.
            deps['location_asset_sync_history'].append(
                slug=slug, binding_revision=revision, studio=studio)
            if phase == 'replace' and studio['fullySynced'] and row.get('appearanceMode', 'atlas') != 'material':
                location_assets.atlases.mark_synced('location_asset', slug, revision)
            location_assets.export()
            return out(200, {'studio': studio})
        except Exception as error:
            return out(400, {'error': str(error)})

    if path.startswith('/api/texture-atlases/variants/') and path.endswith('/favorite'):
        try:
            raw = path[len('/api/texture-atlases/variants/'):-len('/favorite')].strip('/')
            if not raw.isdigit():
                raise ValueError('invalid atlas variant ID')
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'favorite'} or type(payload['favorite']) is not bool:
                raise ValueError('favorite must be a boolean')
            return out(200, {'variant': location_assets.atlases.set_favorite(int(raw), payload['favorite'])})
        except (ValueError, OSError) as error:
            return out(400, {'error': str(error)})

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
            return out(200, result)
        except (ValueError, OSError, RuntimeError) as error:
            return out(400, {'error': str(error)})

    if path == "/api/texture-atlases/variants":
        try:
            return out(200, location_assets.atlases.register_file(str(body().get('sourcePath') or '')))
        except Exception as error:
            return out(400, {"error": str(error)})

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
                return out(200, service.review(int(raw), payload))
            result = service.commit(int(raw), payload, lambda: publication_credentials('game1 atlas republish'))
            warnings = export_shared_atlas(deps)
            return out(200, {'variant':result, 'exportWarnings':warnings,
                             'requiresExplicitStudioSync':True})
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return out(400, {'error':str(error)})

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
                return out(200, {'unchanged': True, 'variant': staged,
                                 'syncedConsumers': 0, 'pendingConsumers': 0})
            credentials = publication_credentials('game1 atlas republish')
            result = location_assets.atlases.ensure_published(variant_id, credentials, 'game1 atlas republish')
            warnings = export_shared_atlas(deps)
            # M216: publishing a SHARED atlas must not silently edit ANY Place.
            # All consumers become pending and must be explicitly synced by slug
            # (Real Estate keeps its own separately targeted Sync operation).
            consumers = location_assets.atlases.consumers(variant_id)
            return out(200, {'variant': result, 'syncedConsumers': 0,
                             'pendingConsumers': len(consumers), 'studioErrors': [], 'exportWarnings':warnings,
                             'requiresExplicitStudioSync': True})

        except Exception as error:
            return out(400, {'error': str(error)})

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
            return out(200, result)
        except Exception as error:
            return out(400, {"error": str(error)})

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
            return out(200, location_assets.reuse_lod1(slug, source, payload['expectedRevision']))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error': str(error)})

    if path.startswith('/api/location-assets/') and path.endswith('/lod1-stage'):
        slug = unquote(path[len('/api/location-assets/'):-len('/lod1-stage')].strip('/'))
        try:
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'sourcePath', 'expectedRevision'}:
                raise ValueError('LOD1 stage requires sourcePath and expectedRevision')
            return out(200, location_assets.stage_lod1(
                slug, payload['sourcePath'], payload['expectedRevision']))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error': str(error)})

    if path.startswith('/api/location-assets/') and path.endswith('/lod1-publish'):
        slug = unquote(path[len('/api/location-assets/'):-len('/lod1-publish')].strip('/'))
        try:
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'expectedRevision'}:
                raise ValueError('LOD1 publish requires expectedRevision only')
            return out(200, location_assets.publish_lod1(
                slug, payload['expectedRevision'],
                publication_credentials('game1 location LOD1')))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error': str(error)})

    if path.startswith('/api/location-assets/') and path.endswith('/collision-blueprint'):
        try:
            slug = path[len('/api/location-assets/'):-len('/collision-blueprint')].strip('/')
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            return out(200, location_assets.save_collision_blueprint(slug, body()))
        except (ValueError, RuntimeError, OSError) as error:
            return out(400, {'error': str(error)})

    if path.startswith('/api/location-assets/') and path.endswith('/appearance'):
        try:
            slug = path[len('/api/location-assets/'):-len('/appearance')].strip('/')
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            return out(200, location_assets.update_alpha(slug, body()))
        except (ValueError, RuntimeError, OSError) as error:
            return out(400, {'error': str(error)})

    if path == '/api/location-assets/inspect':
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('expected FBX inspection request')
            return out(200, location_assets.inspect_source_fbx(str(payload.get('sourcePath') or '')))
        except (ValueError, RuntimeError, OSError) as error:
            return out(400, {'error':str(error)})

    if path.startswith('/api/location-assets/') and path.endswith('/inspect-fbx'):
        try:
            slug = path[len('/api/location-assets/'):-len('/inspect-fbx')].strip('/')
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            return out(200, location_assets.inspect_registered_fbx(slug))
        except Exception as error:
            return out(400, {'error': str(error)})

    if path == "/api/location-assets":
        try:
            return out(200, location_assets.register(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/location-assets/layout":
        try:
            payload = body()
            result = deco_layouts.save(payload)
            result["studioSave"] = request_active_studio_save()
            return out(200, result)
        except Exception as error:
            return out(400, {"error": str(error)})

    npc_spawn_actions = {
        "/api/npc-spawns/identity": lambda body: npc_spawns.save_npc_identity(body),
        "/api/npc-spawns/place": lambda body: npc_place_spawn(body),
        "/api/npc-spawns/register": lambda body: npc_register_spawn(body),
        "/api/npc-spawns/select": lambda body: npc_spawns.select(body),
        "/api/npc-spawns/delete": lambda body: npc_spawns.delete(body),
        "/api/npc-spawns/restore": lambda body: npc_spawns.restore(),
        "/api/npc-spawns/validate": lambda body: npc_spawns.validate(),
    }

    if path in npc_spawn_actions:
        try:
            return out(200, npc_spawn_actions[path](body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monster-spawns/select":
        try:
            return out(200, monster_spawns.select(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monster-spawns/database-delete":
        try:
            return out(200, monster_spawns.database_delete(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monster-spawns/database-update":
        try:
            return out(200, monster_spawns.database_update(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monster-spawns/studio-apply":
        try:
            return out(200, monster_spawns.studio_apply(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/options/camera-draft":
        try:
            return out(200, options_store.preview_camera(body()))
        except (ValueError, OSError, TypeError) as error:
            return out(400, {"error": str(error)})

    if path == "/api/options/ui-presentation-draft":
        try:
            return out(200, options_store.preview_ui(body()))
        except (ValueError, OSError, TypeError) as error:
            return out(400, {"error": str(error)})

    if path == "/api/options/health-ui-draft":
        try:
            return out(200, options_store.preview_health_ui(body()))
        except (ValueError, OSError, TypeError) as error:
            return out(400, {"error": str(error)})

    if path == "/api/options":
        try:
            return out(200, options_store.authoring_options(options_store.update(body())))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/locations/capture":
        try:
            return out(200, locations.capture(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/locations/register":
        try:
            result = locations.register(body())
            if deps.get("sounds") and deps.get("publication_config"):
                from api.sounds import refresh_environment
                result["soundWarnings"] = refresh_environment(deps)
            return out(200, result)
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/locations/select":
        try:
            return out(200, locations.select(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/locations/restore":
        try:
            return out(200, locations.restore())
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/locations/delete":
        try:
            result = locations.delete(body())
            if deps.get("sounds") and deps.get("publication_config"):
                from api.sounds import refresh_environment
                result["soundWarnings"] = refresh_environment(deps)
            return out(200, result)
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/locations/validate":
        try:
            return out(200, locations.validate())
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/timelines/open":
        try:
            payload = body()
            session = timelines.begin_editor_session(str(payload.get("clipId") or ""))
            studio = run_timeline_editor_bridge(session, session["eventCatalog"])
            duration = float(studio.get("duration") or 0)
            if duration > 0:
                timelines.update_editor_state({"sessionId": session["sessionId"], "action": "ready", "duration": duration})
            return out(200, {"session": timelines.editor_state(session["sessionId"]), "studio": studio})
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/timelines/editor-event":
        try:
            return out(200, timelines.update_editor_state(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/timelines/save":
        try:
            return out(200, timelines.save(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    location_asset_prefix = "/api/location-assets/"
    if path.startswith(location_asset_prefix) and path.endswith('/atlas-binding'):
        slug = unquote(path[len(location_asset_prefix):-len('/atlas-binding')].strip('/'))
        try:
            payload = body()
            return out(200, location_assets.select_atlas(
                slug, int(payload.get('variantId') or 0),
                int(payload.get('expectedRevision') or 0)))
        except Exception as error:
            return out(400, {"error": str(error)})


    # M233: explicit, single-resource endpoint. Old Host Agents cannot accept
    # it as an ambiguous /publish request. Atlas publication uses only the
    # separate /api/texture-atlases/variants/<id>/publish route.
    # M242: identity migration is atomic and independent of FBX/Atlas publication.
    # Never route a slug change through create-only registration.
    location_asset_rename_suffix = "/rename-identity"
    if path.startswith(location_asset_prefix) and path.endswith(location_asset_rename_suffix):
        slug = unquote(path[len(location_asset_prefix):-len(location_asset_rename_suffix)].strip('/'))
        try:
            return out(200, location_assets.rename_identity(slug, body()))
        except (ValueError, OSError, RuntimeError) as error:
            return out(400, {'error': str(error)})

    if path.startswith(location_asset_prefix) and path.endswith('/prepare-canonical-fbx'):
        slug = unquote(path[len(location_asset_prefix):-len('/prepare-canonical-fbx')].strip('/'))
        try:
            if not re.fullmatch(r'[a-z0-9][a-z0-9_]{0,63}', slug):
                raise ValueError('invalid Location Asset slug')
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'expectedRevision'}:
                raise ValueError('expectedRevision is required for explicit rig authoring')
            from services.location_rig_authoring import prepare_canonical_fbx
            return out(200, prepare_canonical_fbx(location_assets, slug, payload['expectedRevision']))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error': str(error)})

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
            return out(200, {'resourceKind': 'Model', 'slug': slug,
                             'model_asset_id': result.get('model_asset_id'),
                             'texture_asset_id': atlas_after,
                             'atlasUnchanged': True})
        except Exception as error:
            return out(400, {'error': str(error)})

    location_asset_publish_suffix = "/publish"

    if path.startswith(location_asset_prefix) and path.endswith(location_asset_publish_suffix):
        slug = unquote(path[len(location_asset_prefix):-len(location_asset_publish_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 location asset"))
            scope = str(payload.get('scope') or 'changed')
            force_model = payload.get('forceModel') is True
            return out(200, location_assets.publish(
                slug, credentials, scope=scope, force_model=force_model))
        except Exception as error:
            return out(400, {"error": str(error)})
    return None
