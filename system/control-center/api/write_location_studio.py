"""Write routes for Location Asset Studio operations and placement registries."""
from services.location_studio_sync_verification import classify_scan


def route(path, body, deps):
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

    if path == "/api/location-assets/studio-sync":
        location_assets = deps["location_assets"]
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
                return 200, {'studio': studio}
            if phase == 'select':
                return 200, {'studio': studio}  # No Place/audit/atlas mutation.
            # Only a successful explicit Replace acknowledges Studio ID changes.
            deps['location_asset_sync_history'].append(
                slug=slug, binding_revision=revision, studio=studio)
            if phase == 'replace' and studio['fullySynced'] and row.get('appearanceMode', 'atlas') != 'material':
                location_assets.atlases.mark_synced('location_asset', slug, revision)
            location_assets.export()
            return 200, {'studio': studio}
        except Exception as error:
            return 400, {'error': str(error)}

    return None
